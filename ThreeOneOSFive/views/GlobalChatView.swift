import SwiftUI
import PhotosUI
import UIKit
import AVFoundation
import AVKit
import UserNotifications

private struct GlobalChatEnvelope: Decodable {
    let ok: Bool?
    let profile: Profile?
    let users: [User]?
    let messages: [GlobalChatMessage]
    let typingUsers: [User]?
    struct Profile: Decodable { let username: String?; let displayName: String?; let avatarUrl: String?; enum CodingKeys: String, CodingKey { case username, displayName, display_name, avatarUrl, avatar_url }; init(from decoder: Decoder) throws { let c = try decoder.container(keyedBy: CodingKeys.self); username = try? c.decode(String.self, forKey: .username); displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name)); avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url)) } }
    struct User: Decodable, Identifiable { let username: String; var id: String { username } }
}
private func chatResponseID(_ value: Any?) -> String? {
    if let value = value as? String, !value.isEmpty { return value }
    if let value = value as? NSNumber { return value.stringValue }
    guard let object = value as? [String: Any] else { return nil }
    for key in ["id", "conversation_id", "conversationId"] {
        if let id = chatResponseID(object[key]) { return id }
    }
    for key in ["conversation", "data", "result", "payload"] {
        if let id = chatResponseID(object[key]) { return id }
    }
    return nil
}
private func chatResponseIDFromLocation(_ value: String?) -> String? {
    guard let value, let url = URL(string: value) else { return nil }
    if let queryID = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { ["id", "conversation_id", "conversationId"].contains($0.name) })?.value, !queryID.isEmpty { return queryID }
    let last = url.pathComponents.last ?? ""
    return last.isEmpty || last == "/" ? nil : last
}
private struct GlobalChatReaction: Codable, Identifiable, Equatable {
    let emoji: String; let count: Int; let reacted: Bool
    var id: String { emoji }
}
private func localChatTimestamp(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "" }
    let utc = DateFormatter(); utc.locale = Locale(identifier: "en_US_POSIX"); utc.timeZone = TimeZone(secondsFromGMT: 0); utc.dateFormat = "yyyy-MM-dd HH:mm:ss"
    guard let date = utc.date(from: raw) else { return raw }
    let local = DateFormatter(); local.locale = Locale(identifier: "pt_BR"); local.timeZone = .current; local.dateFormat = "dd/MM HH:mm"
    return local.string(from: date)
}
private struct GlobalChatMessage: Codable, Identifiable, Equatable {
    let id: String; let username: String; let displayName: String?; let avatarUrl: String?; let text: String?; let imageUrl: String?; let audioUrl: String?; let videoUrl: String?
    let replyToId: String?; let replyUsername: String?; let replyText: String?; let createdAt: String?
    let editedAt: String?; let deletedAt: String?; let pinned: Bool; let reactions: [GlobalChatReaction]; let isMine: Bool; let isRegistered: Bool; let verifiedTier: String?
    enum CodingKeys: String, CodingKey { case id, username, displayName, display_name, avatarUrl, avatar_url, text, imageUrl, audioUrl, videoUrl, video_url, replyToId, replyUsername, replyText, createdAt, editedAt, deletedAt, pinned, reactions, isMine, isRegistered, verifiedTier }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(String.self, forKey: .id) { id = value } else { id = String(try c.decode(Int.self, forKey: .id)) }
        username = (try? c.decode(String.self, forKey: .username)) ?? "Usuário"
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name))
        avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url))
        text = try? c.decode(String.self, forKey: .text); imageUrl = try? c.decode(String.self, forKey: .imageUrl); audioUrl = try? c.decode(String.self, forKey: .audioUrl); videoUrl = (try? c.decode(String.self, forKey: .videoUrl)) ?? (try? c.decode(String.self, forKey: .video_url))
        if let value = try? c.decode(String.self, forKey: .replyToId) { replyToId = value } else if let value = try? c.decode(Int.self, forKey: .replyToId) { replyToId = String(value) } else { replyToId = nil }
        replyUsername = try? c.decode(String.self, forKey: .replyUsername); replyText = try? c.decode(String.self, forKey: .replyText); createdAt = try? c.decode(String.self, forKey: .createdAt)
        editedAt = try? c.decode(String.self, forKey: .editedAt); deletedAt = try? c.decode(String.self, forKey: .deletedAt); pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
        reactions = (try? c.decode([GlobalChatReaction].self, forKey: .reactions)) ?? []; isMine = (try? c.decode(Bool.self, forKey: .isMine)) ?? false; isRegistered = (try? c.decode(Bool.self, forKey: .isRegistered)) ?? false; verifiedTier = try? c.decode(String.self, forKey: .verifiedTier)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(username, forKey: .username)
        try c.encodeIfPresent(displayName, forKey: .displayName); try c.encodeIfPresent(avatarUrl, forKey: .avatarUrl)
        try c.encodeIfPresent(text, forKey: .text); try c.encodeIfPresent(imageUrl, forKey: .imageUrl)
        try c.encodeIfPresent(audioUrl, forKey: .audioUrl); try c.encodeIfPresent(videoUrl, forKey: .videoUrl)
        try c.encodeIfPresent(replyToId, forKey: .replyToId); try c.encodeIfPresent(replyUsername, forKey: .replyUsername)
        try c.encodeIfPresent(replyText, forKey: .replyText); try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(editedAt, forKey: .editedAt); try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try c.encode(pinned, forKey: .pinned); try c.encode(reactions, forKey: .reactions)
        try c.encode(isMine, forKey: .isMine); try c.encode(isRegistered, forKey: .isRegistered)
        try c.encodeIfPresent(verifiedTier, forKey: .verifiedTier)
    }
}
enum ChatLocalHistoryPolicy {
    private static let installationCutoffKey = "chat.localHistory.installationCutoff.v1"
    private static let privateConversationCacheKey = "privateChat.conversations.v1"

    static func installationCutoff() -> Date {
        let defaults = UserDefaults.standard
        if let saved = defaults.object(forKey: installationCutoffKey) as? Date { return saved }
        let hadLocalChatState = defaults.data(forKey: privateConversationCacheKey) != nil
            || defaults.bool(forKey: "globalChat.badgeBaselineInitialized.v1")
            || defaults.string(forKey: "globalChat.lastSeenMessageID") != nil
        let cutoff = hadLocalChatState ? Date.distantPast : Date()
        defaults.set(cutoff, forKey: installationCutoffKey)
        return cutoff
    }

    static func isAfterInstallation(_ raw: String?) -> Bool {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return false }
        let cutoff = installationCutoff()
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) { return date >= cutoff }
        }
        if let date = ISO8601DateFormatter().date(from: raw) { return date >= cutoff }
        return false
    }

    static func filterPrivateMessageRows(_ rows: [[String: Any]], preserving cachedIDs: Set<String>) -> [[String: Any]] {
        rows.filter { row in
            let rawID = row["id"] ?? row["messageId"] ?? row["message_id"]
            guard let id = (rawID as? String) ?? (rawID as? NSNumber)?.stringValue, !id.isEmpty else { return false }
            if cachedIDs.contains(id) { return true }
            let createdAt = (row["createdAt"] as? String) ?? (row["created_at"] as? String)
            return isAfterInstallation(createdAt)
        }
    }

    static func cachePrivateConversationRows(_ rows: [[String: Any]]) -> Set<String> {
        let defaults = UserDefaults.standard
        var cached = defaults.data(forKey: privateConversationCacheKey)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        var eligibleIDs = Set<String>()

        func id(_ row: [String: Any]) -> String? {
            let value = row["id"] ?? row["conversationId"] ?? row["conversation_id"]
            if let string = value as? String, !string.isEmpty { return string }
            if let number = value as? NSNumber { return number.stringValue }
            return nil
        }
        func unreadCount(_ row: [String: Any]) -> Int {
            let value = row["unreadCount"] ?? row["unread_count"] ?? row["unread"]
            if let number = value as? NSNumber { return number.intValue }
            if let string = value as? String { return Int(string) ?? 0 }
            return 0
        }
        func updatedAt(_ row: [String: Any]) -> String? {
            (row["updatedAt"] as? String) ?? (row["updated_at"] as? String)
                ?? (row["lastMessageAt"] as? String) ?? (row["last_message_at"] as? String)
        }

        for row in rows {
            guard let conversationID = id(row), conversationID.lowercased() != "global" else { continue }
            let isGlobal = (row["isGlobal"] as? Bool) ?? (row["is_global"] as? Bool) ?? false
            guard !isGlobal else { continue }
            let cachedIndex = cached.firstIndex(where: { id($0) == conversationID })
            let hasNewUnreadMessage = unreadCount(row) > 0
                && (updatedAt(row).map { isAfterInstallation($0) } ?? false)
            guard cachedIndex != nil || hasNewUnreadMessage else { continue }

            var merged = cachedIndex.map { cached[$0] } ?? [:]
            for (key, value) in row where !(value is NSNull) {
                if key == "title", let title = value as? String, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let oldTitle = merged["title"] as? String, !oldTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                merged[key] = value
            }
            if (merged["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                merged["title"] = (merged["displayName"] as? String)
                    ?? (merged["display_name"] as? String)
                    ?? (merged["username"] as? String)
                    ?? "Conversa"
            }
            if merged["isGlobal"] as? Bool == nil { merged["isGlobal"] = false }
            if let cachedIndex { cached[cachedIndex] = merged } else { cached.append(merged) }
            eligibleIDs.insert(conversationID)
        }

        if JSONSerialization.isValidJSONObject(cached),
           let data = try? JSONSerialization.data(withJSONObject: cached) {
            defaults.set(data, forKey: privateConversationCacheKey)
        }
        return eligibleIDs
    }
}

