import Combine
import Foundation
import Security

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
    @Published var rememberKey = true

    private let service = "com.apple.mobile.MobileHouseArrest.activation"
    private let keyAccount = "license-key"
    private let validKeyAccount = "license-key-valid"
    private let expirationAccount = "license-key-expiration"
    private var lastAttemptAt: Date?

    init() {
        isActive = hasRememberedValidKey
        if let storedExpiration = string(for: expirationAccount) {
            expirationDate = Self.parseDate(storedExpiration)
        }
    }

    /// True only if a previously validated key is stored AND marked valid.
    var hasRememberedValidKey: Bool {
        string(for: validKeyAccount) == "true"
    }

    func beginLaunchSession() {
        // Re-validate on every launch; don't trust stale local state alone.
        isActive = hasRememberedValidKey
        if isActive {
            message = "Ready to use"
            // Background re-check so we catch revoked keys
            Task { await revalidateStoredKey() }
        } else {
            message = "Key required — enter your access key"
        }
        // Remote kill-switch + global announcement (non-blocking)
        Task { await refreshRemoteState() }
        Task { await refreshActiveCount() }
    }

    func activate(key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        if let lastAttemptAt, Date().timeIntervalSince(lastAttemptAt) < 1 {
            message = "Please wait a moment before trying again"
            return
        }
        lastAttemptAt = Date()
        isBusy = true
        message = "Checking access key…"

        Task {
            let result = await FilzaLicense.validate(key: trimmed)
            await MainActor.run {
                self.isBusy = false
                if result.valid {
                    self.isActive = true
                    self.message = "Activated successfully"
                    if self.rememberKey {
                        self.save(trimmed, for: self.keyAccount)
                        self.save("true", for: self.validKeyAccount)
                    }
                    if let exp = result.expiresAt ?? result.expiration,
                       let date = Self.parseDate(exp) {
                        self.expirationDate = date
                        self.save(exp, for: self.expirationAccount)
                    } else {
                        self.expirationDate = nil
                        self.delete(self.expirationAccount)
                    }
                } else {
                    self.isActive = false
                    self.expirationDate = nil
                    let msg = result.detail ?? result.message ?? "Invalid access key"
                    self.message = msg
                }
            }
        }
    }

    /// Re-validate the stored key in the background.
    private func revalidateStoredKey() async {
        guard let stored = string(for: keyAccount) else { return }
        let result = await FilzaLicense.validate(key: stored)
        await MainActor.run {
            if !result.valid {
                self.isActive = false
                self.delete(self.keyAccount)
                self.delete(self.validKeyAccount)
                self.delete(self.expirationAccount)
                self.expirationDate = nil
                self.message = "Key no longer valid — re-enter your key"
            } else if let exp = result.expiresAt ?? result.expiration,
                      let date = Self.parseDate(exp) {
                self.expirationDate = date
                self.save(exp, for: self.expirationAccount)
            } else {
                self.expirationDate = nil
                self.delete(self.expirationAccount)
            }
        }
    }

    func rememberedKey() -> String? { string(for: keyAccount) }

    func refresh() {
        isActive = hasRememberedValidKey
        message = isActive ? "Ready to use" : "Key required — enter your access key"
    }

    func dismissGlobalMessage() {
        globalMessage = nil
    }

    func deactivate() {
        delete(keyAccount)
        delete(validKeyAccount)
        delete(expirationAccount)
        isActive = false
        expirationDate = nil
        message = "Activation removed from this device"
    }

    /// Fetches the remote IPA lock and global message.
    func refreshRemoteState() async {
        async let lock = FilzaLicense.checkIpaLock()
        async let msg  = FilzaLicense.checkGlobalMessage()
        let (l, m) = await (lock, msg)
        await MainActor.run {
            if let l {
                self.isLocked = l.active
                self.lockMessage = l.message
                self.updateInfo = l.versionControl
                self.requiresUpdate = Self.mustUpdate(l.versionControl)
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
        await MainActor.run { self.activeKeysCount = count }
    }

    // MARK: - Keychain helpers

    private func string(for account: String) -> String? {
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

    private func save(_ value: String, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func parseDate(_ s: String) -> Date? {
        // Try ISO 8601 first, then the PHP API's local timestamp format.
        if let epoch = Double(s) {
            let seconds = epoch > 100_000_000_000 ? epoch / 1000.0 : epoch
            return Date(timeIntervalSince1970: seconds)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        // validar_key.php formats DATETIME values in America/Porto_Velho
        // without an offset, so interpret that format in the server's timezone.
        fmt.timeZone = TimeZone(identifier: "America/Porto_Velho") ?? TimeZone(secondsFromGMT: -14_400)!
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd"] {
            fmt.dateFormat = format
            if let d = fmt.date(from: s) { return d }
        }
        return nil
    }
}
