import Combine
import CryptoKit
import Foundation
import Security
import UIKit

// MARK: - Credential storage

/// Stores the activation credentials in the Keychain and keeps an encrypted
/// mirror in Application Support.
///
/// Why the mirror: iOS Keychain items belong to the app's Keychain access group
/// (Team ID + bundle ID). When a sideloaded IPA is re-signed with another
/// certificate — which happens on every distributed update — the new binary
/// uses a different access group and can no longer read the old items. That is
/// the "app logged me out after the update" report. The encrypted, backup
/// excluded mirror is tied to the device instead of the signing certificate, so
/// the activation survives updates and is restored to the Keychain on the next
/// launch.
enum LicenseCredentialStore {
    static let service = "com.apple.mobile.MobileHouseArrest.activation"
    static let keyAccount = "license-key"
    static let validKeyAccount = "license-key-valid"
    static let expirationAccount = "license-key-expiration"
    static let validatedAtAccount = "license-key-validated-at"
    static let hwidAccount = "device-id"

    private static let lock = NSLock()
    /// Only positive reads are cached: a locked device must not poison the
    /// cache with "no key" for the rest of the session.
    private static var cache: [String: String] = [:]

    // MARK: Public

    static func string(for account: String) -> String? {
        lock.lock()
        if let cached = cache[account] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        if let value = keychainValue(account), !value.isEmpty {
            remember(account, value)
            return value
        }
        if let mirrored = mirroredValue(account), !mirrored.isEmpty {
            // Heal the Keychain so later reads are fast and future launches do
            // not depend on the file mirror.
            writeKeychain(mirrored, account: account)
            remember(account, mirrored)
            return mirrored
        }
        return nil
    }

    static func save(_ value: String, for account: String) {
        writeKeychain(value, account: account)
        writeMirror(value, account: account)
        remember(account, value)
    }

    /// Stores a credential directly in Keychain without creating the encrypted file mirror.
    /// Used for short-lived seller bearer tokens that must never leave Keychain.
    static func saveKeychainOnly(_ value: String, for account: String) {
        writeKeychain(value, account: account)
        lock.lock()
        cache[account] = value
        lock.unlock()
    }

    /// Removes a Keychain-only credential without touching unrelated accounts.
    static func deleteKeychainOnly(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        lock.lock()
        cache.removeValue(forKey: account)
        lock.unlock()
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        if let url = mirrorURL(account) {
            try? FileManager.default.removeItem(at: url)
        }
        lock.lock()
        cache.removeValue(forKey: account)
        lock.unlock()
    }

    // MARK: Keychain

    private static func keychainValue(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func writeKeychain(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        // Update in place first: deleting and re-adding would lose the item if
        // the second call failed (device locked, Keychain quota, etc.).
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        // AfterFirstUnlock keeps the key readable when the system wakes the app
        // before the first unlock, which avoids a spurious "logged out" screen.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    // MARK: Encrypted file mirror

    private static var mirrorDirectory: URL? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                         in: .userDomainMask,
                                                         appropriateFor: nil,
                                                         create: true) else { return nil }
        let directory = support.appendingPathComponent(".fp-license", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var mutable = directory
            var values = URLResourceValues()
            values.isHidden = true
            values.isExcludedFromBackup = true
            try? mutable.setResourceValues(values)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                                   ofItemAtPath: directory.path)
        }
        return directory
    }

    private static func mirrorURL(_ account: String) -> URL? {
        let safe = account.replacingOccurrences(of: "/", with: "_")
        return mirrorDirectory?.appendingPathComponent("\(safe).bin")
    }

    /// Derivation deliberately avoids the Keychain: the whole point of the
    /// mirror is to survive a Keychain access-group change.
    private static func mirrorKey() -> SymmetricKey {
        let identifier = UIDevice.current.identifierForVendor?.uuidString ?? "no-vendor-id"
        let bundle = Bundle.main.bundleIdentifier ?? "unknown"
        let material = Data("filza-license-mirror-v1|\(bundle)|\(identifier)".utf8)
        return SymmetricKey(data: SHA256.hash(data: material))
    }

    private static func writeMirror(_ value: String, account: String) {
        guard let url = mirrorURL(account),
              let sealed = try? AES.GCM.seal(Data(value.utf8),
                                             using: mirrorKey(),
                                             authenticating: Data(account.utf8)),
              let combined = sealed.combined else { return }
        var payload = Data("FLIC1".utf8)
        payload.append(combined)
        try? payload.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    private static func mirroredValue(_ account: String) -> String? {
        guard let url = mirrorURL(account),
              let payload = try? Data(contentsOf: url),
              payload.starts(with: Data("FLIC1".utf8)) else { return nil }
        guard let box = try? AES.GCM.SealedBox(combined: payload.dropFirst(5)),
              let opened = try? AES.GCM.open(box, using: mirrorKey(), authenticating: Data(account.utf8)) else {
            return nil
        }
        return String(data: opened, encoding: .utf8)
    }

    private static func remember(_ account: String, _ value: String) {
        lock.lock()
        cache[account] = value
        lock.unlock()
    }
}