@MainActor private final class GlobalChatStore: ObservableObject {
    @Published var messages: [GlobalChatMessage] = []; @Published var users: [GlobalChatEnvelope.User] = []; @Published var typingUsers: [GlobalChatEnvelope.User] = []
    @Published var username: String?; @Published var displayName: String?; @Published var avatarUrl: String?; @Published var error: String?; @Published var sending = false; @Published var remaining = 0; @Published var unread = 0
    @Published var cachedAvatarData: Data? = UserDefaults.standard.data(forKey: "sharedProfile.avatarData")
    private var lastID: String?; private var lastSentAt: Date?; private var timer: Task<Void, Never>?; private var unreadKey = "globalChat.lastSeenMessageID"
    private static let messagesCacheKey = "globalChat.messages.v1"
    init() {
        _ = ChatLocalHistoryPolicy.installationCutoff()
        if let data = UserDefaults.standard.data(forKey: Self.messagesCacheKey),
           let cached = try? JSONDecoder().decode([GlobalChatMessage].self, from: data) {
            messages = Array(cached.suffix(300))
            lastID = messages.last?.id
        }
    }
    private func persistMessages() {
        let cached = Array(messages.suffix(300))
        guard let data = try? JSONEncoder().encode(cached) else { return }
        UserDefaults.standard.set(data, forKey: Self.messagesCacheKey)
    }
    func start() {
        unread = 0
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        timer?.cancel()
        timer = Task { while !Task.isCancelled { await poll(); try? await Task.sleep(nanoseconds: 2_000_000_000) } }
    }
    func stop() { timer?.cancel(); timer = nil }
    func syncAccountProfileIfNeeded() async {
        guard let token = LicenseCredentialStore.string(for: "gbox-account-token"), !token.isEmpty else { return }
        do {
            let data = try await request(path: "/auth/account/me")
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let account = root["profile"] as? [String: Any],
                  let accountUsername = account["username"] as? String,
                  !accountUsername.isEmpty else { return }
            let body = try JSONSerialization.data(withJSONObject: ["username": accountUsername])
            _ = try await request(path: "/global-chat/profile", method: "POST", body: body)
            UserDefaults.standard.set(accountUsername.lowercased(), forKey: "gbox-account-chat-linked-username")
            UserDefaults.standard.set(accountUsername, forKey: "sharedProfile.username")
            if let name = account["displayName"] as? String { UserDefaults.standard.set(name, forKey: "sharedProfile.displayName") }
            cachedAvatarData = UserDefaults.standard.data(forKey: "sharedProfile.avatarData")
        } catch {
            self.error = error.localizedDescription
        }
    }
    func poll(search: String? = nil) async {
        do {
            var path = "/global-chat"
            if let search, !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { path += "?search=\((search.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)) ?? search)" }
            let data = try await request(path: path); let result = try JSONDecoder().decode(GlobalChatEnvelope.self, from: data)
            username = result.profile?.username; displayName = result.profile?.displayName; avatarUrl = result.profile?.avatarUrl; cachedAvatarData = UserDefaults.standard.data(forKey: "sharedProfile.avatarData"); users = result.users ?? []; typingUsers = (result.typingUsers ?? []).filter { $0.username != username }
            let cachedIDs = Set(messages.map(\.id))
            let incoming = result.messages.filter { cachedIDs.contains($0.id) || ChatLocalHistoryPolicy.isAfterInstallation($0.createdAt) }
            if search == nil || search?.isEmpty == true {
                let baseline = UserDefaults.standard.string(forKey: unreadKey)
                let fresh = lastID == nil ? incoming : incoming.filter { !messages.contains($0) && $0.id != baseline }
                if !fresh.isEmpty {
                    unread += fresh.count
                    scheduleChatNotification(for: fresh.last!)
                }
                var byID = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
                for message in incoming { byID[message.id] = message }
                messages = byID.values.sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
                if let id = incoming.last?.id { lastID = id }
                UserDefaults.standard.set(unread, forKey: "globalChat.unreadCount")
                persistMessages()
            } else { messages = incoming }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    func setUsername(_ value: String) async -> String? {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...24).contains(clean.count), clean.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return "Use um apelido único com 3 a 24 letras, números ou _." }
        do { let body = try JSONSerialization.data(withJSONObject: ["username": clean]); _ = try await request(path: "/global-chat/profile", method: "POST", body: body); username = clean; UserDefaults.standard.set(clean, forKey: "sharedProfile.username"); await poll(); return nil } catch { return error.localizedDescription }
    }
    func send(text: String, image: Data?, audio: Data?, video: Data?, reply: GlobalChatMessage?) async -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !sending else { return nil }; guard !clean.isEmpty || image != nil || audio != nil || video != nil else { return "Escreva uma mensagem ou grave uma mídia." }
        let wait = 5 - Int(Date().timeIntervalSince(lastSentAt ?? .distantPast)); guard wait <= 0 else { return "Aguarde \(wait) s para enviar outra mensagem." }
        sending = true; defer { sending = false }
        do {
            let boundary = "GlobalChat-\(UUID().uuidString)"; var body = Data(); appendField("text", value: clean, boundary: boundary, to: &body)
            if let reply { appendField("reply_to_id", value: reply.id, boundary: boundary, to: &body) }
            if let image { body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"chat-image.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"); body.append(image); body.appendUTF8("\r\n") }
            if let audio { body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"chat-audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n"); body.append(audio); body.appendUTF8("\r\n") }
            if let video { body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"video\"; filename=\"chat-video.mp4\"\r\nContent-Type: video/mp4\r\n\r\n"); body.append(video); body.appendUTF8("\r\n") }
            body.appendUTF8("--\(boundary)--\r\n"); var req = try makeRequest(path: "/global-chat/messages", method: "POST", body: body); req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type"); _ = try await sendRequest(req)
            lastSentAt = Date(); startCooldown(); await poll(); return nil
        } catch { if let e = error as? ChatError, case .server(_, 429) = e { startCooldown() }; return error.localizedDescription }
    }
    func typingHeartbeat() async { do { let body = try JSONSerialization.data(withJSONObject: [String: String]()); _ = try await request(path: "/global-chat/typing", method: "POST", body: body) } catch { } }
    func react(_ m: GlobalChatMessage, emoji: String) async { await mutate(path: "/global-chat/messages/\(m.id)/reactions", method: "POST", payload: ["emoji": emoji]) }
    func edit(_ m: GlobalChatMessage, text: String) async { await mutate(path: "/global-chat/messages/\(m.id)", method: "PUT", payload: ["text": text]) }
    func delete(_ m: GlobalChatMessage) async { await mutate(path: "/global-chat/messages/\(m.id)", method: "DELETE") }
    func report(_ m: GlobalChatMessage, reason: String) async { await mutate(path: "/global-chat/messages/\(m.id)/reports", method: "POST", payload: ["reason": reason]) }
    private func mutate(path: String, method: String, payload: [String: String]? = nil) async { do { let body = try payload.map { try JSONSerialization.data(withJSONObject: $0) }; _ = try await request(path: path, method: method, body: body); await poll() } catch { self.error = error.localizedDescription } }
    private func appendField(_ name: String, value: String, boundary: String, to data: inout Data) { data.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n") }
    private func startCooldown() { remaining = 5; Task { for v in stride(from: 5, through: 1, by: -1) { self.remaining = v; try? await Task.sleep(nanoseconds: 1_000_000_000) }; self.remaining = 0 } }
    private func scheduleChatNotification(for message: GlobalChatMessage) {
        let content = UNMutableNotificationContent()
        content.title = "Nova mensagem no Chat Global"
        content.body = "@\(message.username): \(message.text?.isEmpty == false ? message.text! : "Mensagem de mídia")"
        content.sound = .default
        content.threadIdentifier = "global-chat"
        let request = UNNotificationRequest(identifier: "global-chat-\(message.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    private func request(path: String, method: String = "GET", body: Data? = nil) async throws -> Data { try await sendRequest(makeRequest(path: path, method: method, body: body)) }
    private func makeRequest(path: String, method: String, body: Data?) throws -> URLRequest { guard var req = FilzaLicense.makeChatRequest(path: path, method: method, body: body) else { throw ChatError.missingKey }; if let sellerToken = LicenseCredentialStore.string(for: "verified-seller-token"), !sellerToken.isEmpty { req.setValue(sellerToken, forHTTPHeaderField: "X-Verified-Seller-Token") }; return req }
    private func sendRequest(_ req: URLRequest) async throws -> Data { let (data, response) = try await URLSession.shared.data(for: req); guard let http = response as? HTTPURLResponse else { throw ChatError.invalid }; guard (200..<300).contains(http.statusCode) else { let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]; throw ChatError.server(d?["message"] as? String ?? d?["detail"] as? String ?? d?["error"] as? String ?? "HTTP \(http.statusCode)", http.statusCode) }; return data }
}
private enum ChatError: LocalizedError { case missingKey, invalid, server(String, Int); var errorDescription: String? { switch self { case .missingKey: return "Ative uma chave válida para acessar o chat."; case .invalid: return "O servidor não confirmou a conversa. Verifique a sessão e tente novamente."; case .server(let text, _): return text } } }
@MainActor private final class GlobalChatBadgeStore: ObservableObject {
    @Published private(set) var unread = 0
    private var timer: Task<Void, Never>?
    private var latestID: String?
    private var didInitializeUnreadBaseline = UserDefaults.standard.bool(forKey: "globalChat.badgeBaselineInitialized.v1")
    init() {
        if didInitializeUnreadBaseline,
           let lastSeen = UserDefaults.standard.string(forKey: "globalChat.lastSeenMessageID"), !lastSeen.isEmpty {
            unread = UserDefaults.standard.integer(forKey: "globalChat.unreadCount")
        } else {
            unread = 0
            UserDefaults.standard.set(0, forKey: "globalChat.unreadCount")
        }
    }
    func start() { timer?.cancel(); timer = Task { while !Task.isCancelled { await poll(); try? await Task.sleep(nanoseconds: 5_000_000_000) } } }
    func stop() { timer?.cancel(); timer = nil }
    func markSeen() {
        unread = 0
        UserDefaults.standard.set(0, forKey: "globalChat.unreadCount")
        if let current = latestID, !current.isEmpty {
            UserDefaults.standard.set(current, forKey: "globalChat.lastSeenMessageID")
        } else {
            UserDefaults.standard.removeObject(forKey: "globalChat.lastSeenMessageID")
        }
    }
    private func poll() async {
        guard let request = FilzaLicense.makeChatRequest(path: "/global-chat") else { return }
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true, let result = try? JSONDecoder().decode(GlobalChatEnvelope.self, from: data), let newest = result.messages.last else { return }
        latestID = newest.id
        guard didInitializeUnreadBaseline else {
            didInitializeUnreadBaseline = true
            UserDefaults.standard.set(true, forKey: "globalChat.badgeBaselineInitialized.v1")
            UserDefaults.standard.set(newest.id, forKey: "globalChat.lastSeenMessageID")
            unread = 0
            UserDefaults.standard.set(0, forKey: "globalChat.unreadCount")
            return
        }
        let savedValue = UserDefaults.standard.string(forKey: "globalChat.lastSeenMessageID")
        guard let savedID = savedValue.flatMap({ $0.isEmpty ? nil : $0 }) else {
            unread = 0
            UserDefaults.standard.set(0, forKey: "globalChat.unreadCount")
            UserDefaults.standard.set(newest.id, forKey: "globalChat.lastSeenMessageID")
            return
        }
        if newest.id == savedID {
            unread = 0
        } else if let index = result.messages.firstIndex(where: { $0.id == savedID }) {
            unread = min(99, max(0, result.messages.distance(from: index, to: result.messages.endIndex) - 1))
        } else {
            unread = min(99, result.messages.count)
        }
        UserDefaults.standard.set(unread, forKey: "globalChat.unreadCount")
    }
}
private struct GlobalChatRemoteImage: View {
    let filename: String; @State private var image: UIImage?; @State private var failed = false
    var body: some View { Group { if let image { Image(uiImage: image).resizable().scaledToFit() } else if failed { Label("Imagem indisponível", systemImage: "photo").font(.caption).foregroundStyle(.secondary) } else { ProgressView() } }.frame(maxWidth: .infinity, maxHeight: 240).clipShape(RoundedRectangle(cornerRadius: 12)).task { await load() } }
    private func load() async { guard !filename.contains("/"), let request = FilzaLicense.makeChatRequest(path: "/global-chat/images/\(filename)") else { failed = true; return }; do { let (data, response) = try await URLSession.shared.data(for: request); guard (response as? HTTPURLResponse)?.statusCode == 200, let loaded = UIImage(data: data) else { failed = true; return }; image = loaded } catch { failed = true } }
}
private struct GlobalChatRemoteVideo: View {
    let filename: String; @State private var player: AVPlayer?; @State private var failed = false
    var body: some View { Group { if let player { VideoPlayer(player: player).onAppear { player.play() } } else if failed { Label("Vídeo indisponível", systemImage: "video.slash").font(.caption).foregroundStyle(.secondary) } else { ProgressView() } }.frame(maxWidth: .infinity).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 12)).task { await load() } }
    private func load() async { guard !filename.contains("/"), let request = FilzaLicense.makeChatRequest(path: "/global-chat/videos/\(filename)") else { failed = true; return }; do { let (data, response) = try await URLSession.shared.data(for: request); guard (response as? HTTPURLResponse)?.statusCode == 200 else { failed = true; return }; let url = FileManager.default.temporaryDirectory.appendingPathComponent("remote-chat-video-\(UUID().uuidString).mp4"); try data.write(to: url, options: .atomic); player = AVPlayer(url: url) } catch { failed = true } }
}
private extension Data { mutating func appendUTF8(_ value: String) { if let data = value.data(using: .utf8) { append(data) } } }

