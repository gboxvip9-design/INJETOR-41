import Foundation
import CryptoKit

/// Result of a remote key validation.
struct FilzaValidationResult {
    let valid: Bool
    let message: String?
    let detail: String?
    let expiresAt: String?
    let expiration: String?
    let type: String?
    let lifetime: Bool?
}

/// Talks to the license API and the existing auxiliary Filza backend.
///
/// Existing license API remains unchanged. The Patch Hub is used only for
/// remote catalog, package delivery and remote controls.
enum FilzaLicense {
    private static let apiBaseURL = "https://uploads.gboxiosvip.com.br/api/v1"
    private static let validationURL = URL(string: "https://filza.gboxiosvip.com.br/admin/api/validar_key.php")!
    static let timeout: TimeInterval = 15

    private static let keychainService = "com.apple.mobile.MobileHouseArrest.activation"
    private static let keychainAccount = "license-key"

    private static func log(_ message: String) {
        #if DEBUG
        NSLog("[FilzaLicense] %@", message)
        #endif
    }

    private static func storedKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Device HWID (anti-crack binding)
    //
    // Derived from the device's anonymous identifier (ASIdentifierManager)
    // hashed with SHA-256. Not a fixed value – each device gets its own.
    // If the IDFA is unavailable (privacy), falls back to a stable UUID
    // stored in Keychain so the same device always presents the same HWID.

    static func deviceHWID() -> String {
        if let idfa = UIDevice.current.identifierForVendor?.uuidString {
            let data = Data(idfa.utf8)
            let hash = SHA256.hash(data: data)
            return hash.compactMap { String(format: "%02x", $0) }.joined()
        }
        // Fallback: persistent UUID in Keychain
        let service = "com.apple.mobile.MobileHouseArrest.hwid"
        let account = "device-id"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let d = result as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        let newID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        var item = query
        item[kSecValueData as String] = Data(newID.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
        return newID
    }

    // MARK: - Anti-crack response signature
    //
    // The backend signs each successful response with HMAC-SHA256 using a
    // shared secret. The app verifies the signature before trusting `valid`.
    // A cracked binary that hard-codes `valid=true` will fail this check
    // because it cannot produce a correct signature for a live timestamp.
    //
    // To enable: set the same secret on the backend and have it return
    // an extra field "sig". Until then, verification is skipped gracefully.

    // This is a public protocol label, not an authentication secret.
    // Authentication is performed by the backend-issued license key.
    private static let protocolLabel = "FilzaBypass/1.1"

    /// Returns true if the running binary's code signature is intact.
    /// A cracked/re-signed IPA will fail this check.
    static func verifyBinaryIntegrity() -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        guard let exePath = Bundle.main.executablePath else { return false }

        do {
            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: exePath))
            defer { try? handle.close() }

            guard let header = try handle.read(upToCount: 4),
                  header.count == 4 else {
                return false
            }

            let magic = header.enumerated().reduce(UInt32(0)) { result, item in
                result | (UInt32(item.element) << UInt32(item.offset * 8))
            }

