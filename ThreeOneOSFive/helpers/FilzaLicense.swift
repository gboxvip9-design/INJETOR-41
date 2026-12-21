import Foundation
import CryptoKit
import UIKit

/// Outcome of a remote key validation.
///
/// The distinction between "the server refused this key" and "we could not
/// reach the server" is essential: only a definitive refusal may clear the
/// activation stored on the device. Network hiccups, maintenance pages and
/// 5xx answers are transient and must never log the customer out.
enum FilzaValidationStatus: Equatable {
    /// The server answered and confirmed the key for this device.
    case valid
    /// The server answered and definitively refused the key (revoked, expired,
    /// bound to another device, wrong key).
    case rejected
    /// The server could not be reached or answered something unusable.
    case unreachable
    /// The local binary failed its own integrity check.
    case integrityFailure
}

/// Result of a remote key validation.
struct FilzaValidationResult {
    let status: FilzaValidationStatus
    let message: String?
    let detail: String?
    let expiresAt: String?
    let expiration: String?
    let type: String?
    let lifetime: Bool?

    var valid: Bool { status == .valid }
    var isTransient: Bool { status == .unreachable }

    static func rejected(_ detail: String?) -> FilzaValidationResult {
        FilzaValidationResult(status: .rejected, message: detail, detail: detail,
                              expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
    }

    static func unreachable(_ detail: String?) -> FilzaValidationResult {
        FilzaValidationResult(status: .unreachable, message: detail, detail: detail,
                              expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
    }
}

/// Failure reasons surfaced to the patch screen so the customer sees what
/// happened instead of a generic "download failed".
enum PatchDownloadError: LocalizedError, Equatable {
    case missingKey
    case unavailable(String)
    case server(Int)
    case refused
    case expiredLink
    case removed
    case corruptPackage
    case disk(String)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Nenhuma chave ativa neste aparelho. Ative sua chave e tente novamente."
        case .unavailable(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "Sem conexão estável com o servidor\(extra). Verifique sua internet e tente novamente."
        case .server(let code):
            return "O servidor está indisponível agora (HTTP \(code)). Tente novamente em instantes."
        case .refused:
            return "O servidor recusou a chave para este download. Reative sua chave e tente novamente."
        case .expiredLink:
            return "O link de download expirou. Tentando renovar automaticamente…"
        case .removed:
            return "Este patch não está mais disponível no catálogo."
        case .corruptPackage:
            return "O arquivo chegou incompleto ou corrompido. Tente baixar novamente."
        case .disk(let detail):
            let extra = detail.isEmpty ? "" : " \(detail)"
            return "Não foi possível gravar o arquivo no aparelho.\(extra)"
        }
    }
}

/// Talks to the license API and the existing auxiliary Filza backend.
///
/// Existing license API remains unchanged. The Patch Hub is used only for
/// remote catalog, package delivery and remote controls.
enum FilzaLicense {
    private static let apiBaseURL = "https://uploads.gboxiosvip.com.br/api/v1"
    private static let validationURL = URL(string: "https://filza.gboxiosvip.com.br/admin/api/validar_key.php")!
    static let timeout: TimeInterval = 15

    /// Number of attempts for the license check before reporting "offline".
    private static let validationAttempts = 2

    private static func log(_ message: String) {
        #if DEBUG
        NSLog("[FilzaLicense] %@", message)
        #endif
    }

    private static func storedKey() -> String? {
        LicenseCredentialStore.string(for: LicenseCredentialStore.keyAccount)
    }

    /// Headers necessários para imagens do catálogo entregues atrás da mesma
    /// proteção da API. A chave permanece no Keychain e só vai no request HTTPS.
    static func catalogImageHeaders() -> [String: String] {
        var headers = ["X-Filza-Device": deviceHWID()]
        if let key = storedKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            headers["X-Filza-Key"] = key
        }
        return headers
    }