struct GlobalChatView: View {
    var onPrivateConversationUpdate: ((String, String, String?, String?, String?, String?, String?) -> Void)? = nil
    var onClose: (() -> Void)? = nil
    @StateObject private var store = GlobalChatStore(); @Environment(\.scenePhase) private var scenePhase; @Environment(\.dismiss) private var dismiss; @FocusState private var inputFocused: Bool
    @State private var draft = ""; @State private var selectedPhoto: PhotosPickerItem?; @State private var selectedVideo: PhotosPickerItem?; @State private var imageData: Data?; @State private var videoData: Data?; @State private var videoPreviewURL: URL?; @State private var videoSourceURL: URL?; @State private var videoDuration: Double?; @State private var videoTrimStart = 0.0; @State private var videoTrimEnd = 60.0; @State private var videoNeedsTrim = false; @State private var videoProcessing = false; @State private var audioData: Data?
    @State private var reply: GlobalChatMessage?; @State private var issue: String?; @State private var showProfile = false; @State private var showImageEditor = false; @State private var privateConversation: ConversationSummary?; @State private var profileDraft = ""; @State private var isSettingProfile = false; @State private var sendingTask = false
    @State private var searchText = ""; @State private var searchTask: Task<Void, Never>?; @State private var typingTask: Task<Void, Never>?; @State private var recording = false; @State private var audioLocked = false; @State private var audioCancelArmed = false; @State private var recorder: AVAudioRecorder?; @State private var recordURL: URL?; @State private var recordingAllowed = false
    @State private var player: AVAudioPlayer?; @State private var previewPlayer: AVAudioPlayer?; @State private var previewingRecording = false; @State private var playingID: String?; @State private var playbackRate = 1.0; @State private var showMicPrompt = false
    var body: some View {
        VStack(spacing: 0) {
            HStack { VStack(alignment: .leading, spacing: 3) { Text("CHAT GLOBAL").font(.system(size: 10, weight: .black, design: .monospaced)).foregroundStyle(AppTheme.cyberBlue); Text("\(store.users.count) membros").font(.caption).foregroundStyle(.white.opacity(0.6)) }; Spacer(); Button { profileDraft = store.username ?? ""; showProfile = true } label: { Label(store.username.map { "@\($0)" } ?? "Definir apelido", systemImage: "person.crop.circle").font(.caption.weight(.bold)) }; Button { if let onClose = onClose { onClose() } else { dismiss() } } label: { Image(systemName: "chevron.down.circle.fill").font(.title3) }.accessibilityLabel("Fechar Chat Global") }.padding()
            globalHistorySearchBar
            if let error = store.error { Text(error).font(.caption).foregroundStyle(AppTheme.secondaryAccent).padding(.horizontal) }
            ScrollViewReader { proxy in ScrollView { LazyVStack(spacing: 10) {
                ForEach(store.messages.filter(\.pinned)) { message in HStack { Image(systemName: "pin.fill"); Text(message.text ?? "Mensagem fixada").lineLimit(2); Spacer() }.font(.caption).padding(9).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.cyberBlue.opacity(0.16), in: RoundedRectangle(cornerRadius: 9)).id("pin-\(message.id)") }
                if !store.typingUsers.isEmpty { Text(store.typingUsers.map { "@\($0.username)" }.joined(separator: ", ") + (store.typingUsers.count == 1 ? " está digitando…" : " estão digitando…")).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                ForEach(store.messages) { message in messageRow(message).id(message.id).onTapGesture { reply = message }.simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in if v.translation.width > 48 && abs(v.translation.height) < 40 { reply = message } }).contextMenu { messageMenu(message) } }
            }.padding(12) }.onChange(of: store.messages.count) { _ in if let id = store.messages.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } } }
            if let query = mentionQuery { let matches = Array(store.users.filter { query.isEmpty || $0.username.localizedCaseInsensitiveContains(query) }.prefix(5)); if !matches.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(matches) { user in Button("@\(user.username)") { selectMention(user.username) }.font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 7).background(AppTheme.cyberBlue.opacity(0.72), in: Capsule()) } } }.padding(.horizontal, 12).padding(.bottom, 5) } }
            if let reply { HStack { Text("Respondendo a @\(reply.username): \(reply.text ?? "mídia")").lineLimit(1).font(.caption); Spacer(); Button { self.reply = nil } label: { Image(systemName: "xmark.circle.fill") } }.padding(.horizontal).padding(.vertical, 6) }
            if let imageData, let image = UIImage(data: imageData) { HStack { Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8)); Button("Editar") { showImageEditor = true }.font(.caption); Button("Remover") { self.imageData = nil; selectedPhoto = nil }; Spacer() }.padding(.horizontal) }
            if let videoPreviewURL { HStack { VideoPlayer(player: AVPlayer(url: videoPreviewURL)).frame(width: 150, height: 86).clipShape(RoundedRectangle(cornerRadius: 8)); VStack(alignment: .leading, spacing: 4) { Text(videoNeedsTrim ? "Corte obrigatório" : "Vídeo selecionado").font(.caption.weight(.bold)); Text("\(Int(videoDuration ?? 0))s / 60s").font(.caption2).foregroundStyle(videoNeedsTrim ? AppTheme.secondaryAccent : Color.white.opacity(0.6)); if videoNeedsTrim { Slider(value: $videoTrimStart, in: 0...max(0, videoTrimEnd - 1), step: 1); Slider(value: $videoTrimEnd, in: min(60, videoTrimStart + 1)...max(min(60, videoDuration ?? 60), videoTrimStart + 1), step: 1); Button { Task { await trimVideo() } } label: { Label(videoProcessing ? "Cortando…" : "Cortar trecho", systemImage: "scissors") }.disabled(videoProcessing) } else { Button("Remover") { removeVideo() }.font(.caption) } }; Spacer() }.padding(.horizontal) }
            if recording || audioData != nil { HStack(spacing: 10) { Image(systemName: audioCancelArmed ? "trash.fill" : (audioLocked ? "lock.fill" : "waveform")).foregroundStyle(audioCancelArmed ? Color.red : (audioLocked ? AppTheme.secondaryAccent : Color.red)); Text(recording ? (audioCancelArmed ? "Solte para cancelar" : (audioLocked ? "Áudio travado — revise antes de enviar" : "Gravando… arraste para cima para travar")) : "Prévia do áudio").font(.caption).foregroundStyle(.white); Spacer(minLength: 4); if recording { if audioLocked { Button { finishRecording(); previewRecording() } label: { Label("Pré-visualizar", systemImage: "play.circle.fill") }.font(.caption.weight(.bold)) } } else { Button { previewRecording() } label: { Label(previewingRecording ? "Pausar" : "Ouvir", systemImage: previewingRecording ? "pause.fill" : "play.fill") }.font(.caption) }; Button { cancelRecording() } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Descartar áudio") }.padding(.horizontal).padding(.vertical, 6).background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 10) }
            HStack(spacing: 6) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) { Image(systemName: "photo").frame(width: 34, height: 42) }.accessibilityLabel("Escolher imagem")
                PhotosPicker(selection: $selectedVideo, matching: .videos) { Image(systemName: "video").frame(width: 34, height: 42) }.accessibilityLabel("Escolher vídeo de até 60 segundos")
                if audioData == nil { Image(systemName: audioCancelArmed ? "trash.fill" : (recording ? (audioLocked ? "lock.fill" : "mic.fill") : "mic.fill")).foregroundStyle(recording ? .red : .white).frame(width: 34, height: 42).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { value in if !recording { requestAndRecord() }; guard recording, !audioLocked else { return }; audioCancelArmed = value.translation.width < -80; if value.translation.height < -45 { audioLocked = true; audioCancelArmed = false } }.onEnded { _ in if recording && audioCancelArmed { cancelRecording() } else if recording && !audioLocked { finishRecording() } }).accessibilityLabel(recording ? "Gravando áudio" : "Segure para gravar áudio") }
                if recording || audioData != nil || videoData != nil { Spacer(minLength: 0) } else { TextField("Mensagem ou @menção…", text: $draft, axis: .vertical).lineLimit(1...4).textInputAutocapitalization(.sentences).focused($inputFocused); Button { inputFocused = false } label: { Image(systemName: "keyboard.chevron.compact.down").frame(width: 30, height: 42) }.accessibilityLabel("Dispensar teclado") }
                Button { Task { await send() } } label: { if sendingTask { ProgressView() } else { Image(systemName: "paperplane.fill") } }.frame(width: 34, height: 42).disabled(sendingTask || recording || store.remaining > 0 || (!recording && audioData == nil && videoData == nil && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData == nil))
            }.padding(.horizontal, 8).padding(.vertical, 8)
            if recording { Text(audioLocked ? "Áudio travado — toque em pré-visualizar e depois em enviar" : "Segure o microfone; arraste para cima para travar ou para a esquerda para cancelar").font(.caption2).foregroundStyle(.red).padding(.bottom, 5) }
            if store.remaining > 0 { Text("Você poderá enviar em \(store.remaining)s").font(.caption2).foregroundStyle(.secondary).padding(.bottom, 6) }
        }.background(AppTheme.pageBackground.ignoresSafeArea()).preferredColorScheme(.dark).interactiveDismissDisabled(true)
        .task { await store.syncAccountProfileIfNeeded(); await store.poll(); if store.username == nil { showProfile = true }; store.start() }.onDisappear { store.stop(); typingTask?.cancel(); if recording { recorder?.stop() }; previewPlayer?.stop() }
        .onChange(of: scenePhase) { phase in if phase == .active { store.start() } else { store.stop() } }.onChange(of: selectedPhoto) { item in Task { await loadPhoto(item) } }.onChange(of: selectedVideo) { item in Task { await loadVideo(item) } }
        .onChange(of: searchText) { value in searchTask?.cancel(); searchTask = Task { try? await Task.sleep(nanoseconds: 350_000_000); if !Task.isCancelled { await store.poll(search: value) } } }
        .onChange(of: draft) { value in if !value.isEmpty { typingTask?.cancel(); typingTask = Task { try? await Task.sleep(nanoseconds: 500_000_000); if !Task.isCancelled { await store.typingHeartbeat() } } } }
        .alert("Chat Global", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) { Button("OK", role: .cancel) { issue = nil } } message: { Text(issue ?? "") }
        .alert("Permissão do microfone", isPresented: $showMicPrompt) { Button("Agora não", role: .cancel) { }; Button("Permitir") { requestMicrophonePermission() } } message: { Text("O chat precisa acessar o microfone para gravar mensagens de áudio. O áudio só será enviado quando você confirmar o envio.") }
        .sheet(item: $messageDetails) { GlobalMessageDetailsView(message: $0) }
        .sheet(item: $privateConversation) { item in
            PrivateConversationView(conversation: item, onMessageSent: { updated in
                onPrivateConversationUpdate?(updated.id, updated.title, updated.username,
                    updated.displayName, updated.avatarUrl, updated.preview, updated.updatedAt)
            })
        }
        .sheet(isPresented: $showImageEditor) { if let imageData, let image = UIImage(data: imageData) { ChatImageEditorView(image: image) { editedData in self.imageData = editedData; showImageEditor = false } } }
        .sheet(isPresented: $showProfile) { NavigationStack { Form { Section("Seu apelido público") { TextField("Apelido", text: $profileDraft).textInputAutocapitalization(.never).autocorrectionDisabled() }; Text("Apelidos únicos, sem exibir chaves ou identificadores técnicos.").font(.caption).foregroundStyle(.secondary) }.navigationTitle("Perfil do chat").toolbar { ToolbarItem(placement: .confirmationAction) { Button(isSettingProfile ? "Salvando…" : "Salvar") { Task { isSettingProfile = true; let e = await store.setUsername(profileDraft); isSettingProfile = false; if let e { issue = e } else { showProfile = false } } }.disabled(isSettingProfile || profileDraft.isEmpty) } }.interactiveDismissDisabled(store.username == nil) }.presentationDetents([.medium]) }
    }
    private var globalHistorySearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
            TextField("Buscar no histórico…", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
            }
        }
        .padding(9)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
        .padding(.horizontal, 12)
    }

    @ViewBuilder private func messageMenu(_ m: GlobalChatMessage) -> some View {
        Button { reply = m } label: { Label("Responder", systemImage: "arrowshape.turn.up.left") }
        if !m.isMine && m.isRegistered { Button { Task { await startPrivateConversation(with: m) } } label: { Label("Enviar mensagem privada", systemImage: "message.fill") } }
        Button { messageDetails = m } label: { Label("Detalhes", systemImage: "info.circle") }
        Menu { ForEach(["👍", "❤️", "😂", "😮", "😢", "🔥"], id: \.self) { emoji in Button(emoji) { Task { await store.react(m, emoji: emoji) } } } } label: { Label("Reagir", systemImage: "face.smiling") }
        if m.isMine { Button { editTarget = m; editDraft = m.text ?? "" } label: { Label("Editar", systemImage: "pencil") }; Button(role: .destructive) { Task { await store.delete(m) } } label: { Label("Excluir", systemImage: "trash") } }
        else { Button { reportTarget = m; reportReason = "" } label: { Label("Denunciar", systemImage: "flag") } }
    }
    @State private var editTarget: GlobalChatMessage?; @State private var editDraft = ""; @State private var reportTarget: GlobalChatMessage?; @State private var reportReason = ""; @State private var messageDetails: GlobalChatMessage?
    @ViewBuilder private func messageAvatar(_ message: GlobalChatMessage) -> some View {
        if let raw = message.avatarUrl, let url = URL(string: raw) {
            AsyncImage(url: url, transaction: Transaction()) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else if message.isMine, let data = store.cachedAvatarData, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() }
                else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(4) }
            }
            .frame(width: 26, height: 26).clipShape(Circle())
        } else if message.isMine, let data = store.cachedAvatarData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: 26, height: 26).clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(4)
                .frame(width: 26, height: 26).foregroundStyle(AppTheme.gboxGreen)
        }
    }
    private func messageRow(_ m: GlobalChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) { messageAvatar(m); VStack(alignment: .leading, spacing: 1) { Text(m.displayName ?? "@\(m.username)").font(.caption.weight(.bold)).foregroundStyle(AppTheme.cyberBlue); if m.displayName != nil { Text("@\(m.username)").font(.caption2).foregroundStyle(.secondary) } }; if let tier = m.verifiedTier { VerificationBadge(tier: tier, compact: true) }; Spacer(); Text(localChatTimestamp(m.createdAt)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.4)); if m.editedAt != nil { Text("editada").font(.system(size: 9)).foregroundStyle(.secondary) }; if m.pinned { Image(systemName: "pin.fill").font(.caption2) } }
            if let replyText = m.replyText { Text("↳ @\(m.replyUsername ?? "usuário"): \(replyText)").font(.caption2).foregroundStyle(.white.opacity(0.58)).lineLimit(2) }
            if m.deletedAt != nil { Text("Mensagem excluída").italic().foregroundStyle(.secondary) } else if let text = m.text, !text.isEmpty { Text(text).font(.system(size: 14)).foregroundStyle(.white).textSelection(.enabled) }
            if let raw = m.imageUrl, let url = URL(string: raw) { GlobalChatRemoteImage(filename: url.lastPathComponent) }
            if let raw = m.videoUrl, let url = URL(string: raw) { GlobalChatRemoteVideo(filename: url.lastPathComponent) }
            if let raw = m.audioUrl { HStack { Button { Task { await playAudio(raw, id: m.id) } } label: { Label(playingID == m.id ? "Pausar áudio" : "Reproduzir áudio", systemImage: playingID == m.id ? "pause.fill" : "play.fill") }; Menu { ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in Button("\(rate, specifier: "%.2g")×") { playbackRate = rate; player?.rate = Float(rate) } } } label: { Text("\(playbackRate, specifier: "%.2g")×") } }.font(.caption) }
            HStack(spacing: 6) { ForEach(m.reactions) { r in Button { Task { await store.react(m, emoji: r.emoji) } } label: { Text("\(r.emoji) \(r.count)").font(.caption2).padding(.horizontal, 7).padding(.vertical, 4).background(r.reacted ? AppTheme.cyberBlue.opacity(0.5) : Color.white.opacity(0.08), in: Capsule()) } }; Menu { ForEach(["👍", "❤️", "😂", "😮", "😢", "🔥"], id: \.self) { emoji in Button(emoji) { Task { await store.react(m, emoji: emoji) } } } } label: { Label("Reagir", systemImage: "face.smiling").font(.caption2).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 8).padding(.vertical, 5).background(Color.white.opacity(0.07), in: Capsule()) }.menuStyle(.borderlessButton) }
            Button { reply = m } label: { Label("Responder", systemImage: "arrowshape.turn.up.left").font(.caption2).foregroundStyle(.white.opacity(0.55)) }.buttonStyle(.plain)
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading).background(m.isMine ? AppTheme.cyberBlue.opacity(0.34) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(m.isMine ? AppTheme.cyberBlue.opacity(0.72) : Color.white.opacity(0.08), lineWidth: 1)).confirmationDialog("Editar mensagem", isPresented: Binding(get: { editTarget?.id == m.id }, set: { if !$0 { editTarget = nil } }), titleVisibility: .visible) { TextField("Mensagem", text: $editDraft); Button("Salvar") { Task { await store.edit(m, text: editDraft); editTarget = nil } }; Button("Cancelar", role: .cancel) { editTarget = nil } }.confirmationDialog("Denunciar mensagem", isPresented: Binding(get: { reportTarget?.id == m.id }, set: { if !$0 { reportTarget = nil } }), titleVisibility: .visible) { TextField("Motivo", text: $reportReason); Button("Enviar denúncia", role: .destructive) { Task { await store.report(m, reason: reportReason.isEmpty ? "Conteúdo inadequado" : reportReason); reportTarget = nil } }; Button("Cancelar", role: .cancel) { reportTarget = nil } }
    }
    private func startPrivateConversation(with message: GlobalChatMessage) async {
        do {
            let username = message.username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !username.isEmpty else { throw ChatError.invalid }
            let body = try JSONSerialization.data(withJSONObject: ["username": username])
            guard let request = FilzaLicense.makeChatRequest(path: "/conversations", method: "POST", body: body) else { throw ChatError.missingKey }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw ChatError.invalid }
            guard (200..<300).contains(http.statusCode) else {
                let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let detail = (object?["detail"] as? String) ?? (object?["message"] as? String) ?? (object?["error"] as? String)
                throw ChatError.server(detail ?? "O servidor não permitiu criar esta conversa.", http.statusCode)
            }
            var id: String? = data.isEmpty ? nil : (try? JSONSerialization.jsonObject(with: data)).flatMap(chatResponseID)
            if id == nil { id = chatResponseIDFromLocation(http.value(forHTTPHeaderField: "Location")) }
            guard let confirmedID = id, !confirmedID.isEmpty else {
                throw ChatError.invalid
            }
            let item = ConversationSummary(id: confirmedID, title: message.displayName ?? "@\(username)", username: username, displayName: message.displayName, avatarUrl: message.avatarUrl, preview: nil, updatedAt: nil, unreadCount: 0, pinned: false, isGlobal: false)
            privateConversation = item
            onPrivateConversationUpdate?(item.id, item.title, item.username, item.displayName,
                item.avatarUrl, item.preview, item.updatedAt)
        } catch let caughtError {
            issue = caughtError.localizedDescription
        }
    }
    private var mentionQuery: String? { guard let range = draft.range(of: "@", options: .backwards) else { return nil }; let before = draft[..<range.lowerBound]; if let previous = before.last, !previous.isWhitespace && !previous.isPunctuation { return nil }; let q = String(draft[range.upperBound...]); guard q.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }; return q }
    private func selectMention(_ username: String) { guard let query = mentionQuery, let range = draft.range(of: "@\(query)", options: .backwards) else { return }; draft.replaceSubrange(range, with: "@\(username) ") }
    private func send() async { guard !sendingTask else { return }; if recording { finishRecording() }; guard audioData != nil || videoData != nil || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || imageData != nil else { return }; sendingTask = true; let failure = await store.send(text: draft, image: imageData, audio: audioData, video: videoData, reply: reply); if let failure { issue = failure } else { previewPlayer?.stop(); previewPlayer = nil; previewingRecording = false; draft = ""; imageData = nil; removeVideo(); audioData = nil; audioLocked = false; recordURL = nil; selectedPhoto = nil; reply = nil }; sendingTask = false }
    private func loadPhoto(_ item: PhotosPickerItem?) async { guard let item else { return }; do { guard let data = try await item.loadTransferable(type: Data.self), let original = UIImage(data: data) else { throw ChatError.invalid }; let scale = min(1, 1920 / max(original.size.width, original.size.height)); let size = CGSize(width: max(1, original.size.width * scale), height: max(1, original.size.height * scale)); let resized = UIGraphicsImageRenderer(size: size).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }; guard let jpeg = resized.jpegData(compressionQuality: 0.82), jpeg.count <= 9_500_000 else { throw ChatError.server("Imagem muito grande; escolha outra.", 0) }; imageData = jpeg } catch { issue = error.localizedDescription; selectedPhoto = nil } }
    private func loadVideo(_ item: PhotosPickerItem?) async { guard let item else { return }; do { guard let data = try await item.loadTransferable(type: Data.self) else { throw ChatError.invalid }; let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-video-\(UUID().uuidString).mp4"); try data.write(to: url, options: .atomic); let asset = AVURLAsset(url: url); let duration = try await asset.load(.duration).seconds; videoSourceURL = url; videoPreviewURL = url; videoDuration = duration; videoTrimStart = 0; videoTrimEnd = min(60, max(1, duration)); videoNeedsTrim = duration > 60; videoData = duration <= 60 ? data : nil; issue = nil } catch { removeVideo(); selectedVideo = nil; issue = error.localizedDescription } }
    private func trimVideo() async { guard let source = videoSourceURL else { return }; videoProcessing = true; defer { videoProcessing = false }; let output = FileManager.default.temporaryDirectory.appendingPathComponent("chat-video-trimmed-\(UUID().uuidString).mp4"); let asset = AVURLAsset(url: source); guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else { issue = "Não foi possível preparar o corte do vídeo."; return }; exporter.outputURL = output; exporter.outputFileType = .mp4; exporter.timeRange = CMTimeRange(start: CMTime(seconds: videoTrimStart, preferredTimescale: 600), duration: CMTime(seconds: min(60, videoTrimEnd - videoTrimStart), preferredTimescale: 600)); await withCheckedContinuation { continuation in exporter.exportAsynchronously { continuation.resume() } }; guard exporter.status == .completed, let data = try? Data(contentsOf: output) else { issue = "Não foi possível cortar o vídeo selecionado."; return }; videoData = data; videoPreviewURL = output; videoDuration = min(60, videoTrimEnd - videoTrimStart); videoNeedsTrim = false; videoSourceURL = output; issue = nil }
    private func removeVideo() { if let url = videoSourceURL { try? FileManager.default.removeItem(at: url) }; if let url = videoPreviewURL, url != videoSourceURL { try? FileManager.default.removeItem(at: url) }; videoData = nil; videoPreviewURL = nil; videoSourceURL = nil; videoDuration = nil; videoNeedsTrim = false; selectedVideo = nil }
    private func requestAndRecord() {
        if !recordingAllowed { showMicPrompt = true; return }
        beginRecording()
    }
    private func requestMicrophonePermission() {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in DispatchQueue.main.async { recordingAllowed = granted; guard granted else { issue = "A permissão do microfone foi negada. Ative-a nos Ajustes do iOS."; return }; beginRecording() } }
    }
    private func beginRecording() {
        guard !recording, audioData == nil else { return }; audioLocked = false; audioCancelArmed = false
        do { let session = AVAudioSession.sharedInstance(); try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker]); try session.setActive(true); let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString).m4a"); let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]; let r = try AVAudioRecorder(url: url, settings: settings); r.record(); recorder = r; recordURL = url; recording = true } catch { issue = "Não foi possível iniciar a gravação: \(error.localizedDescription)" }
    }
    private func finishRecording() { recorder?.stop(); recording = false; audioLocked = false; audioCancelArmed = false; guard let url = recordURL else { return }; do { audioData = try Data(contentsOf: url) } catch { issue = "Não foi possível ler o áudio gravado." } }
    private func cancelRecording() { recorder?.stop(); previewPlayer?.stop(); previewPlayer = nil; previewingRecording = false; if let url = recordURL { try? FileManager.default.removeItem(at: url) }; recorder = nil; recordURL = nil; audioData = nil; recording = false; audioLocked = false; audioCancelArmed = false }
    private func previewRecording() { guard let url = recordURL else { return }; do { if let previewPlayer { if previewPlayer.isPlaying { previewPlayer.pause(); previewingRecording = false } else { if previewPlayer.currentTime >= previewPlayer.duration { previewPlayer.currentTime = 0 }; previewPlayer.play(); previewingRecording = true }; return }; let preview = try AVAudioPlayer(contentsOf: url); preview.prepareToPlay(); previewPlayer = preview; previewingRecording = preview.play() } catch { issue = error.localizedDescription } }
    private func playAudio(_ raw: String, id: String) async {
        if playingID == id { player?.pause(); playingID = nil; return }
        guard let url = URL(string: raw), let request = FilzaLicense.makeChatRequest(path: "/global-chat/audio/\(url.lastPathComponent)") else { issue = "URL de áudio inválida."; return }
        do { let (data, response) = try await URLSession.shared.data(for: request); guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ChatError.invalid }; let p = try AVAudioPlayer(data: data); p.enableRate = true; p.rate = Float(playbackRate); p.prepareToPlay(); p.play(); player = p; playingID = id } catch { issue = "Não foi possível reproduzir o áudio: \(error.localizedDescription)" }
    }
}