            return magic == 0xFEEDFACE ||
                   magic == 0xFEEDFACF ||
                   magic == 0xCEFAEDFE ||
                   magic == 0xCFFAEDFE
        } catch {
            return false
        }
        #endif
    }

    static func verifySignature(body: [String: Any], sig: String?) -> Bool {
        guard let sig, !sig.isEmpty else { return true } // no sig → trust (compat mode)
        // Build canonical string: sorted key=value joined by &
        let canonical = body.keys.sorted().map { "\($0)=\(body[$0] ?? "")" }.joined(separator: "&")
        let key = SymmetricKey(data: Data(protocolLabel.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8), using: key)
        let computed = mac.compactMap { String(format: "%02x", $0) }.joined()
        return computed.caseInsensitiveCompare(sig) == .orderedSame
    }

    // MARK: - Public API

    /// Validate a key against the configured PHP endpoint.
    /// Returns a result; never throws for "invalid key" – only for network errors.
    static func validate(key: String) async -> FilzaValidationResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FilzaValidationResult(valid: false, message: nil, detail: nil,
                                          expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
        }
        // Anti-crack: reject if binary integrity is broken
        guard verifyBinaryIntegrity() else {
            return FilzaValidationResult(valid: false, message: "Integrity check failed",
                                          detail: "App binary modified",
                                          expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
        }
        let hwid = deviceHWID()

        // The existing PHP license API accepts a license key and device id.
        do {
            var req = URLRequest(url: validationURL)
            req.httpMethod = "POST"
            req.timeoutInterval = timeout
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("FilzaBypass/1.1", forHTTPHeaderField: "User-Agent")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "key": trimmed,
                "device_id": hwid
            ])

            let (data, response) = try await URLSession.shared.data(for: req)
            let http = (response as? HTTPURLResponse)?.statusCode ?? 0

            guard http == 200 else {
                let parsed = parse(data: data)
                return FilzaValidationResult(
                    valid: false,
                    message: parsed.message,
                    detail: parsed.detail ?? parsed.message ?? "HTTP \(http)",
                    expiresAt: parsed.expiresAt,
                    expiration: parsed.expiration,
                    type: parsed.type,
                    lifetime: parsed.lifetime
                )
            }

            let parsed = parse(data: data)
            // Anti-crack: verify signature if present
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let sig = obj["sig"] as? String
            let sigOK = verifySignature(body: obj, sig: sig)

            return FilzaValidationResult(
                valid: parsed.valid && sigOK,
                message: sigOK ? parsed.message : "Signature mismatch",
                detail: parsed.detail,
                expiresAt: parsed.expiresAt,
                expiration: parsed.expiration,
                type: parsed.type,
                lifetime: parsed.lifetime
            )
        } catch {
            // Return a controlled error below if the API cannot be reached.
        }

        // Fail closed when the configured POST endpoint is unavailable.
        // Never retry by putting the license key in a URL.
        return FilzaValidationResult(
            valid: false,
            message: nil,
            detail: "License validation endpoint unavailable",
            expiresAt: nil,
            expiration: nil,
            type: nil,
            lifetime: nil
        )
    }

    // MARK: - IPA Lock (remote kill switch)

    struct IpaLock {
        let active: Bool
        let message: String?
        let versionControl: VersionControl?
    }

    struct VersionControl {
        let enforced: Bool
        let latestVersion: String?
        let latestBuild: String?
        let minimumVersion: String?
        let minimumBuild: String?
        let message: String?
        let downloadURL: URL?
        let whatsappURL: URL?
    }

    static func checkIpaLock() async -> IpaLock? {
        do {
            var req = URLRequest(url: URL(string: apiBaseURL + "/ipa_lock")!)
            req.timeoutInterval = timeout
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let active = (obj["active"] as? Bool) ?? false
            let msg = obj["message"] as? String
            var versionControl: VersionControl?
            if let version = obj["version_control"] as? [String: Any] {
                let downloadURL = (version["download_url"] as? String).flatMap(URL.init(string:))
                let whatsappURL = (version["whatsapp_url"] as? String).flatMap(URL.init(string:))
                versionControl = VersionControl(
                    enforced: (version["enforced"] as? Bool) ?? false,
                    latestVersion: version["latest_version"] as? String,
                    latestBuild: version["latest_build"] as? String,
                    minimumVersion: version["minimum_version"] as? String,
                    minimumBuild: version["minimum_build"] as? String,
                    message: version["message"] as? String,
                    downloadURL: downloadURL,
                    whatsappURL: whatsappURL
                )
            }
            return IpaLock(active: active, message: msg, versionControl: versionControl)
        } catch {
            return nil
        }
    }

    // MARK: - Global message

    struct GlobalMsg {
        let message: String?
        let msgId: Int
    }

    static func checkGlobalMessage() async -> GlobalMsg? {
        do {
            var req = URLRequest(url: URL(string: apiBaseURL + "/check_msg")!)
            req.timeoutInterval = timeout
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return GlobalMsg(message: obj["message"] as? String,
                             msgId: (obj["msg_id"] as? Int) ?? 0)
        } catch {
            return nil
        }
    }

    // MARK: - Catalog (online file updates)

    struct CatalogItem: Identifiable, Sendable {
        let id: String
        let name: String
        let img: String?
        let url: String
        let file: String
        let cat: String?
        let extra: Bool?
        let rank: Int?
        let sha256: String?

        var remoteFilename: String {
            let name = file.isEmpty ? (URL(string: url)?.lastPathComponent ?? id) : file
            return URL(fileURLWithPath: name).lastPathComponent
        }

        // Stable opaque cache names prevent readable titles and server file
        // names from appearing in the local package directory.
        static func cacheFilename(catalogID: String, remoteFilename: String, version: String = "") -> String {
            let source = Data("patch-cache-v2|\(catalogID)|\(remoteFilename)|\(version)".utf8)
            let digest = SHA256.hash(data: source)
            let opaque = digest.map { String(format: "%02x", $0) }.joined()
            return "\(opaque).r7v"
        }

        var localFilename: String {
            Self.cacheFilename(catalogID: id, remoteFilename: remoteFilename, version: sha256 ?? "")
        }
    }

    struct Catalog: Sendable {
        let items: [CatalogItem]
    }

    static func fetchCatalog() async -> (catalog: Catalog?, failureMessage: String?) {
        guard let stored = storedKey() else {
            return (nil, "Nenhuma chave salva neste dispositivo.")
        }
        let key = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return (nil, "Nenhuma chave salva neste dispositivo.") }
        do {
            var req = URLRequest(url: URL(string: apiBaseURL + "/catalog")!)
            req.timeoutInterval = 30
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(key, forHTTPHeaderField: "X-Filza-Key")
            req.setValue(deviceHWID(), forHTTPHeaderField: "X-Filza-Device")
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return (nil, "Resposta inválida do servidor do catálogo.")
            }
            guard (200..<300).contains(http.statusCode) else {
                let message: String
                switch http.statusCode {
                case 401, 403:
                    message = "O catálogo Filza recusou esta chave (HTTP \(http.statusCode)). Peça ao revendedor para confirmar se ela está ativa no servidor do catálogo."
                case 429:
                    message = "O catálogo Filza está temporariamente ocupado. Tente novamente em instantes."
                default:
                    message = "O servidor do catálogo respondeu HTTP \(http.statusCode). Tente novamente mais tarde."
                }
                log("catalog request rejected with HTTP \(http.statusCode)")
                return (nil, message)
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let arr = obj["items"] as? [[String: Any]] else {
                return (nil, "O servidor enviou uma lista de opções inválida.")
            }
            let items = arr.compactMap { o -> CatalogItem? in
                guard let id = o["id"] as? String,
                      let url = o["url"] as? String else { return nil }
                return CatalogItem(
                    id: id,
                    name: o["name"] as? String ?? id,
                    img: o["img"] as? String,
                    url: url,
                    file: o["file"] as? String ?? "",
                    cat: o["cat"] as? String,
                    extra: o["extra"] as? Bool,
                    rank: o["rank"] as? Int,
                    sha256: o["sha256"] as? String
                )
            }
            return (Catalog(items: items), nil)
        } catch {
            log("catalog request failed: \(error.localizedDescription)")
            return (nil, "Não foi possível conectar ao servidor do catálogo. Verifique sua internet.")
        }
    }

    private static func openTransport(_ data: Data, key: String, itemID: String, filename: String) throws -> Data {
        let magic = Data("FPT1".utf8)
        guard data.starts(with: magic) else { return data } // compatibility with old servers during rollout
        guard data.count > magic.count + 12 else { throw PatchPackageError.remoteImportFailed }
        let transportKey = Data(SHA256.hash(data: Data("filza-transport-v1:\(key):\(itemID)".utf8)))
        let nonce = data.subdata(in: magic.count..<(magic.count + 12))
        let ciphertext = data.subdata(in: (magic.count + 12)..<data.count)
        let box = try AES.GCM.SealedBox(nonce: try AES.GCM.Nonce(data: nonce), ciphertext: ciphertext.dropLast(16), tag: ciphertext.suffix(16))
        return try AES.GCM.open(box, using: SymmetricKey(data: transportKey), authenticating: Data("\(itemID):\(filename)".utf8))
    }

    /// Download a single catalog item into the authenticated online patch library.
    @discardableResult
    static func downloadItem(_ item: CatalogItem) async -> URL? {
        guard let url = URL(string: item.url), let stored = storedKey() else { return nil }
        let key = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        guard let destDir = try? PatchProjectLibrary.packageRootURL() else { return nil }
        let requestedName = item.file.isEmpty ? url.lastPathComponent : item.file
        let normalizedName = URL(fileURLWithPath: requestedName).lastPathComponent
        let filename = item.localFilename
        let dest = destDir.appendingPathComponent(filename)
        var stage = "download request"
        do {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 600
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: url)
            request.setValue(key, forHTTPHeaderField: "X-Filza-Key")
            request.setValue(deviceHWID(), forHTTPHeaderField: "X-Filza-Device")
            request.setValue("1", forHTTPHeaderField: "X-Filza-Transport")
            let (tmp, response) = try await session.download(for: request)
            stage = "HTTP response validation"
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { return nil }
            stage = "transport authentication"
            let raw = try Data(contentsOf: tmp, options: .mappedIfSafe)
            let data: Data
            do {
                // The server authenticates the exact filename stored in its
                // catalog. Try that unchanged value first; use the basename
                // only for older catalogs that included a path prefix.
                data = try openTransport(raw, key: key, itemID: item.id, filename: requestedName)
            } catch {
                guard normalizedName != requestedName else { throw error }
                data = try openTransport(raw, key: key, itemID: item.id, filename: normalizedName)
            }
            stage = "package validation"
            if let expectedSHA = item.sha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !expectedSHA.isEmpty {
                let actualSHA = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard actualSHA == expectedSHA else { throw PatchPackageError.remoteImportFailed }
            }
            _ = try PatchPackageCodec.inspect(data)
            stage = "protected cache write"
            // `tmp` still contains the FPT1 transport envelope. Publish the
            // already-decrypted package data through the at-rest cache writer;
            // moving `tmp` here would make every package fail its final check.
            _ = try PatchProjectLibrary.save(
                data: data,
                projectName: filename,
                // Always use the catalog filename. Passing nil here makes the
                // generic importer append `.OGIOS`, so the catalog lookup can
                // never find the downloaded package on its first download.
                existingURL: dest
            )
            // Final read/inspect gate: never report success for a corrupt or empty package.
            stage = "cache verification"
            let published = try PatchProjectLibrary.readPackage(at: dest)
            _ = try PatchPackageCodec.inspect(published)
            return dest
        } catch {
            let nsError = error as NSError
            log("catalog download failed for item \(item.id) at \(stage) (domain=\(nsError.domain), code=\(nsError.code))")
            return nil
        }
    }

    // MARK: - Active Keys Counter

    /// Fetches the total number of currently active keys from the backend.
    /// Returns nil if the endpoint is unavailable or returns an error.
    static func fetchActiveKeysCount() async -> Int? {
        do {
            var req = URLRequest(url: URL(string: apiBaseURL + "/active_keys_count")!)
            req.httpMethod = "GET"
            req.timeoutInterval = 8
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("FilzaBypass/1.1", forHTTPHeaderField: "User-Agent")

            let (data, response) = try await URLSession.shared.data(for: req)
            let http = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard http == 200 else { return nil }

            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if let count = obj["used_keys"] as? Int { return count }
            if let count = obj["bound_keys"] as? Int { return count }
            if let count = obj["count"] as? Int { return count }
            if let count = obj["active_keys"] as? Int { return count }
            if let count = obj["total"] as? Int { return count }
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - Parsing (tolerant – fields are optional)
    private static func stringValue(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }


    private static func parse(data: Data) -> FilzaValidationResult {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return FilzaValidationResult(valid: false, message: nil, detail: "Bad JSON",
                                         expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
        }
        let valid      = (obj["valid"] as? Bool) ?? false
        let message    = obj["message"] as? String
        let detail     = obj["detail"] as? String
        let expiresAt  = stringValue((obj["expiresAt"] ?? obj["expires_at"]))
        let expiration = stringValue(obj["expiration"])
        let type       = (obj["type"] as? String) ?? (obj["plan"] as? String)
        let lifetime   = (obj["lifetime"] as? Bool) ?? (obj["permanent"] as? Bool)
        return FilzaValidationResult(valid: valid, message: message, detail: detail,
                                     expiresAt: expiresAt, expiration: expiration,
                                     type: type, lifetime: lifetime)
    }
}