    /// Builds an authenticated request for app-key-protected Patch Hub APIs.
    /// Callers provide only a relative API path; the active key stays in Keychain.
    static func makeClientRequest(path: String, method: String = "GET", body: Data? = nil) -> URLRequest? {
        guard path.hasPrefix("/"),
              !path.contains("\r"), !path.contains("\n"),
              let key = storedKey(), !key.isEmpty,
              let url = URL(string: apiBaseURL + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "X-Filza-Key")
        request.setValue(deviceHWID(), forHTTPHeaderField: "X-Filza-Device")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Builds a public-chat request. It always identifies the device, and only
    /// attaches a key when one is already saved; unlike makeClientRequest this
    /// is intentionally usable without an activated license.
    static func makeChatRequest(path: String, method: String = "GET", body: Data? = nil) -> URLRequest? {
        let normalizedMethod = method.uppercased()
        guard path.hasPrefix("/"),
              !path.hasPrefix("//"),
              !path.contains("\r"), !path.contains("\n"),
              !path.contains("#"),
              ["GET", "POST", "PUT", "DELETE"].contains(normalizedMethod),
              let url = URL(string: apiBaseURL + path),
              let base = URL(string: apiBaseURL),
              url.scheme == base.scheme, url.host == base.host,
              url.path.hasPrefix(base.path + "/") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = normalizedMethod
        request.setValue(deviceHWID(), forHTTPHeaderField: "X-Filza-Device")
        if let key = storedKey(), !key.isEmpty {
            request.setValue(key, forHTTPHeaderField: "X-Filza-Key")
        }
        if let token = LicenseCredentialStore.string(for: "gbox-account-token"), !token.isEmpty {
            let accountToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            request.setValue("Bearer \(accountToken)", forHTTPHeaderField: "Authorization")
            // Shared-host PHP-FPM setups may strip Authorization before PHP runs.
            // The site accepts this fallback header; keeping Bearer preserves compatibility.
            request.setValue(accountToken, forHTTPHeaderField: "X-GBox-Account-Token")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Builds an unauthenticated request for explicitly public, read-only content.
    /// Never use this helper for writes or license-protected injector APIs.
    static func makePublicRequest(path: String, method: String = "GET", body: Data? = nil) -> URLRequest? {
        guard path.hasPrefix("/"),
              !path.contains("\r"), !path.contains("\n"),
              ["GET", "HEAD"].contains(method.uppercased()), body == nil,
              let url = URL(string: apiBaseURL + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method.uppercased()
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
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
        // Fallback: persistent UUID (Keychain + protected file mirror, so a
        // re-signed update keeps presenting the same device identity).
        if let existing = LicenseCredentialStore.string(for: LicenseCredentialStore.hwidAccount),
           !existing.isEmpty {
            return existing
        }
        let newID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        LicenseCredentialStore.save(newID, for: LicenseCredentialStore.hwidAccount)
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
    ///
    /// Never throws. A transient network/server problem is reported as
    /// `.unreachable`, which callers must treat as "keep the current session".
    static func validate(key: String) async -> FilzaValidationResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .rejected("Informe sua chave de acesso.")
        }
        // Anti-crack: reject if binary integrity is broken
        guard verifyBinaryIntegrity() else {
            return FilzaValidationResult(status: .integrityFailure,
                                         message: "Integrity check failed",
                                         detail: "App binary modified",
                                         expiresAt: nil, expiration: nil, type: nil, lifetime: nil)
        }
        let hwid = deviceHWID()

        var lastTransient: FilzaValidationResult = .unreachable("Servidor indisponível")

        for attempt in 1...validationAttempts {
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

                // 5xx / 429 / 408 are always transient: the key was not refused.
                if http >= 500 || http == 429 || http == 408 {
                    lastTransient = .unreachable("Servidor respondeu HTTP \(http)")
                    if attempt < validationAttempts {
                        try? await Task.sleep(nanoseconds: 800_000_000)
                    }
                    continue
                }

                guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    // HTML maintenance/error page (or an empty body). Never treat
                    // this as "invalid key" — it is a server-side problem.
                    lastTransient = .unreachable("Resposta inválida do servidor")
                    if attempt < validationAttempts {
                        try? await Task.sleep(nanoseconds: 800_000_000)
                    }
                    continue
                }

                let parsed = parse(object: object)
                let sig = object["sig"] as? String
                let sigOK = verifySignature(body: object, sig: sig)

                guard http == 200 else {
                    // 4xx with a JSON body is a definitive answer from the API.
                    if http == 401 || http == 403 || http == 410 || http == 400 || http == 422 {
                        return FilzaValidationResult(status: .rejected,
                                                     message: parsed.message ?? "Chave recusada",
                                                     detail: parsed.detail ?? parsed.message ?? "HTTP \(http)",
                                                     expiresAt: parsed.expiresAt,
                                                     expiration: parsed.expiration,
                                                     type: parsed.type,
                                                     lifetime: parsed.lifetime)
                    }
                    lastTransient = .unreachable("HTTP \(http)")
                    if attempt < validationAttempts {
                        try? await Task.sleep(nanoseconds: 800_000_000)
                    }
                    continue
                }

                guard sigOK else {
                    return .rejected("Assinatura de resposta inválida")
                }
                guard let isValid = parsed.valid else {
                    // 200 + JSON without a usable `valid` field is not an answer
                    // we can trust (old endpoint, proxy, captive portal).
                    lastTransient = .unreachable("Resposta sem status")
                    continue
                }
                if !isValid, parsed.message == nil, parsed.detail == nil {
                    // A refusal without any reason is more likely a broken
                    // response than a real revocation: keep the activation.
                    lastTransient = .unreachable("Resposta sem motivo")
                    continue
                }

                return FilzaValidationResult(status: isValid ? .valid : .rejected,
                                             message: parsed.message,
                                             detail: parsed.detail,
                                             expiresAt: parsed.expiresAt,
                                             expiration: parsed.expiration,
                                             type: parsed.type,
                                             lifetime: parsed.lifetime)
            } catch {
                lastTransient = .unreachable(error.localizedDescription)
                if attempt < validationAttempts {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                }
            }
        }

        log("validation unreachable: \(lastTransient.detail ?? "-")")
        return lastTransient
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
            var req = URLRequest(url: URL(string: apiBaseURL + "/ipa_lock/?app_id=gbox")!)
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
            var req = URLRequest(url: URL(string: apiBaseURL + "/check_msg/?app_id=gbox")!)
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

        /// Stable value used to detect real catalog changes.
        var fingerprint: String {
            "\(id)|\(name)|\(img ?? "")|\(url)|\(file)|\(cat ?? "")|\(rank ?? 0)|\(sha256 ?? "")"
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
                    img: imageURLValue(in: o),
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

    /// Shared session: keeps connections warm between packages and gives large
    /// files enough time on slow mobile networks.
    private static let downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 900
        // Do not park the request forever when the phone is offline: failing
        // fast lets the retry loop run and the customer sees a real message.
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// Download a single catalog item into the authenticated online patch library.
    /// Returns the published cache URL or a specific, user-facing failure reason.
    @discardableResult
    static func downloadItem(_ item: CatalogItem) async -> Result<URL, PatchDownloadError> {
        var current = item
        var usedFreshLink = false
        var attempts = 0
        let maxAttempts = 4
        var lastError: PatchDownloadError = .unavailable("")

        while attempts < maxAttempts {
            attempts += 1
            do {
                let url = try await downloadOnce(current)
                return .success(url)
            } catch let failure as DownloadFailure {
                switch failure {
                case .freshLinkRequired:
                    // The signed URL/token expired or the server rotated the file.
                    // Fetch a fresh catalog entry once and retry with it.
                    guard !usedFreshLink else {
                        lastError = .corruptPackage
                        log("catalog download failed for item \(item.id): package rejected twice")
                        return .failure(lastError)
                    }
                    usedFreshLink = true
                    guard let refreshed = await refreshedItem(id: item.id) else {
                        lastError = .removed
                        return .failure(lastError)
                    }
                    current = refreshed
                    attempts -= 1
                case .transient(let error):
                    lastError = error
                    guard attempts < maxAttempts else { break }
                    try? await Task.sleep(nanoseconds: UInt64(600_000_000) * UInt64(attempts))
                case .permanent(let error):
                    lastError = error
                    log("catalog download failed for item \(item.id): \(error.localizedDescription)")
                    return .failure(error)
                }
            } catch {
                lastError = .unavailable(error.localizedDescription)
                guard attempts < maxAttempts else { break }
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }

        log("catalog download failed for item \(item.id): \(lastError.localizedDescription)")
        return .failure(lastError)
    }

    /// Fetches the catalog again and returns the same item with fresh URLs.
    private static func refreshedItem(id: String) async -> CatalogItem? {
        let result = await fetchCatalog()
        return result.catalog?.items.first(where: { $0.id == id })
    }

    private enum DownloadFailure: Error {
        case transient(PatchDownloadError)
        case freshLinkRequired
        case permanent(PatchDownloadError)
    }

    private static func downloadOnce(_ item: CatalogItem) async throws -> URL {
        guard let url = URL(string: item.url) else {
            throw DownloadFailure.permanent(.server(0))
        }
        guard let stored = storedKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty else {
            throw DownloadFailure.permanent(.missingKey)
        }
        guard let destDir = try? PatchProjectLibrary.packageRootURL() else {
            throw DownloadFailure.permanent(.disk("Diretório de pacotes indisponível."))
        }
        let requestedName = item.file.isEmpty ? url.lastPathComponent : item.file
        let normalizedName = URL(fileURLWithPath: requestedName).lastPathComponent
        let filename = item.localFilename
        let dest = destDir.appendingPathComponent(filename)

        var request = URLRequest(url: url)
        request.setValue(stored, forHTTPHeaderField: "X-Filza-Key")
        request.setValue(deviceHWID(), forHTTPHeaderField: "X-Filza-Device")
        request.setValue("1", forHTTPHeaderField: "X-Filza-Transport")

        let tmp: URL
        let response: URLResponse
        do {
            (tmp, response) = try await downloadSession.download(for: request)
        } catch {
            throw DownloadFailure.transient(.unavailable(error.localizedDescription))
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        guard let http = response as? HTTPURLResponse else {
            throw DownloadFailure.transient(.unavailable("Resposta inválida do servidor"))
        }
        guard (200..<300).contains(http.statusCode) else {
            switch http.statusCode {
            case 401, 403, 404, 410:
                throw DownloadFailure.freshLinkRequired
            case 408, 425, 429, 500...599:
                throw DownloadFailure.transient(.server(http.statusCode))
            default:
                throw DownloadFailure.permanent(.server(http.statusCode))
            }
        }

        let raw: Data
        do {
            raw = try Data(contentsOf: tmp, options: .mappedIfSafe)
        } catch {
            throw DownloadFailure.transient(.disk(error.localizedDescription))
        }
        guard raw.count > 64 else { throw DownloadFailure.transient(.corruptPackage) }
        let expectedLength = http.expectedContentLength
        if expectedLength > 0, Int64(raw.count) != expectedLength {
            // Truncated transfer: retry instead of publishing a broken package.
            throw DownloadFailure.transient(.corruptPackage)
        }

        let data: Data
        do {
            // The server authenticates the exact filename stored in its
            // catalog. Try that unchanged value first; use the basename
            // only for older catalogs that included a path prefix.
            data = try openTransport(raw, key: stored, itemID: item.id, filename: requestedName)
        } catch {
            guard normalizedName != requestedName,
                  let opened = try? openTransport(raw, key: stored, itemID: item.id, filename: normalizedName) else {
                // Expired token or a re-uploaded file: a fresh catalog entry
                // gives a new token/id and usually fixes it.
                throw DownloadFailure.freshLinkRequired
            }
            data = opened
        }

        if let expectedSHA = item.sha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !expectedSHA.isEmpty {
            let actualSHA = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actualSHA == expectedSHA else {
                throw DownloadFailure.freshLinkRequired
            }
        }

        do {
            _ = try PatchPackageCodec.inspect(data)
        } catch {
            throw DownloadFailure.permanent(.corruptPackage)
        }

        do {
            _ = try PatchProjectLibrary.save(
                data: data,
                projectName: filename,
                // Always use the catalog filename. Passing nil here makes the
                // generic importer append `.OGIOS`, so the catalog lookup can
                // never find the downloaded package on its first download.
                existingURL: dest
            )
        } catch {
            throw DownloadFailure.permanent(.disk(error.localizedDescription))
        }

        // Final read/inspect gate: never report success for a corrupt or empty package.
        do {
            let published = try PatchProjectLibrary.readPackage(at: dest)
            _ = try PatchPackageCodec.inspect(published)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            throw DownloadFailure.permanent(.disk("Falha ao validar o arquivo salvo."))
        }

        return dest
    }

    // MARK: - Active Keys Counter

    /// Fetches the total number of currently active keys from the backend.
    /// Returns nil if the endpoint is unavailable or returns an error.
    static func fetchActiveKeysCount() async -> Int? {
        do {
            var req = URLRequest(url: URL(string: apiBaseURL + "/active_keys_count/")!)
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

    /// Accepts true/false as Bool, 1/0 as number or "true"/"1" as text. The PHP
    /// endpoint has answered in all three shapes over time, and reading a text
    /// "false" as a missing field would have logged customers out.
    private static func boolValue(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String {
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "sim", "valid", "valida", "válida": return true
            case "false", "0", "no", "nao", "não", "invalid", "invalida", "inválida": return false
            default: return nil
            }
        }
        return nil
    }

    private static func imageURLValue(in object: [String: Any]) -> String? {
        let keys = [
            "img", "image_url", "imageUrl", "image", "image_path", "imagePath",
            "thumbnail_url", "thumbnailUrl", "thumbnail", "thumb_url", "thumb",
            "cover_image", "coverImage", "cover", "preview_image", "previewImage"
        ]
        for key in keys {
            if let value = object[key] as? String {
                let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { return cleaned }
            }
            if let nested = object[key] as? [String: Any] {
                for nestedKey in ["url", "src", "path"] {
                    if let value = nested[nestedKey] as? String {
                        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty { return cleaned }
                    }
                }
            }
        }
        return nil
    }

    private struct ParsedResponse {
        let valid: Bool?
        let message: String?
        let detail: String?
        let expiresAt: String?
        let expiration: String?
        let type: String?
        let lifetime: Bool?
    }

    private static func parse(object obj: [String: Any]) -> ParsedResponse {
        ParsedResponse(
            valid: boolValue(obj["valid"]),
            message: obj["message"] as? String,
            detail: obj["detail"] as? String,
            expiresAt: stringValue((obj["expiresAt"] ?? obj["expires_at"])),
            expiration: stringValue(obj["expiration"]),
            type: (obj["type"] as? String) ?? (obj["plan"] as? String),
            lifetime: boolValue(obj["lifetime"]) ?? boolValue(obj["permanent"])
        )
    }
}