private struct ChatImageEditorView: View {
    let image: UIImage
    let onSave: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var strokes = [[CGPoint]]()
    @State private var currentStroke = [CGPoint]()
    @State private var cropSquare = false
    @State private var canvasSize = CGSize.zero

    var body: some View { NavigationStack { VStack(spacing: 12) { GeometryReader { proxy in ZStack { Color.black; Image(uiImage: image).resizable().scaledToFit(); Canvas { context, size in for stroke in strokes + [currentStroke] where stroke.count > 1 { var path = Path(); path.move(to: stroke[0]); for point in stroke.dropFirst() { path.addLine(to: point) }; context.stroke(path, with: .color(.red), lineWidth: 5) } }.gesture(DragGesture(minimumDistance: 0).onChanged { value in currentStroke.append(value.location) }.onEnded { _ in if currentStroke.count > 1 { strokes.append(currentStroke) }; currentStroke = [] }) }.onAppear { canvasSize = proxy.size }.onChange(of: proxy.size) { value in canvasSize = value } }.frame(height: 360); HStack { Button(cropSquare ? "Corte quadrado ativo" : "Cortar quadrado") { cropSquare.toggle() }.buttonStyle(.bordered); Button("Limpar desenho") { strokes = [] }.buttonStyle(.bordered) }; Text("Arraste sobre a imagem para desenhar.").font(.caption).foregroundStyle(.secondary); Spacer() }.padding().navigationTitle("Editar imagem").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Usar imagem") { save() } } } } }
    private func save() { let source = cropSquare ? croppedImage() : image; let rendered = UIGraphicsImageRenderer(size: source.size).image { _ in source.draw(in: CGRect(origin: .zero, size: source.size)); let scaleX = source.size.width / max(canvasSize.width, 1); let scaleY = source.size.height / max(canvasSize.height, 1); UIColor.red.setStroke(); for stroke in strokes where stroke.count > 1 { let path = UIBezierPath(); path.move(to: CGPoint(x: stroke[0].x * scaleX, y: stroke[0].y * scaleY)); for point in stroke.dropFirst() { path.addLine(to: CGPoint(x: point.x * scaleX, y: point.y * scaleY)) }; path.lineWidth = max(3, 5 * scaleX); path.lineCapStyle = .round; path.stroke() } }; guard let data = rendered.jpegData(compressionQuality: 0.82) else { return }; onSave(data) }
    private func croppedImage() -> UIImage { let side = min(image.size.width, image.size.height); let rect = CGRect(x: (image.size.width - side) / 2, y: (image.size.height - side) / 2, width: side, height: side); guard let cg = image.cgImage?.cropping(to: rect) else { return image }; return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation) }
}

private struct GlobalMessageDetailsView: View {
    let message: GlobalChatMessage
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 14) { Text("@\(message.username)").font(.headline); if let text = message.text, !text.isEmpty { Text(text).textSelection(.enabled) }; if let raw = message.imageUrl, let url = URL(string: raw) { GlobalChatRemoteImage(filename: url.lastPathComponent) }; if let raw = message.videoUrl, let url = URL(string: raw) { GlobalChatRemoteVideo(filename: url.lastPathComponent) }; if message.audioUrl != nil { Label("Esta mensagem contém áudio.", systemImage: "waveform") }; Text(localChatTimestamp(message.createdAt)).font(.caption).foregroundStyle(.secondary) }.padding(18) }.navigationTitle("Detalhes da mensagem").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } } } }
}

// MARK: - Conversations center

private struct ConversationSummary: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let username: String?
    let displayName: String?
    let avatarUrl: String?
    let verifiedTier: String?
    let preview: String?
    let updatedAt: String?
    let unreadCount: Int
    let pinned: Bool
    let isGlobal: Bool

    enum CodingKeys: String, CodingKey { case id, conversationId, conversation_id, title, username, displayName, display_name, avatarUrl, avatar_url, verifiedTier, verified_tier, preview, updatedAt, updated_at, unreadCount, unread_count, unread, pinned, isGlobal, is_global, global }
    init(id: String, title: String, username: String?, displayName: String? = nil, avatarUrl: String? = nil, verifiedTier: String? = nil, preview: String?, updatedAt: String?, unreadCount: Int, pinned: Bool, isGlobal: Bool) {
        self.id = id; self.title = title; self.username = username; self.displayName = displayName; self.avatarUrl = avatarUrl; self.verifiedTier = verifiedTier; self.preview = preview; self.updatedAt = updatedAt; self.unreadCount = unreadCount; self.pinned = pinned; self.isGlobal = isGlobal
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(String.self, forKey: .id) { id = value }
        else if let value = try? c.decode(Int.self, forKey: .id) { id = String(value) }
        else if let value = try? c.decode(String.self, forKey: .conversationId) { id = value }
        else if let value = try? c.decode(String.self, forKey: .conversation_id) { id = value }
        else if let value = try? c.decode(Int.self, forKey: .conversationId) { id = String(value) }
        else { id = String(try c.decode(Int.self, forKey: .conversation_id)) }
        username = try? c.decode(String.self, forKey: .username)
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name))
        let rawTitle = (try? c.decode(String.self, forKey: .title))?.trimmingCharacters(in: .whitespacesAndNewlines)
        title = [rawTitle, displayName, username].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? "Conversa"
        avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url))
        verifiedTier = (try? c.decode(String.self, forKey: .verifiedTier)) ?? (try? c.decode(String.self, forKey: .verified_tier))
        preview = try? c.decode(String.self, forKey: .preview)
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? (try? c.decode(String.self, forKey: .updated_at))
        unreadCount = (try? c.decode(Int.self, forKey: .unreadCount))
            ?? (try? c.decode(Int.self, forKey: .unread_count))
            ?? (try? c.decode(Int.self, forKey: .unread))
            ?? ((try? c.decode(String.self, forKey: .unreadCount)).flatMap { Int($0) })
            ?? ((try? c.decode(String.self, forKey: .unread_count)).flatMap { Int($0) })
            ?? ((try? c.decode(String.self, forKey: .unread)).flatMap { Int($0) })
            ?? 0
        pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
        isGlobal = (try? c.decode(Bool.self, forKey: .isGlobal)) ?? (try? c.decode(Bool.self, forKey: .is_global)) ?? ((try? c.decode(Bool.self, forKey: .global)) ?? false)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(username, forKey: .username)
        try c.encodeIfPresent(displayName, forKey: .displayName)
        try c.encodeIfPresent(avatarUrl, forKey: .avatarUrl)
        try c.encodeIfPresent(verifiedTier, forKey: .verifiedTier)
        try c.encodeIfPresent(preview, forKey: .preview)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encode(unreadCount, forKey: .unreadCount)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(isGlobal, forKey: .isGlobal)
    }
}

private struct ConversationListEnvelope: Decodable {
    let conversations: [ConversationSummary]
    let profile: ChatProfile?
    let users: [ChatPerson]?
    private enum CodingKeys: String, CodingKey { case conversations, profile, users, items, results, data }
    init(from decoder: Decoder) throws {
        if let values = try? decoder.singleValueContainer().decode([ConversationSummary].self) {
            conversations = values
            profile = nil
            users = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let nested = try? c.decode(ConversationListEnvelope.self, forKey: .data)
        let dataArray = try? c.decode([ConversationSummary].self, forKey: .data)
        conversations = (try? c.decode([ConversationSummary].self, forKey: .conversations))
            ?? (try? c.decode([ConversationSummary].self, forKey: .items))
            ?? (try? c.decode([ConversationSummary].self, forKey: .results))
            ?? dataArray
            ?? nested?.conversations
            ?? []
        profile = (try? c.decode(ChatProfile.self, forKey: .profile)) ?? nested?.profile
        users = (try? c.decode([ChatPerson].self, forKey: .users)) ?? nested?.users
    }
}
private struct ProfileResponseEnvelope: Decodable {
    let profile: ChatProfile?
    let data: ChatProfile?
}
private struct UserSearchEnvelope: Decodable { let users: [ChatPerson]?; let results: [ChatPerson]? }

private struct ChatProfile: Decodable {
    let username: String?
    let displayName: String?
    let avatarUrl: String?
    init(username: String?, displayName: String?, avatarUrl: String? = nil) { self.username = username; self.displayName = displayName; self.avatarUrl = avatarUrl }
    enum CodingKeys: String, CodingKey { case username, displayName, display_name, avatarUrl, avatar_url }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try? c.decode(String.self, forKey: .username)
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name))
        avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url))
    }
}

private struct ChatPerson: Identifiable, Decodable, Equatable {
    let username: String
    let displayName: String?
    let avatarUrl: String?
    var id: String { username }
    enum CodingKeys: String, CodingKey { case username, displayName, display_name, avatarUrl, avatar_url }
    init(from decoder: Decoder) throws { let c = try decoder.container(keyedBy: CodingKeys.self); username = try c.decode(String.self, forKey: .username); displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name)); avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url)) }
}

private struct PrivateMessage: Identifiable, Codable, Equatable {
    let id: String
    let senderUsername: String
    let text: String?
    let audioUrl: String?
    let imageUrl: String?
    let videoUrl: String?
    let createdAt: String?
    let deliveredAt: String?
    let readAt: String?
    let replyToId: String?
    let replyText: String?
    let reactions: [GlobalChatReaction]
    let isMine: Bool
    let deletedAt: String?