@MainActor
final class LicenseManager: ObservableObject {

    @Published private(set) var expirationDate: Date?
    @Published private(set) var isActive = false
    @Published private(set) var isBusy = false
    @Published private(set) var message: String?
    @Published private(set) var contactOwner: String?
    @Published private(set) var isLocked = false
    @Published private(set) var lockMessage: String?
    @Published private(set) var requiresUpdate = false
    @Published private(set) var updateInfo: FilzaLicense.VersionControl?
    @Published private(set) var globalMessage: String?
    @Published private(set) var activeKeysCount: Int?
    /// True while the last check could not reach the server. The activation
    /// stays valid; only the server-side confirmation is pending.
    @Published private(set) var isOffline = false
    @Published var rememberKey: Bool {
        didSet { UserDefaults.standard.set(rememberKey, forKey: Self.rememberKeyDefaultsKey) }
    }

    private static let rememberKeyDefaultsKey = "filzaBypass.rememberKey"
    private var lastAttemptAt: Date?
    private var retryTask: Task<Void, Never>?
    private var retryDelay: TimeInterval = 60

    init() {
        rememberKey = (UserDefaults.standard.object(forKey: Self.rememberKeyDefaultsKey) as? Bool) ?? true
        isActive = hasRememberedValidKey
        if let storedExpiration = LicenseCredentialStore.string(for: LicenseCredentialStore.expirationAccount) {
            expirationDate = Self.parseDate(storedExpiration)
        }
    }

    /// True only if a previously validated key is stored AND marked valid.
    var hasRememberedValidKey: Bool {
        LicenseCredentialStore.string(for: LicenseCredentialStore.validKeyAccount) == "true"
            && LicenseCredentialStore.string(for: LicenseCredentialStore.keyAccount) != nil
    }

    func beginLaunchSession() {
        let hasKey = rememberedKey() != nil
        if hasKey {
            if !isActive { isActive = hasRememberedValidKey }
            if isActive, let expirationDate, expirationDate < Date() {
                // Local expiry is authoritative offline; the background check
                // below restores the session if the server renewed the key.
                isActive = false
                message = "Licença expirada — conecte-se para renovar."
            } else if isActive {
                message = "Pronto para usar"
            } else {
                message = "Chave salva — validando…"
            }
            if shouldRevalidate {
                Task { await revalidateStoredKey() }
            }
        } else {
            isActive = false
            message = "Informe sua chave de acesso"
        }
        // Remote kill-switch + global announcement (non-blocking)
        Task { await refreshRemoteState() }
        Task { await refreshActiveCount() }
    }

    private var shouldRevalidate: Bool {
        guard let lastAttemptAt else { return true }
        return Date().timeIntervalSince(lastAttemptAt) > 15
    }

    func activate(key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        if let lastAttemptAt, Date().timeIntervalSince(lastAttemptAt) < 1 {
            message = "Aguarde um instante antes de tentar novamente"
            return
        }
        lastAttemptAt = Date()
        isBusy = true
        message = "Verificando chave…"

        Task {
            let result = await FilzaLicense.validate(key: trimmed)
            self.isBusy = false
            if result.status == .unreachable {
                // Keep the typed key on screen; do not consume the attempt.
                self.isOffline = true
                self.message = "Não foi possível validar agora. Verifique sua internet e tente novamente."
                return
            }
            self.apply(result: result, key: trimmed, manual: true)
        }
    }

    /// Re-validate the stored key in the background.
    private func revalidateStoredKey() async {
        guard let stored = rememberedKey() else { return }
        lastAttemptAt = Date()
        let result = await FilzaLicense.validate(key: stored)
        apply(result: result, key: stored, manual: false)
    }