    enum CodingKeys: String, CodingKey { case id, senderUsername, sender_username, sender, username, text, audioUrl, audio_url, imageUrl, image_url, videoUrl, video_url, createdAt, created_at, deliveredAt, delivered_at, readAt, read_at, replyToId, reply_to_id, replyText, reply_text, reactions, isMine, is_mine, deletedAt, deleted_at }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(String.self, forKey: .id) { id = value } else { id = String(try c.decode(Int.self, forKey: .id)) }
        senderUsername = (try? c.decode(String.self, forKey: .senderUsername)) ?? (try? c.decode(String.self, forKey: .sender_username)) ?? (try? c.decode(String.self, forKey: .sender)) ?? (try? c.decode(String.self, forKey: .username)) ?? "Usuário"
        text = try? c.decode(String.self, forKey: .text)
        audioUrl = (try? c.decode(String.self, forKey: .audioUrl)) ?? (try? c.decode(String.self, forKey: .audio_url))
        imageUrl = (try? c.decode(String.self, forKey: .imageUrl)) ?? (try? c.decode(String.self, forKey: .image_url))
        videoUrl = (try? c.decode(String.self, forKey: .videoUrl)) ?? (try? c.decode(String.self, forKey: .video_url))
        createdAt = (try? c.decode(String.self, forKey: .createdAt)) ?? (try? c.decode(String.self, forKey: .created_at))
        deliveredAt = (try? c.decode(String.self, forKey: .deliveredAt)) ?? (try? c.decode(String.self, forKey: .delivered_at))
        readAt = (try? c.decode(String.self, forKey: .readAt)) ?? (try? c.decode(String.self, forKey: .read_at))
        if let value = try? c.decode(String.self, forKey: .replyToId) { replyToId = value } else if let value = try? c.decode(String.self, forKey: .reply_to_id) { replyToId = value } else if let value = try? c.decode(Int.self, forKey: .replyToId) { replyToId = String(value) } else if let value = try? c.decode(Int.self, forKey: .reply_to_id) { replyToId = String(value) } else { replyToId = nil }
        replyText = (try? c.decode(String.self, forKey: .replyText)) ?? (try? c.decode(String.self, forKey: .reply_text))
        reactions = (try? c.decode([GlobalChatReaction].self, forKey: .reactions)) ?? []
        isMine = (try? c.decode(Bool.self, forKey: .isMine)) ?? (try? c.decode(Bool.self, forKey: .is_mine)) ?? false
        deletedAt = (try? c.decode(String.self, forKey: .deletedAt)) ?? (try? c.decode(String.self, forKey: .deleted_at))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(senderUsername, forKey: .senderUsername)
        try c.encodeIfPresent(text, forKey: .text)
        try c.encodeIfPresent(audioUrl, forKey: .audioUrl)
        try c.encodeIfPresent(imageUrl, forKey: .imageUrl)
        try c.encodeIfPresent(videoUrl, forKey: .videoUrl)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(deliveredAt, forKey: .deliveredAt)
        try c.encodeIfPresent(readAt, forKey: .readAt)
        try c.encodeIfPresent(replyToId, forKey: .replyToId)
        try c.encodeIfPresent(replyText, forKey: .replyText)
        try c.encode(reactions, forKey: .reactions)
        try c.encode(isMine, forKey: .isMine)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
    }
}

private struct PrivateConversationEnvelope: Decodable {
    let conversation: ConversationSummary?
    let messages: [PrivateMessage]
    init(conversation: ConversationSummary? = nil, messages: [PrivateMessage] = []) { self.conversation = conversation; self.messages = messages }
    init(from decoder: Decoder) throws {
        if let values = try? decoder.singleValueContainer().decode([PrivateMessage].self) { self.init(messages: values); return }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let nested = try? c.decode(PrivateConversationEnvelope.self, forKey: .data)
        let decodedConversation = (try? c.decode(ConversationSummary.self, forKey: .conversation)) ?? nested?.conversation
        var conversationMessages: [PrivateMessage]?
        if let nestedConversation = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .conversation) { conversationMessages = try? nestedConversation.decode([PrivateMessage].self, forKey: .messages) }
        let decodedMessages = (try? c.decode([PrivateMessage].self, forKey: .messages)) ?? nested?.messages ?? (try? c.decode([PrivateMessage].self, forKey: .items)) ?? conversationMessages ?? []
        self.init(conversation: decodedConversation, messages: decodedMessages)
    }
    private enum CodingKeys: String, CodingKey { case conversation, messages, items, data }
}

@MainActor private final class ConversationsStore: ObservableObject {
    @Published var conversations: [ConversationSummary] = []
    @Published var people: [ChatPerson] = []
    @Published var profile: ChatProfile?
    @Published var cachedAvatarData: Data?
    @Published var error: String?
    @Published var searchError: String?
    private var timer: Task<Void, Never>?
    private static let conversationsCacheKey = "privateChat.conversations.v1"
    private static let hiddenConversationIDsKey = "privateChat.hiddenConversationIDs.v1"
    private static let hiddenConversationUsernamesKey = "privateChat.hiddenConversationUsernames.v1"
    private static let unreadBaselinesKey = "privateChat.unreadBaselines.v1"
    private static let unreadBaselineInitializedKey = "privateChat.unreadBaselineInitialized.v1"
    @Published private(set) var unreadRevision = 0
    private var unreadBaselines = UserDefaults.standard.dictionary(forKey: "privateChat.unreadBaselines.v1") as? [String: Int] ?? [:]
    private var didInitializeUnreadBaseline = UserDefaults.standard.bool(forKey: "privateChat.unreadBaselineInitialized.v1")
    init() {
        cachedAvatarData = UserDefaults.standard.data(forKey: "sharedProfile.avatarData")
        let username = UserDefaults.standard.string(forKey: "sharedProfile.username")
        let name = UserDefaults.standard.string(forKey: "sharedProfile.displayName")
        profile = username == nil && name == nil ? nil : ChatProfile(username: username, displayName: name)
        if let data = UserDefaults.standard.data(forKey: Self.conversationsCacheKey),
           let cached = decodeCachedConversations(data) {
            conversations = cached.compactMap(Self.asPrivateConversation).filter { !isLocallyHidden($0) }
            if !didInitializeUnreadBaseline {
                for item in conversations where !item.isGlobal && unreadBaselines[item.id] == nil {
                    unreadBaselines[item.id] = item.unreadCount
                }
                persistUnreadBaselines()
            }
        }
    }

    var hasAccountSession: Bool {
        guard let token = LicenseCredentialStore.string(for: "gbox-account-token") else { return false }
        return !token.isEmpty
    }

    func start() {
        timer?.cancel()
        timer = Task { while !Task.isCancelled { await refresh(); try? await Task.sleep(nanoseconds: 5_000_000_000) } }
    }
    func stop() { timer?.cancel(); timer = nil }
    func refresh() async {
        do {
            let data = try await request(path: "/conversations")
            let result = try JSONDecoder().decode(ConversationListEnvelope.self, from: data)
            var remoteConversations = result.conversations.compactMap { item -> ConversationSummary? in
                guard !item.isGlobal else { return nil }
                guard let privateItem = Self.asPrivateConversation(item) else { return nil }
                let isAlreadyLocal = conversations.contains(where: { sameConversation($0, privateItem) })
                let hasNewMessageSinceInstall = privateItem.unreadCount > 0
                    && (privateItem.updatedAt.map { ChatLocalHistoryPolicy.isAfterInstallation($0) } ?? false)
                guard isAlreadyLocal || hasNewMessageSinceInstall else { return nil }
                if privateItem.unreadCount > 0 {
                    clearLocalDeletion(for: privateItem)
                    return privateItem
                }
                guard !isLocallyHidden(privateItem) else { return nil }
                return privateItem
            }
            for index in remoteConversations.indices where remoteConversations[index].unreadCount > 0 {
                let item = remoteConversations[index]
                let messageCacheKey = "privateChat.messages.\(item.id)"
                var localMessages = UserDefaults.standard.data(forKey: messageCacheKey)
                    .flatMap { try? JSONDecoder().decode([PrivateMessage].self, from: $0) }
                if localMessages == nil {
                    var safeIDCharacters = CharacterSet.alphanumerics
                    safeIDCharacters.insert(charactersIn: "-._~")
                    let pathID = item.id.addingPercentEncoding(withAllowedCharacters: safeIDCharacters) ?? item.id
                    if let detailData = try? await request(path: "/conversations/\(pathID)"),
                       let detail = try? JSONDecoder().decode(PrivateConversationEnvelope.self, from: detailData) {
                        let newMessages = detail.messages.filter { ChatLocalHistoryPolicy.isAfterInstallation($0.createdAt) }
                        if !newMessages.isEmpty {
                            localMessages = newMessages
                            if let cachedMessages = try? JSONEncoder().encode(newMessages) {
                                UserDefaults.standard.set(cachedMessages, forKey: messageCacheKey)
                            }
                        }
                    }
                }
                guard let latestInbound = localMessages?.last(where: { !$0.isMine && !$0.senderUsername.isEmpty && $0.senderUsername != "Usuário" }) else { continue }
                let sender = latestInbound.senderUsername
                let title = item.title == "Conversa" || item.title.isEmpty ? "@\(sender)" : item.title
                remoteConversations[index] = ConversationSummary(
                    id: item.id, title: title, username: item.username ?? sender,
                    displayName: item.displayName, avatarUrl: item.avatarUrl, verifiedTier: item.verifiedTier,
                    preview: item.preview ?? latestInbound.text, updatedAt: item.updatedAt,
                    unreadCount: item.unreadCount, pinned: item.pinned, isGlobal: false
                )
            }
            for item in remoteConversations where !item.isGlobal {
                if let baseline = unreadBaselines[item.id] {
                    if item.unreadCount < baseline { unreadBaselines[item.id] = item.unreadCount }
                } else {
                    unreadBaselines[item.id] = 0
                }
            }
            didInitializeUnreadBaseline = true
            persistUnreadBaselines()
            var merged = remoteConversations
            for cached in conversations where !isLocallyHidden(cached) {
                if let index = merged.firstIndex(where: { sameConversation($0, cached) }) {
                    let remote = merged[index]
                    let cachedIsNewer: Bool
                    if let cachedDate = cached.updatedAt, let remoteDate = remote.updatedAt {
                        cachedIsNewer = cachedDate >= remoteDate
                    } else {
                        cachedIsNewer = cached.updatedAt != nil && remote.updatedAt == nil
                    }
                    merged[index] = ConversationSummary(
                        id: remote.id,
                        title: remote.title.isEmpty || remote.title == "Conversa" ? cached.title : remote.title,
                        username: remote.username ?? cached.username,
                        displayName: remote.displayName ?? cached.displayName,
                        avatarUrl: remote.avatarUrl ?? cached.avatarUrl,
                        verifiedTier: remote.verifiedTier ?? cached.verifiedTier,
                        preview: (cachedIsNewer ? cached.preview : remote.preview) ?? cached.preview ?? remote.preview,
                        updatedAt: cachedIsNewer ? (cached.updatedAt ?? remote.updatedAt) : (remote.updatedAt ?? cached.updatedAt),
                        unreadCount: remote.unreadCount,
                        pinned: remote.pinned || cached.pinned,
                        isGlobal: remote.isGlobal
                    )
                } else {
                    merged.append(cached)
                }
            }
            conversations = sorted(merged)
            persistConversations()
            profile = result.profile ?? profile
            if profile == nil, let remoteProfile = try? await loadRemoteProfile() { profile = remoteProfile }
            if let profile { cache(profile) }
            error = nil
        } catch let caughtError {
            if let remoteProfile = try? await loadRemoteProfile() { profile = remoteProfile; cache(remoteProfile) }
            restoreCachedConversationsFromDefaults()
            self.error = caughtError.localizedDescription
        }
    }
    func search(_ query: String) async {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { people = []; searchError = nil; return }
        searchError = nil
        do {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
            let encoded = clean.addingPercentEncoding(withAllowedCharacters: allowed) ?? clean
            let data = try await request(path: "/users/search?q=\(encoded)")
            if let result = try? JSONDecoder().decode([ChatPerson].self, from: data) { people = result }
            else if let result = try? JSONDecoder().decode(UserSearchEnvelope.self, from: data) { people = result.users ?? result.results ?? [] }
            else { people = (try JSONDecoder().decode(ConversationListEnvelope.self, from: data).users) ?? [] }
        } catch { people = []; searchError = error.localizedDescription }
    }
    func clearSearch() { people = []; searchError = nil }
    func newUnreadCount(for item: ConversationSummary) -> Int {
        guard !item.isGlobal, let baseline = unreadBaselines[item.id] else { return 0 }
        return max(0, item.unreadCount - baseline)
    }
    func markConversationSeen(_ item: ConversationSummary) {
        guard !item.isGlobal else { return }
        unreadBaselines[item.id] = item.unreadCount
        persistUnreadBaselines()
        unreadRevision += 1
    }
    func upsertConversation(_ item: ConversationSummary) {
        guard !item.isGlobal else { return }
        clearLocalDeletion(for: item)
        if unreadBaselines[item.id] == nil, didInitializeUnreadBaseline {
            unreadBaselines[item.id] = 0
            persistUnreadBaselines()
        }
        if let index = conversations.firstIndex(where: { sameConversation($0, item) }) {
            let old = conversations[index]
            conversations[index] = ConversationSummary(
                id: item.id,
                title: item.title,
                username: item.username ?? old.username,
                displayName: item.displayName ?? old.displayName,
                avatarUrl: item.avatarUrl ?? old.avatarUrl,
                verifiedTier: item.verifiedTier ?? old.verifiedTier,
                preview: item.preview ?? old.preview,
                updatedAt: item.updatedAt ?? old.updatedAt,
                unreadCount: max(item.unreadCount, old.unreadCount),
                pinned: item.pinned || old.pinned,
                isGlobal: false
            )
        } else {
            conversations.append(item)
        }
        conversations = sorted(conversations)
        persistConversations()
    }
    func deleteConversation(_ item: ConversationSummary) async -> Bool {
        guard !item.isGlobal else { return false }
        var hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenConversationIDsKey) ?? [])
        hiddenIDs.insert(item.id)
        UserDefaults.standard.set(Array(hiddenIDs), forKey: Self.hiddenConversationIDsKey)
        if let username = item.username?.lowercased(), !username.isEmpty {
            var hiddenUsernames = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenConversationUsernamesKey) ?? [])
            hiddenUsernames.insert(username)
            UserDefaults.standard.set(Array(hiddenUsernames), forKey: Self.hiddenConversationUsernamesKey)
        }
        conversations.removeAll { sameConversation($0, item) }
        persistConversations()
        UserDefaults.standard.removeObject(forKey: "privateChat.messages.\(item.id)")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["private-chat-\(item.id)"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["private-chat-\(item.id)"])
        var safeIDCharacters = CharacterSet.alphanumerics
        safeIDCharacters.insert(charactersIn: "-._~")
        let pathID = item.id.addingPercentEncoding(withAllowedCharacters: safeIDCharacters) ?? item.id
        do {
            _ = try await request(path: "/conversations/\(pathID)", method: "DELETE")
            return true
        } catch {
            return false
        }
    }
    func createConversation(username: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["username": username])
        guard let createRequest = FilzaLicense.makeChatRequest(path: "/conversations", method: "POST", body: body) else { throw ChatError.missingKey }
        let (data, response) = try await URLSession.shared.data(for: createRequest)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ChatError.server("Não foi possível criar a conversa.", (response as? HTTPURLResponse)?.statusCode ?? 0) }
        if !data.isEmpty, let object = try? JSONSerialization.jsonObject(with: data), let id = chatResponseID(object), !id.isEmpty { return id }
        if let id = chatResponseIDFromLocation(http.value(forHTTPHeaderField: "Location")), !id.isEmpty { return id }
        let listData = try await self.request(path: "/conversations")
        let list = try JSONDecoder().decode(ConversationListEnvelope.self, from: listData)
        if let item = list.conversations.first(where: { ($0.username ?? "").caseInsensitiveCompare(username) == .orderedSame }) { return item.id }
        throw ChatError.invalid
    }
    func saveProfile(displayName: String, username: String, avatar: Data?, removeAvatar: Bool = false) async throws {
        let previousUsername = profile?.username?.lowercased()
        let body = try JSONSerialization.data(withJSONObject: ["display_name": displayName, "username": username])
        _ = try await request(path: "/profile", method: "PUT", body: body)
        // Mantém o mesmo perfil visível no Chat Global e na Central. Backends antigos
        // podem não ter esta rota, por isso a sincronização complementar não bloqueia
        // o salvamento principal quando a rota ainda não existe.
        _ = try? await request(path: "/global-chat/profile", method: "POST", body: body)
        if let avatar {
            do { try await uploadAvatar(avatar, path: "/profile/avatar") }
            catch { try await uploadAvatar(avatar, path: "/profile") }
            UserDefaults.standard.set(avatar, forKey: "sharedProfile.avatarData")
        } else if removeAvatar {
            _ = try await request(path: "/profile/avatar", method: "DELETE")
            UserDefaults.standard.removeObject(forKey: "sharedProfile.avatarData")
            cachedAvatarData = nil
        }
        profile = ChatProfile(username: username, displayName: displayName, avatarUrl: profile?.avatarUrl)
        if previousUsername != username.lowercased() { registerUsernameChange() }
        if let avatar { cachedAvatarData = avatar }
        cache(profile!)
        await refresh()
    }
    func usernameChangesRemaining() -> Int { max(0, 2 - recentUsernameChangeDates().count) }
    private func registerUsernameChange() {
        let dates = recentUsernameChangeDates() + [Date().timeIntervalSince1970]
        UserDefaults.standard.set(dates, forKey: "sharedProfile.usernameChangeDates")
    }
    private func recentUsernameChangeDates() -> [Double] {
        let now = Date().timeIntervalSince1970
        let dates = (UserDefaults.standard.array(forKey: "sharedProfile.usernameChangeDates") as? [Double] ?? []).filter { now - $0 < 7 * 24 * 60 * 60 }
        UserDefaults.standard.set(dates, forKey: "sharedProfile.usernameChangeDates")
        return dates
    }
    private func cache(_ value: ChatProfile) { UserDefaults.standard.set(value.username, forKey: "sharedProfile.username"); UserDefaults.standard.set(value.displayName, forKey: "sharedProfile.displayName") }
    private static func asPrivateConversation(_ item: ConversationSummary) -> ConversationSummary? {
        guard item.id.lowercased() != "global" else { return nil }
        guard item.isGlobal else { return item }
        return ConversationSummary(id: item.id, title: item.title, username: item.username,
            displayName: item.displayName, avatarUrl: item.avatarUrl, verifiedTier: item.verifiedTier,
            preview: item.preview, updatedAt: item.updatedAt, unreadCount: item.unreadCount,
            pinned: item.pinned, isGlobal: false)
    }
    private func isLocallyHidden(_ item: ConversationSummary) -> Bool {
        if UserDefaults.standard.stringArray(forKey: Self.hiddenConversationIDsKey)?.contains(item.id) == true { return true }
        guard let username = item.username?.lowercased(), !username.isEmpty else { return false }
        return UserDefaults.standard.stringArray(forKey: Self.hiddenConversationUsernamesKey)?.contains(username) == true
    }
    private func clearLocalDeletion(for item: ConversationSummary) {
        var hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenConversationIDsKey) ?? [])
        hiddenIDs.remove(item.id)
        UserDefaults.standard.set(Array(hiddenIDs), forKey: Self.hiddenConversationIDsKey)
        if let username = item.username?.lowercased(), !username.isEmpty {
            var hiddenUsernames = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenConversationUsernamesKey) ?? [])
            hiddenUsernames.remove(username)
            UserDefaults.standard.set(Array(hiddenUsernames), forKey: Self.hiddenConversationUsernamesKey)
        }
    }
    private func sameConversation(_ lhs: ConversationSummary, _ rhs: ConversationSummary) -> Bool {
        if lhs.id == rhs.id { return true }
        guard let left = lhs.username, let right = rhs.username else { return false }
        return left.caseInsensitiveCompare(right) == .orderedSame
    }
    private func sorted(_ items: [ConversationSummary]) -> [ConversationSummary] {
        items.sorted {
            if $0.isGlobal != $1.isGlobal { return $0.isGlobal }
            if $0.pinned != $1.pinned { return $0.pinned }
            return ($0.updatedAt ?? "") > ($1.updatedAt ?? "")
        }
    }
    private func persistConversations() {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        UserDefaults.standard.set(data, forKey: Self.conversationsCacheKey)
    }
    private func restoreCachedConversationsFromDefaults() {
        guard let data = UserDefaults.standard.data(forKey: Self.conversationsCacheKey),
              let cached = decodeCachedConversations(data) else { return }
        for item in cached.compactMap(Self.asPrivateConversation) where !isLocallyHidden(item) {
            if !conversations.contains(where: { sameConversation($0, item) }) {
                conversations.append(item)
                if unreadBaselines[item.id] == nil { unreadBaselines[item.id] = 0 }
            }
        }
        conversations = sorted(conversations)
        persistUnreadBaselines()
    }
    private func decodeCachedConversations(_ data: Data) -> [ConversationSummary]? {
        if let cached = try? JSONDecoder().decode([ConversationSummary].self, from: data) { return cached }
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return (try? JSONDecoder().decode(ConversationListEnvelope.self, from: data))?.conversations
        }
        return rows.compactMap { row in
            guard JSONSerialization.isValidJSONObject(row), let rowData = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? JSONDecoder().decode(ConversationSummary.self, from: rowData)
        }
    }
    private func persistUnreadBaselines() {
        UserDefaults.standard.set(unreadBaselines, forKey: Self.unreadBaselinesKey)
        UserDefaults.standard.set(didInitializeUnreadBaseline, forKey: Self.unreadBaselineInitializedKey)
    }
    private func loadRemoteProfile() async throws -> ChatProfile {
        let data = try await request(path: "/profile")
        if let profile = try? JSONDecoder().decode(ChatProfile.self, from: data) { return profile }
        let envelope = try JSONDecoder().decode(ProfileResponseEnvelope.self, from: data)
        if let profile = envelope.profile ?? envelope.data { return profile }
        throw ChatError.invalid
    }
    private func uploadAvatar(_ avatar: Data, path: String) async throws { let boundary = "Profile-\(UUID().uuidString)"; var body = Data(); body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"profile.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"); body.append(avatar); body.appendUTF8("\r\n--\(boundary)--\r\n"); guard var request = FilzaLicense.makeChatRequest(path: path, method: "POST", body: body) else { throw ChatError.missingKey }; request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type"); let (_, response) = try await URLSession.shared.data(for: request); guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ChatError.invalid } }
    private func request(path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let request = FilzaLicense.makeChatRequest(path: path, method: method, body: body) else { throw ChatError.missingKey }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ChatError.invalid }
        guard (200..<300).contains(http.statusCode) else { throw ChatError.server("HTTP \(http.statusCode)", http.statusCode) }
        return data
    }
}

struct ConversationCenterView: View {
    @StateObject private var store = ConversationsStore()
    @StateObject private var globalBadge = GlobalChatBadgeStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: ConversationSummary?
    @State private var viewedPerson: ChatPerson?
    @State private var showGlobal = false
    @State private var showProfile = false
    @State private var showNewConversation = false
    @State private var search = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var profileName = ""
    @State private var profileUsername = ""
    @State private var alertMessage: String?
    @State private var pendingDeletion: ConversationSummary?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                accountHeader
                conversationSearchField
                if !store.people.isEmpty && !search.isEmpty { peopleResults }
                if store.error != nil {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppTheme.secondaryAccent)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(store.conversations.isEmpty ? "Não foi possível atualizar as conversas." : "Histórico local disponível.").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(store.conversations.isEmpty ? "Conversas recebidas serão carregadas quando a sincronização estiver disponível." : "As mensagens salvas neste aparelho continuam acessíveis; mensagens novas aguardam sincronização.").font(.caption).foregroundStyle(.secondary)
                            Button("Tentar sincronizar") { Task { await store.refresh() } }.font(.caption.weight(.semibold))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(AppTheme.secondaryAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                }
                List {
                    Section {
                        Button { globalBadge.markSeen(); showGlobal = true } label: { conversationRow(ConversationSummary(id: "global", title: "Chat Global", username: nil, preview: "Conversa da comunidade", updatedAt: nil, unreadCount: 0, pinned: true, isGlobal: true)).overlay(alignment: .topTrailing) { if globalBadge.unread > 0 { Text(globalBadge.unread > 99 ? "99+" : "\(globalBadge.unread)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, globalBadge.unread > 99 ? 5 : 7).padding(.vertical, 4).background(Color.red, in: Capsule()).overlay(Capsule().stroke(AppTheme.pageBackground, lineWidth: 2)) } } }
                    }
                    Section("Conversas privadas") {
                        let filtered = store.conversations.filter { !$0.isGlobal && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || ($0.username ?? "").localizedCaseInsensitiveContains(search)) }
                        if filtered.isEmpty && store.error == nil { Text("Nenhuma conversa privada ainda. Use o botão de nova conversa para encontrar uma pessoa.").font(.caption).foregroundStyle(.secondary).padding(.vertical, 12) }
                        ForEach(filtered) { item in
                            let unread = store.newUnreadCount(for: item)
                            Button { store.markConversationSeen(item); selected = item } label: { conversationRow(item, unreadCount: unread) }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) { pendingDeletion = item } label: {
                                        Label("Apagar", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }.listStyle(.plain).scrollContentBackground(.hidden)
            }.background(AppTheme.pageBackground.ignoresSafeArea()).navigationBarHidden(true)
        }
        .sheet(isPresented: $showGlobal, onDismiss: { globalBadge.markSeen() }) {
            GlobalChatView(onPrivateConversationUpdate: { id, title, username, displayName, avatarUrl, preview, updatedAt in
                let item = ConversationSummary(id: id, title: title, username: username,
                    displayName: displayName, avatarUrl: avatarUrl, preview: preview,
                    updatedAt: updatedAt, unreadCount: 0, pinned: false, isGlobal: false)
                store.upsertConversation(item)
            })
        }
        .sheet(item: $selected) { item in
            PrivateConversationView(conversation: item, onMessageSent: { updated in
                store.upsertConversation(updated)
            })
        }
        .sheet(item: $viewedPerson) { person in
            PersonProfileView(person: person) {
                Task {
                    do {
                        let id = try await store.createConversation(username: person.username)
                        viewedPerson = nil
                        openConversation(id: id, person: person)
                    } catch { alertMessage = error.localizedDescription }
                }
            }
        }
        .sheet(isPresented: $showNewConversation) { NewConversationView(store: store, onOpen: { id, person in showNewConversation = false; openConversation(id: id, person: person) }) }
        .sheet(isPresented: $showProfile) { ProfileEditorView(name: $profileName, username: $profileUsername, originalUsername: store.profile?.username ?? "", avatarURL: store.profile?.avatarUrl, initialAvatarData: store.cachedAvatarData, usernameChangesRemaining: store.usernameChangesRemaining()) { name, username, avatar, removeAvatar in Task { do { try await store.saveProfile(displayName: name, username: username, avatar: avatar, removeAvatar: removeAvatar); showProfile = false } catch { alertMessage = error.localizedDescription } } } }
        .alert("Conversas", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) { Button("OK", role: .cancel) {} } message: { Text(alertMessage ?? "") }
        .confirmationDialog("Apagar conversa?", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Apagar conversa", role: .destructive) {
                guard let item = pendingDeletion else { return }
                pendingDeletion = nil
                Task {
                    if !(await store.deleteConversation(item)) {
                        alertMessage = "A conversa foi removida deste aparelho, mas o servidor não confirmou a exclusão remota."
                    }
                }
            }
            Button("Cancelar", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("A conversa e as mensagens salvas neste aparelho serão removidas.")
        }
        .task {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            await store.refresh()
            store.start()
            globalBadge.start()
        }
        .onDisappear { store.stop(); globalBadge.stop(); searchTask?.cancel() }
        .onChange(of: scenePhase) { phase in if phase == .active { store.start() } else { store.stop() } }
        .onChange(of: search) { value in searchTask?.cancel(); searchTask = Task { try? await Task.sleep(nanoseconds: 300_000_000); if !Task.isCancelled { await store.search(value) } } }
    }
    private var conversationSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
            TextField("Buscar pessoas ou conversas", text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func openConversation(id: String, person: ChatPerson) {
        let item = ConversationSummary(id: id, title: person.displayName ?? "@\(person.username)", username: person.username, displayName: person.displayName, avatarUrl: person.avatarUrl, preview: nil, updatedAt: nil, unreadCount: 0, pinned: false, isGlobal: false)
        store.upsertConversation(item)
        search = ""
        selected = item
    }
    private var accountHeader: some View { HStack(spacing: 12) { Group { if let data = store.cachedAvatarData, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(7).foregroundStyle(AppTheme.gboxGreen) } }.frame(width: 48, height: 48).background(AppTheme.gboxGreen.opacity(0.14), in: Circle()).clipShape(Circle()); VStack(alignment: .leading, spacing: 2) { Text(store.profile?.displayName ?? "Conta principal").font(.headline.weight(.bold)).foregroundStyle(.white); Text(store.profile?.username.map { "@\($0)" } ?? "Configure seu perfil").font(.caption).foregroundStyle(.secondary); Text("Identidade vinculada à conta de acesso").font(.system(size: 9, weight: .medium)).foregroundStyle(AppTheme.gboxGreen) }; Spacer(); Button { profileName = store.profile?.displayName ?? ""; profileUsername = store.profile?.username ?? ""; showProfile = true } label: { Image(systemName: "pencil.circle.fill").font(.title2).foregroundStyle(AppTheme.gboxGreen) }.accessibilityLabel("Editar perfil principal"); Button { showNewConversation = true } label: { Image(systemName: "square.and.pencil").font(.title2).foregroundStyle(.white) }.accessibilityLabel("Nova conversa") }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12) }
    private func personAvatar(_ person: ChatPerson, size: CGFloat = 40) -> some View { Group { if let raw = person.avatarUrl, let url = URL(string: raw) { AsyncImage(url: url) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(5).foregroundStyle(AppTheme.gboxGreen) } } } else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(5).foregroundStyle(AppTheme.gboxGreen) } }.frame(width: size, height: size).background(AppTheme.gboxGreen.opacity(0.12), in: Circle()).clipShape(Circle()) }
    private var peopleResults: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(store.people) { person in
                HStack(spacing: 12) {
                    Button { viewedPerson = person } label: {
                        HStack(spacing: 12) {
                            personAvatar(person)
                            VStack(alignment: .leading) {
                                Text(person.displayName ?? person.username).foregroundStyle(.white)
                                Text("@\(person.username)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { viewedPerson = person } label: { Image(systemName: "person.crop.circle") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Abrir perfil de @\(person.username)")
                    Button {
                        Task {
                            do {
                                let id = try await store.createConversation(username: person.username)
                                openConversation(id: id, person: person)
                            } catch { alertMessage = error.localizedDescription }
                        }
                    } label: { Image(systemName: "message.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Enviar mensagem para @\(person.username)")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
            }
        }
        .background(AppTheme.consoleBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 14)
        .padding(.bottom, 5)
    }
    @ViewBuilder private func conversationAvatar(_ item: ConversationSummary) -> some View {
        if item.isGlobal {
            ZStack {
                Circle().fill(AppTheme.cyberBlue.opacity(0.22))
                Image(systemName: "message.fill").foregroundStyle(AppTheme.cyberBlue)
            }
        } else if let raw = item.avatarUrl, let url = URL(string: raw), url.scheme != nil {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { privateAvatarPlaceholder() }
            }
        } else {
            privateAvatarPlaceholder()
        }
    }
    private func privateAvatarPlaceholder() -> some View {
        ZStack {
            Circle().fill(AppTheme.gboxGreen.opacity(0.18))
            Image(systemName: "person.fill").foregroundStyle(AppTheme.gboxGreen)
        }
    }
    private func conversationRow(_ item: ConversationSummary, unreadCount: Int? = nil) -> some View {
        let displayedUnread = max(0, unreadCount ?? item.unreadCount)
        return HStack(spacing: 12) {
            conversationAvatar(item).frame(width: 42, height: 42).clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if let tier = item.verifiedTier { VerificationBadge(tier: tier, compact: true) }
                    if item.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    if let date = item.updatedAt { Text(localChatTimestamp(date)).font(.caption2).foregroundStyle(.secondary) }
                }
                Text(item.preview ?? (item.username.map { "@\($0)" } ?? "Mensagens da comunidade"))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            if displayedUnread > 0 {
                Text(displayedUnread > 99 ? "99+" : "\(displayedUnread)")
                    .font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Color.red, in: Capsule())
                    .accessibilityLabel("\(displayedUnread) mensagens novas")
            }
        }
        .padding(.vertical, 5)
    }
}