    /// Central place that decides what a validation answer means for the
    /// session. A network/server problem NEVER removes the activation.
    private func apply(result: FilzaValidationResult, key: String, manual: Bool) {
        switch result.status {
        case .valid:
            isOffline = false
            retryDelay = 60
            retryTask?.cancel()
            retryTask = nil
            isActive = true
            message = manual ? "Ativado com sucesso" : "Pronto para usar"
            if rememberKey {
                LicenseCredentialStore.save(key, for: LicenseCredentialStore.keyAccount)
            }
            if rememberedKey() != nil {
                LicenseCredentialStore.save("true", for: LicenseCredentialStore.validKeyAccount)
            } else {
                LicenseCredentialStore.delete(LicenseCredentialStore.validKeyAccount)
            }
            LicenseCredentialStore.save(String(Date().timeIntervalSince1970),
                                        for: LicenseCredentialStore.validatedAtAccount)
            if let exp = result.expiresAt ?? result.expiration, let date = Self.parseDate(exp) {
                expirationDate = date
                LicenseCredentialStore.save(exp, for: LicenseCredentialStore.expirationAccount)
            } else if result.lifetime == true {
                expirationDate = nil
                LicenseCredentialStore.delete(LicenseCredentialStore.expirationAccount)
            }
            // A missing expiration field keeps the previously stored value.

        case .rejected:
            // Definitive answer from the API: the key is really no longer valid
            // (revoked, expired, bound to another device, wrong key).
            wipeLocalActivation()
            isOffline = false
            message = result.detail ?? result.message ?? "Chave inválida ou expirada"

        case .unreachable:
            isOffline = true
            let expiredLocally = expirationDate.map { $0 < Date() } ?? false
            if (isActive || hasRememberedValidKey) && !expiredLocally {
                // Stay logged in: the device keeps its activation and only the
                // server confirmation is pending.
                isActive = true
                message = "Sem conexão — sua chave continua ativa neste aparelho."
                scheduleRetry()
            } else if expiredLocally {
                isActive = false
                message = "Licença expirada — conecte-se à internet para renovar."
            } else {
                message = "Não foi possível validar agora. Verifique sua conexão e tente novamente."
            }

        case .integrityFailure:
            // Never erase the activation because of a local security warning.
            isOffline = false
            message = "Falha na verificação de segurança do aplicativo."
        }
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 600)
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.isActive else { return }
            await self.revalidateStoredKey()
        }
    }

    private func wipeLocalActivation() {
        retryTask?.cancel()
        retryTask = nil
        LicenseCredentialStore.delete(LicenseCredentialStore.keyAccount)
        LicenseCredentialStore.delete(LicenseCredentialStore.validKeyAccount)
        LicenseCredentialStore.delete(LicenseCredentialStore.expirationAccount)
        LicenseCredentialStore.delete(LicenseCredentialStore.validatedAtAccount)
        isActive = false
        expirationDate = nil
    }

    func rememberedKey() -> String? {
        LicenseCredentialStore.string(for: LicenseCredentialStore.keyAccount)
    }

    func refresh() {
        isActive = hasRememberedValidKey
        message = isActive ? "Pronto para usar" : "Informe sua chave de acesso"
    }

    func dismissGlobalMessage() {
        globalMessage = nil
    }

    func deactivate() {
        wipeLocalActivation()
        message = "Ativação removida deste aparelho"
    }

    /// Fetches the remote IPA lock and global message.
    func refreshRemoteState() async {
        async let lock = FilzaLicense.checkIpaLock()
        async let msg  = FilzaLicense.checkGlobalMessage()
        let (l, m) = await (lock, msg)
        await MainActor.run {
            if let l {
                if self.isLocked != l.active { self.isLocked = l.active }
                if self.lockMessage != l.message { self.lockMessage = l.message }
                self.updateInfo = l.versionControl
                let mustUpdate = Self.mustUpdate(l.versionControl)
                if self.requiresUpdate != mustUpdate { self.requiresUpdate = mustUpdate }
            }
            if let m, m.msgId > 0 {
                self.globalMessage = m.message
            }
        }
    }

    private static func versionParts(_ value: String?) -> [Int]? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ Int($0) != nil }) else { return nil }
        return parts.map { Int($0)! }
    }

    private static func compareVersions(_ lhs: [Int], _ rhs: [Int]) -> ComparisonResult {
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left < right { return .orderedAscending }
            if left > right { return .orderedDescending }
        }
        return .orderedSame
    }

    private static func mustUpdate(_ policy: FilzaLicense.VersionControl?) -> Bool {
        guard let policy, policy.enforced,
              let minimum = versionParts(policy.minimumVersion),
              let installed = versionParts(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        else { return false }

        switch compareVersions(installed, minimum) {
        case .orderedAscending:
            return true
        case .orderedDescending:
            return false
        case .orderedSame:
            guard let minimumBuild = Int(policy.minimumBuild ?? ""),
                  let installedBuild = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") else {
                return false
            }
            return installedBuild < minimumBuild
        }
    }

    /// Fetches the live count of active keys from the backend.
    func refreshActiveCount() async {
        guard let count = await FilzaLicense.fetchActiveKeysCount() else { return }
        // Publishing an equal value would redraw the whole dashboard for nothing.
        if activeKeysCount != count {
            activeKeysCount = count
        }
    }

    private static func parseDate(_ s: String) -> Date? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // MySQL "zero" dates mean "no expiration" (lifetime key).
        if trimmed.hasPrefix("0000-00-00") { return nil }
        // Try ISO 8601 first, then the PHP API's local timestamp format.
        if let epoch = Double(trimmed) {
            guard epoch > 0 else { return nil }
            let seconds = epoch > 100_000_000_000 ? epoch / 1000.0 : epoch
            return Date(timeIntervalSince1970: seconds)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        // validar_key.php formats DATETIME values in America/Porto_Velho
        // without an offset, so interpret that format in the server's timezone.
        fmt.timeZone = TimeZone(identifier: "America/Porto_Velho") ?? TimeZone(secondsFromGMT: -14_400)!
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd"] {
            fmt.dateFormat = format
            if let d = fmt.date(from: trimmed) {
                // Reject nonsense dates (year 0000/0001) instead of expiring keys.
                guard d.timeIntervalSince1970 > 0 else { return nil }
                return d
            }
        }
        return nil
    }
}