private struct PersonProfileView: View {
    let person: ChatPerson
    let onMessage: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let raw = person.avatarUrl, let url = URL(string: raw) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(18).foregroundStyle(AppTheme.gboxGreen) }
                    }
                    .frame(width: 112, height: 112)
                    .background(AppTheme.gboxGreen.opacity(0.12), in: Circle())
                    .clipShape(Circle())
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 100))
                        .foregroundStyle(AppTheme.gboxGreen)
                }
                Text(person.displayName ?? person.username).font(.title2.weight(.bold))
                Text("@\(person.username)").foregroundStyle(.secondary)
                Button { onMessage() } label: { Label("Enviar mensagem", systemImage: "message.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.gboxGreen)
                    .padding(.horizontal, 28)
                Spacer()
            }
            .padding(.top, 28)
            .navigationTitle("Perfil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}

private struct ChatEmptyState: View {
    let title: String
    let systemImage: String
    let message: String
    var body: some View { VStack(spacing: 10) { Image(systemName: systemImage).font(.system(size: 34)).foregroundStyle(AppTheme.gboxGreen); Text(title).font(.headline); Text(message).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(28) }
}

private struct NewConversationView: View {
    @ObservedObject var store: ConversationsStore
    let onOpen: (String, ChatPerson) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var searching = false
    @State private var actionError: String?
    @State private var profilePerson: ChatPerson?

    private func personAvatar(_ person: ChatPerson, size: CGFloat = 40) -> some View {
        Group {
            if let raw = person.avatarUrl, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(5).foregroundStyle(AppTheme.gboxGreen) }
                }
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().padding(5).foregroundStyle(AppTheme.gboxGreen)
            }
        }
        .frame(width: size, height: size)
        .background(AppTheme.gboxGreen.opacity(0.12), in: Circle())
        .clipShape(Circle())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.cyberBlue)
                    TextField("Nome ou @username", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(!store.hasAccountSession)
                    if searching { ProgressView().controlSize(.small) }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }
                .padding(11).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10)).padding()

                if !store.hasAccountSession {
                    ChatEmptyState(title: "Conecte sua conta", systemImage: "person.crop.circle.badge.exclamationmark", message: "Entre na sua conta na aba Perfil para encontrar pessoas e iniciar conversas privadas.")
                } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ChatEmptyState(title: "Pesquise uma pessoa", systemImage: "person.2", message: "Digite o nome ou @username. Só aparecem pessoas com conta cadastrada.")
                } else if let searchError = store.searchError, !searching {
                    ChatEmptyState(title: "Não foi possível pesquisar", systemImage: "wifi.exclamationmark", message: searchError)
                } else if !searching && store.people.isEmpty {
                    ChatEmptyState(title: "Nenhum usuário encontrado", systemImage: "person.crop.circle.badge.questionmark", message: "Tente outro nome ou username.")
                } else {
                    List(store.people) { person in
                        Button {
                            Task {
                                profilePerson = person
                            }
                        } label: {
                            HStack(spacing: 12) {
                                personAvatar(person)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(person.displayName ?? person.username).foregroundStyle(.primary)
                                    Text("@\(person.username)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Nova conversa")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .onChange(of: query) { value in
                searchTask?.cancel()
                let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, store.hasAccountSession else { searching = false; store.clearSearch(); return }
                searching = true
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    await store.search(clean)
                    if !Task.isCancelled { searching = false }
                }
            }
            .onDisappear { searchTask?.cancel() }
            .sheet(item: $profilePerson) { person in
                PersonProfileView(person: person) {
                    Task {
                        do {
                            let id = try await store.createConversation(username: person.username)
                            profilePerson = nil
                            onOpen(id, person)
                        } catch { actionError = error.localizedDescription }
                    }
                }
            }
            .alert("Conversa privada", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                Button("OK", role: .cancel) { actionError = nil }
            } message: { Text(actionError ?? "") }
        }
    }
}

private struct ProfileEditorView: View {
    @Binding var name: String; @Binding var username: String; let originalUsername: String; let avatarURL: String?; let usernameChangesRemaining: Int; let onSave: (String, String, Data?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedAvatar: PhotosPickerItem?
    @State private var avatarData: Data?
    @State private var removeAvatar = false
    init(name: Binding<String>, username: Binding<String>, originalUsername: String, avatarURL: String?, initialAvatarData: Data?, usernameChangesRemaining: Int, onSave: @escaping (String, String, Data?, Bool) -> Void) { _name = name; _username = username; self.originalUsername = originalUsername; self.avatarURL = avatarURL; self.usernameChangesRemaining = usernameChangesRemaining; self.onSave = onSave; _avatarData = State(initialValue: initialAvatarData) }
    var body: some View {
        NavigationStack {
            Form {
                avatarSection
                profileDetailsSection
            }
            .navigationTitle("Meu perfil")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar", action: saveProfile)
                        .disabled(!canSave)
                }
            }
        }
    }

    private var avatarSection: some View {
        Section("Imagem de perfil") {
            HStack {
                Spacer()
                avatarPreview
                    .frame(width: 82, height: 82)
                    .clipShape(Circle())
                Spacer()
            }
            PhotosPicker(selection: $selectedAvatar, matching: .images) {
                Label("Escolher imagem", systemImage: "photo")
            }
            .frame(maxWidth: .infinity, alignment: .center)
            if avatarData != nil || avatarURL != nil || UserDefaults.standard.data(forKey: "sharedProfile.avatarData") != nil {
                Button("Remover foto de perfil", role: .destructive) {
                    avatarData = nil
                    selectedAvatar = nil
                    removeAvatar = true
                }
            }
        }
        .onChange(of: selectedAvatar) { item in
            Task { await loadAvatar(item) }
        }
    }

    @ViewBuilder
    private var avatarPreview: some View {
        if let avatarData, let image = UIImage(data: avatarData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else if let avatarURL, let url = URL(string: avatarURL) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "person.crop.circle")
                        .resizable()
                        .scaledToFit()
                        .padding(18)
                }
            }
        } else {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 64))
                .foregroundStyle(AppTheme.gboxGreen)
        }
    }

    private var profileDetailsSection: some View {
        Section("Perfil compartilhado") {
            TextField("Nome", text: $name)
            TextField("@username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text("O mesmo perfil será usado no Chat, Feedbacks e Referências. O @username precisa ser único.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(usernameChangesRemaining == 0
                 ? "Você já usou as 2 alterações de @username desta semana."
                 : "Alterações de @username disponíveis nesta semana: \(usernameChangesRemaining) de 2.")
                .font(.caption)
                .foregroundStyle(usernameChangesRemaining == 0 ? AppTheme.secondaryAccent : Color.white.opacity(0.6))
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.isEmpty
            && !(usernameChangesRemaining == 0
                 && username.replacingOccurrences(of: "@", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(originalUsername) != .orderedSame)
    }

    private func saveProfile() {
        onSave(
            name.trimmingCharacters(in: .whitespacesAndNewlines),
            username.replacingOccurrences(of: "@", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines),
            avatarData,
            removeAvatar
        )
    }

    private func loadAvatar(_ item: PhotosPickerItem?) async { guard let item else { return }; guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }; let size = CGSize(width: 512, height: 512); let rendered = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }; avatarData = rendered.jpegData(compressionQuality: 0.84); removeAvatar = false }
}

private struct PrivateConversationView: View {
    let conversation: ConversationSummary
    var onMessageSent: ((ConversationSummary) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var messages: [PrivateMessage] = []
    @State private var draft = ""
    @State private var reply: PrivateMessage?
    @State private var error: String?
    @State private var timer: Task<Void, Never>?
    @State private var details: PrivateMessage?
    @State private var privatePlayer: AVAudioPlayer?
    @State private var privatePlayingID: String?
    @State private var privatePlaybackRate = 1.0
    @State private var resolvedConversationID: String?
    @State private var recording = false
    @State private var audioLocked = false
    @State private var audioCancelArmed = false
    @State private var recorder: AVAudioRecorder?
    @State private var recordURL: URL?
    @State private var audioData: Data?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedVideo: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var videoData: Data?
    @State private var videoPreviewURL: URL?
    @State private var previewPlayer: AVAudioPlayer?
    private var isPendingConversation: Bool { resolvedConversationID == nil && conversation.id.hasPrefix("new:") }
    private var activeConversationID: String { resolvedConversationID ?? conversation.id }
    private var messageCacheKey: String { "privateChat.messages.\(activeConversationID)" }
    var body: some View { VStack(spacing: 0) { HStack(spacing: 10) { if let raw = conversation.avatarUrl, let url = URL(string: raw) { AsyncImage(url: url) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { Image(systemName: "person.crop.circle.fill") } }.frame(width: 42, height: 42).clipShape(Circle()) } else { Image(systemName: "person.crop.circle.fill").font(.system(size: 36)).foregroundStyle(AppTheme.gboxGreen) }; VStack(alignment: .leading, spacing: 2) { Text(conversation.displayName ?? conversation.title).font(.headline); if let username = conversation.username { Text("@\(username)").font(.caption).foregroundStyle(.secondary) } }; Spacer() }.padding(.horizontal, 14).padding(.vertical, 9).background(AppTheme.pageBackground); ScrollViewReader { proxy in ScrollView { LazyVStack(spacing: 8) { ForEach(messages) { message in privateMessageRow(message).id(message.id) } }.padding(12) }.onChange(of: messages.count) { _ in if let id = messages.last?.id { proxy.scrollTo(id, anchor: .bottom) } } }; if let reply { HStack { Text("Respondendo: \(reply.text ?? "mídia")").font(.caption).lineLimit(1); Spacer(); Button { self.reply = nil } label: { Image(systemName: "xmark.circle.fill") } }.padding(8) }; if let imageData, let image = UIImage(data: imageData) { HStack(spacing: 8) { Image(uiImage: image).resizable().scaledToFill().frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 8)); Text("Imagem pronta").font(.caption); Button { self.imageData = nil; selectedPhoto = nil } label: { Image(systemName: "xmark.circle.fill") }; Spacer() }.padding(.horizontal, 12) }; if let videoPreviewURL { HStack(spacing: 8) { VideoPlayer(player: AVPlayer(url: videoPreviewURL)).frame(width: 100, height: 58).clipShape(RoundedRectangle(cornerRadius: 8)); Text("Vídeo pronto").font(.caption); Button { removePrivateVideo() } label: { Image(systemName: "xmark.circle.fill") }; Spacer() }.padding(.horizontal, 12) }; if recording || audioData != nil { HStack { Image(systemName: audioLocked ? "lock.fill" : "waveform").foregroundStyle(.red); Text(recording ? (audioLocked ? "Áudio pronto — toque em enviar" : "Gravando… solte para concluir") : "Prévia do áudio").font(.caption); Spacer(); if !recording, let previewPlayer { Button { if previewPlayer.isPlaying { previewPlayer.pause() } else { _ = previewPlayer.play() } } label: { Image(systemName: previewPlayer.isPlaying ? "pause.fill" : "play.fill") } }; Button { cancelRecording() } label: { Image(systemName: "xmark.circle.fill") } }.padding(.horizontal, 12) }; HStack(spacing: 8) { PhotosPicker(selection: $selectedPhoto, matching: .images) { Image(systemName: "photo").frame(width: 34, height: 42) }.accessibilityLabel("Enviar imagem"); PhotosPicker(selection: $selectedVideo, matching: .videos) { Image(systemName: "video").frame(width: 34, height: 42) }.accessibilityLabel("Enviar vídeo"); if audioData == nil { Image(systemName: recording ? (audioLocked ? "lock.fill" : "mic.fill") : "mic.fill").frame(width: 34, height: 42).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { value in if !recording { beginRecording() }; guard recording, !audioLocked else { return }; audioCancelArmed = value.translation.width < -80; if value.translation.height < -45 { audioLocked = true } }.onEnded { _ in if recording && audioCancelArmed { cancelRecording() } else if recording && !audioLocked { finishRecording() } }) }; if !recording && audioData == nil { TextField("Mensagem", text: $draft, axis: .vertical).textFieldStyle(.roundedBorder) }; Button { Task { await send() } } label: { Image(systemName: "paperplane.fill") }.disabled(recording || (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && audioData == nil && imageData == nil && videoData == nil)) }.padding() }.background(AppTheme.pageBackground.ignoresSafeArea()).navigationTitle("Conversa").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }.task { loadCachedMessages(); if !isPendingConversation { await poll() }; timer = Task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 4_000_000_000); if !isPendingConversation { await poll() } } } }.onDisappear { timer?.cancel(); recorder?.stop(); previewPlayer?.stop(); removePrivateVideo() }.onChange(of: selectedPhoto) { item in Task { await loadPrivatePhoto(item) } }.onChange(of: selectedVideo) { item in Task { await loadPrivateVideo(item) } }.alert("Conversa", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }.sheet(item: $details) { message in MessageDetailsView(message: message) } }
    private func poll() async {
        guard !isPendingConversation else { return }
        do {
            guard let request = FilzaLicense.makeChatRequest(path: "/conversations/\(activeConversationID)") else { throw ChatError.missingKey }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ChatError.server("Não foi possível carregar esta conversa.", (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            guard !data.isEmpty else { error = nil; return }
            let result = try JSONDecoder().decode(PrivateConversationEnvelope.self, from: data)
            let cachedIDs = Set(messages.map(\.id))
            let accepted = result.messages.filter {
                cachedIDs.contains($0.id) || ChatLocalHistoryPolicy.isAfterInstallation($0.createdAt)
            }
            var mergedByID: [String: PrivateMessage] = [:]
            for message in messages { mergedByID[message.id] = message }
            for message in accepted { mergedByID[message.id] = message }
            messages = mergedByID.values.sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
            if let cached = try? JSONEncoder().encode(messages) {
                UserDefaults.standard.set(cached, forKey: messageCacheKey)
            }
            error = nil
        } catch {
            if messages.isEmpty { self.error = "Não foi possível carregar esta conversa agora." }
        }
    }
    private func loadCachedMessages() {
        guard !isPendingConversation, let data = UserDefaults.standard.data(forKey: messageCacheKey) else { return }
        if let cached = try? JSONDecoder().decode([PrivateMessage].self, from: data) { messages = cached }
    }
    private func resolveConversationID() async throws -> String { guard isPendingConversation else { return conversation.id }; guard let username = conversation.username else { throw ChatError.server("Não foi possível identificar o destinatário.", 0) }; let body = try JSONSerialization.data(withJSONObject: ["username": username]); guard let request = FilzaLicense.makeChatRequest(path: "/conversations", method: "POST", body: body) else { throw ChatError.missingKey }; let (data, response) = try await URLSession.shared.data(for: request); guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ChatError.server("Não foi possível criar a conversa no servidor.", (response as? HTTPURLResponse)?.statusCode ?? 0) }; if !data.isEmpty, let object = try? JSONSerialization.jsonObject(with: data), let id = chatResponseID(object), !id.isEmpty { return id }; if let id = chatResponseIDFromLocation(http.value(forHTTPHeaderField: "Location")), !id.isEmpty { return id }; guard let listRequest = FilzaLicense.makeChatRequest(path: "/conversations") else { throw ChatError.missingKey }; let (listData, listResponse) = try await URLSession.shared.data(for: listRequest); guard (listResponse as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true, let object = try? JSONSerialization.jsonObject(with: listData) as? [String: Any], let items = object["conversations"] as? [[String: Any]], let item = items.first(where: { ($0["username"] as? String)?.caseInsensitiveCompare(username) == .orderedSame }), let id = chatResponseID(item), !id.isEmpty else { throw ChatError.server("O servidor não retornou o identificador desta conversa.", 0) }; return id }
    private func sendPrivateRequest(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ChatError.invalid }
        guard (200..<300).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let detail = (object?["detail"] as? String) ?? (object?["message"] as? String) ?? (object?["error"] as? String)
            throw ChatError.server(detail ?? "HTTP \(http.statusCode)", http.statusCode)
        }
        return data
    }

    private func sendPrivateMultipart(id: String, text: String, reply: PrivateMessage?, audio: Data?, image: Data? = nil, video: Data? = nil) async throws -> Data {
        let boundary = "PrivateChat-\(UUID().uuidString)"
        var body = Data()
        body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"text\"\r\n\r\n\(text)\r\n")
        if let reply { body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"reply_to_id\"\r\n\r\n\(reply.id)\r\n") }
        if let audio {
            body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"chat-audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n")
            body.append(audio)
            body.appendUTF8("\r\n")
        }
        if let image {
            body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"chat-image.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
            body.append(image)
            body.appendUTF8("\r\n")
        }
        if let video {
            body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"video\"; filename=\"chat-video.mp4\"\r\nContent-Type: video/mp4\r\n\r\n")
            body.append(video)
            body.appendUTF8("\r\n")
        }
        body.appendUTF8("--\(boundary)--\r\n")
        guard var request = FilzaLicense.makeChatRequest(path: "/conversations/\(id)/messages", method: "POST", body: body) else { throw ChatError.missingKey }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        return try await sendPrivateRequest(request)
    }

    private func sendPrivateMessage(id: String, text: String, reply: PrivateMessage?, audio: Data?, image: Data? = nil, video: Data? = nil) async throws -> Data {
        if let audio { return try await sendPrivateMultipart(id: id, text: text, reply: reply, audio: audio) }
        if image != nil || video != nil { return try await sendPrivateMultipart(id: id, text: text, reply: reply, audio: nil, image: image, video: video) }
        var payload: [String: Any] = ["text": text]
        if let reply { payload["reply_to_id"] = reply.id }
        var contentPayload: [String: Any] = ["content": text]
        var messagePayload: [String: Any] = ["message": text]
        if let reply {
            contentPayload["reply_to_id"] = reply.id
            messagePayload["reply_to_id"] = reply.id
        }
        let payloadVariants: [[String: Any]] = [payload, contentPayload, messagePayload]
        var lastError: Error?
        for variant in payloadVariants {
            let body = try JSONSerialization.data(withJSONObject: variant)
            guard let request = FilzaLicense.makeChatRequest(path: "/conversations/\(id)/messages", method: "POST", body: body) else { throw ChatError.missingKey }
            do { return try await sendPrivateRequest(request) }
            catch let caughtError as ChatError {
                lastError = caughtError
                if case .server(_, let status) = caughtError, [400, 415, 422].contains(status) { continue }
                throw caughtError
            }
        }
        if let chatError = lastError as? ChatError { throw chatError }
        return try await sendPrivateMultipart(id: id, text: text, reply: reply, audio: nil)
    }

    private func send() async {
        if recording { finishRecording() }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || audioData != nil || imageData != nil || videoData != nil else { return }
        do {
            let id = try await resolveConversationID()
            resolvedConversationID = id
            _ = try await sendPrivateMessage(id: id, text: text, reply: reply, audio: audioData, image: imageData, video: videoData)
            let preview = !text.isEmpty ? text : (imageData != nil ? "Foto" : (videoData != nil ? "Vídeo" : "Áudio"))
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let updated = ConversationSummary(id: id, title: conversation.title,
                username: conversation.username, displayName: conversation.displayName,
                avatarUrl: conversation.avatarUrl, preview: preview,
                updatedAt: formatter.string(from: Date()), unreadCount: 0,
                pinned: conversation.pinned, isGlobal: false)
            onMessageSent?(updated)
            draft = ""
            audioData = nil
            imageData = nil
            selectedPhoto = nil
            removePrivateVideo()
            reply = nil
            previewPlayer = nil
            await poll()
        } catch let caughtError { self.error = caughtError.localizedDescription }
    }
    private func beginRecording() { guard !recording, audioData == nil else { return }; do { let session = AVAudioSession.sharedInstance(); try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker]); try session.setActive(true); let url = FileManager.default.temporaryDirectory.appendingPathComponent("private-chat-\(UUID().uuidString).m4a"); let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]; let recorder = try AVAudioRecorder(url: url, settings: settings); recorder.record(); self.recorder = recorder; recordURL = url; recording = true; audioLocked = false; audioCancelArmed = false } catch { self.error = "Não foi possível iniciar a gravação: \(error.localizedDescription)" } }
    private func finishRecording() { recorder?.stop(); recording = false; guard let url = recordURL else { return }; do { audioData = try Data(contentsOf: url); previewPlayer = try AVAudioPlayer(contentsOf: url); previewPlayer?.prepareToPlay() } catch { self.error = "Não foi possível preparar o áudio." } }
    private func cancelRecording() { recorder?.stop(); previewPlayer?.stop(); if let url = recordURL { try? FileManager.default.removeItem(at: url) }; recorder = nil; recordURL = nil; audioData = nil; recording = false; audioLocked = false; audioCancelArmed = false }
    private func loadPrivatePhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let original = UIImage(data: data) else { throw ChatError.invalid }
            let scale = min(1, 1920 / max(original.size.width, original.size.height))
            let size = CGSize(width: max(1, original.size.width * scale), height: max(1, original.size.height * scale))
            let rendered = UIGraphicsImageRenderer(size: size).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
            guard let jpeg = rendered.jpegData(compressionQuality: 0.82), jpeg.count <= 9_500_000 else { throw ChatError.server("Imagem muito grande; escolha outra.", 0) }
            imageData = jpeg
        } catch let caughtError { self.error = caughtError.localizedDescription; selectedPhoto = nil }
    }
    private func loadPrivateVideo(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ChatError.invalid }
            guard data.count <= 20_000_000 else { throw ChatError.server("Vídeo muito grande; escolha outro.", 0) }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("private-video-\(UUID().uuidString).mp4")
            try data.write(to: url, options: .atomic)
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            guard duration <= 60 else { throw ChatError.server("O vídeo deve ter no máximo 60 segundos.", 0) }
            videoData = data; videoPreviewURL = url
        } catch let caughtError { removePrivateVideo(); self.error = caughtError.localizedDescription; selectedVideo = nil }
    }
    private func removePrivateVideo() {
        if let url = videoPreviewURL { try? FileManager.default.removeItem(at: url) }
        videoData = nil; videoPreviewURL = nil; selectedVideo = nil
    }
    private func privateMessageRow(_ message: PrivateMessage) -> some View { HStack { if message.isMine { Spacer(minLength: 38) }; VStack(alignment: message.isMine ? .trailing : .leading, spacing: 4) { if let replyText = message.replyText { Text("↳ \(replyText)").font(.caption2).foregroundStyle(.secondary) }; if let raw = message.imageUrl, let url = URL(string: raw) { AsyncImage(url: url) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { ProgressView() } }.frame(width: 220, height: 180).clipShape(RoundedRectangle(cornerRadius: 12)) }; if let raw = message.videoUrl, let url = URL(string: raw) { VideoPlayer(player: AVPlayer(url: url)).frame(width: 220, height: 180).clipShape(RoundedRectangle(cornerRadius: 12)) }; if let audio = message.audioUrl { HStack { Button { Task { await playPrivateAudio(audio, id: message.id) } } label: { Label(privatePlayingID == message.id ? "Pausar áudio" : "Reproduzir áudio", systemImage: privatePlayingID == message.id ? "pause.fill" : "play.fill") }; Menu { ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in Button("\(rate, specifier: "%.2g")×") { privatePlaybackRate = rate; privatePlayer?.rate = Float(rate) } } } label: { Text("\(privatePlaybackRate, specifier: "%.2g")×") } }.font(.caption) }; if message.deletedAt == nil, let text = message.text, !text.isEmpty { Text(text).foregroundStyle(.white).textSelection(.enabled) } else if message.deletedAt != nil { Text("Mensagem excluída").foregroundStyle(.secondary).italic() }; HStack(spacing: 4) { Text(localChatTimestamp(message.createdAt)).font(.caption2); if message.isMine {
                            HStack(spacing: -2) {
                                Image(systemName: "checkmark")
                                if message.deliveredAt != nil || message.readAt != nil { Image(systemName: "checkmark") }
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(message.readAt != nil ? AppTheme.cyberBlue : .secondary)
                        } }.foregroundStyle(.secondary) }.padding(10).background(message.isMine ? AppTheme.cyberBlue.opacity(0.75) : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 15)); if !message.isMine { Spacer(minLength: 38) } }.contentShape(Rectangle()).contextMenu { Button { UIPasteboard.general.string = message.text ?? "" } label: { Label("Copiar", systemImage: "doc.on.doc") }; Button { reply = message } label: { Label("Responder", systemImage: "arrowshape.turn.up.left") }; Menu { ForEach(["👍", "❤️", "😂", "😮", "😢", "🔥"], id: \.self) { emoji in Button(emoji) { Task { await react(message, emoji: emoji) } } } } label: { Label("Reagir", systemImage: "face.smiling") }; Button { details = message } label: { Label("Detalhes", systemImage: "info.circle") }; if message.isMine { Button(role: .destructive) { Task { await mutate(message, method: "DELETE", path: "/conversations/\(activeConversationID)/messages/\(message.id)") } } label: { Label("Excluir", systemImage: "trash") } } else { Button(role: .destructive) { Task { await mutate(message, method: "POST", path: "/conversations/\(activeConversationID)/messages/\(message.id)/reports") } } label: { Label("Denunciar", systemImage: "flag") } } } }
    private func playPrivateAudio(_ raw: String, id: String) async { if privatePlayingID == id { privatePlayer?.pause(); privatePlayingID = nil; return }; let filename = URL(string: raw)?.lastPathComponent ?? raw; guard !filename.contains("/") && !filename.isEmpty, let request = FilzaLicense.makeChatRequest(path: "/conversations/\(activeConversationID)/audio/\(filename)") else { error = "URL de áudio inválida."; return }; do { let (data, response) = try await URLSession.shared.data(for: request); guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true else { throw ChatError.invalid }; let p = try AVAudioPlayer(data: data); p.enableRate = true; p.rate = Float(privatePlaybackRate); p.prepareToPlay(); p.play(); privatePlayer = p; privatePlayingID = id } catch let caughtError { error = "Não foi possível reproduzir o áudio: \(caughtError.localizedDescription)" } }
    private func react(_ message: PrivateMessage, emoji: String) async {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["emoji": emoji])
            guard let request = FilzaLicense.makeChatRequest(path: "/conversations/\(activeConversationID)/messages/\(message.id)/reactions", method: "POST", body: body) else { throw ChatError.missingKey }
            _ = try await URLSession.shared.data(for: request); await poll()
        } catch let caughtError { self.error = caughtError.localizedDescription }
    }
    private func mutate(_ message: PrivateMessage, method: String, path: String) async { do { guard let request = FilzaLicense.makeChatRequest(path: path, method: method) else { throw ChatError.missingKey }; _ = try await URLSession.shared.data(for: request); await poll() } catch let caughtError { self.error = caughtError.localizedDescription } }
}

private struct MessageDetailsView: View {
    let message: PrivateMessage
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { Form { LabeledContent("Enviada", value: localChatTimestamp(message.createdAt)); LabeledContent("Entregue", value: localChatTimestamp(message.deliveredAt)); LabeledContent("Lida", value: localChatTimestamp(message.readAt)) }.navigationTitle("Detalhes da mensagem").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } } } }
}
