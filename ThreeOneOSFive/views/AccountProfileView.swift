import SwiftUI
import PhotosUI
import UIKit

private struct AccountProfile: Decodable {
    let username: String
    let displayName: String
    let avatarUrl: String?

    init(username: String, displayName: String, avatarUrl: String? = nil) {
        self.username = username
        self.displayName = displayName
        self.avatarUrl = avatarUrl
    }

    enum CodingKeys: String, CodingKey { case username, displayName, display_name, avatarUrl, avatar_url }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decode(String.self, forKey: .username)
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? (try? c.decode(String.self, forKey: .display_name)) ?? ""
        avatarUrl = (try? c.decode(String.self, forKey: .avatarUrl)) ?? (try? c.decode(String.self, forKey: .avatar_url))
    }
}

private struct AccountEnvelope: Decodable {
    let token: String?
    let profile: AccountProfile?
}

@MainActor private final class AccountStore: ObservableObject {
    @Published var profile: AccountProfile?
    @Published var loading = false
    @Published var message: String?
    @Published var loggedIn = false

    private let tokenKey = "gbox-account-token"
    private let cachedUsernameKey = "gbox-account-profile-username"
    private let cachedDisplayNameKey = "gbox-account-profile-display-name"
    private let cachedAvatarURLKey = "gbox-account-profile-avatar-url"
    private let linkedChatUsernameKey = "gbox-account-chat-linked-username"
    private let lastAvatarOwnerKey = "gbox-account-last-avatar-owner"

    func load() async {
        if let cached = cachedProfile() {
            profile = cached
            loggedIn = true
        }
        guard let token = LicenseCredentialStore.string(for: tokenKey), !token.isEmpty else {
            loggedIn = false
            return
        }

        do {
            let remote = try await requestProfile(path: "/auth/account/me")
            profile = remote
            loggedIn = true
            cacheProfile(remote)
            restoreAvatar(for: remote.username)
            if UserDefaults.standard.string(forKey: linkedChatUsernameKey)?.caseInsensitiveCompare(remote.username) != .orderedSame {
                do { try await syncGlobalChatProfile(remote) }
                catch { message = "Conta mantida. Não consegui vincular o perfil do Chat Global ainda: \(error.localizedDescription)" }
            }
        } catch {
            // Erros de rede, HTTP 5xx ou cabeçalho não encaminhado não podem apagar
            // a sessão local. Somente o botão explícito "Desconectar conta" remove o token.
            loggedIn = profile != nil
            message = "Não foi possível atualizar o perfil agora; mantive sua conta conectada. \(error.localizedDescription)"
        }
    }

    func authenticate(username: String, password: String, displayName: String, register: Bool) async {
        loading = true
        defer { loading = false }
        do {
            let path = register ? "/auth/account/register" : "/auth/account/login"
            let payload: [String: Any] = register
                ? ["username": username, "password": password, "display_name": displayName]
                : ["username": username, "password": password]
            let data = try await request(path: path, method: "POST", body: payload)
            let result = try JSONDecoder().decode(AccountEnvelope.self, from: data)
            guard let token = result.token, let accountProfile = result.profile else { throw AccountError.invalid }

            prepareForAccountChange(to: accountProfile)
            LicenseCredentialStore.saveKeychainOnly(token, for: tokenKey)
            profile = accountProfile
            loggedIn = true
            cacheProfile(accountProfile)
            restoreAvatar(for: accountProfile.username)
            message = nil

            do { try await syncGlobalChatProfile(accountProfile) }
            catch { message = "Conta conectada, mas a sincronização com o Chat Global precisa ser concluída: \(error.localizedDescription)" }
        } catch {
            message = error.localizedDescription
        }
    }

    func save(displayName: String, username: String, avatar: Data?, removeAvatar: Bool = false) async {
        loading = true
        defer { loading = false }
        do {
            _ = try await request(path: "/profile", method: "PUT", body: ["display_name": displayName, "username": username])
            var updated = AccountProfile(username: username, displayName: displayName, avatarUrl: profile?.avatarUrl)
            profile = updated
            loggedIn = true
            cacheProfile(updated)

            if let avatar {
                try await uploadAvatar(avatar)
                UserDefaults.standard.set(avatar, forKey: "sharedProfile.avatarData")
                UserDefaults.standard.set(avatar, forKey: avatarCacheKey(for: username))
            } else if removeAvatar {
                try await deleteAvatar()
                UserDefaults.standard.removeObject(forKey: "sharedProfile.avatarData")
                UserDefaults.standard.removeObject(forKey: avatarCacheKey(for: username))
            }

            var chatSyncError: Error?
            do { try await syncGlobalChatProfile(updated) }
            catch { chatSyncError = error }

            if let remote = try? await requestProfile(path: "/auth/account/me") {
                updated = remote
                profile = remote
                cacheProfile(remote)
                if !removeAvatar { restoreAvatar(for: remote.username) }
            }
            profile = updated
            loggedIn = true

            if let chatSyncError {
                message = "Perfil salvo. O vínculo com o Chat Global será repetido ao abrir o chat: \(chatSyncError.localizedDescription)"
            } else {
                message = "Perfil salvo no servidor."
            }
        } catch {
            // A falha em salvar não remove o token nem desconecta a conta.
            message = error.localizedDescription
        }
    }

    func logout() async {
        _ = try? await request(path: "/auth/account/logout", method: "POST", body: [String: Any]())
        LicenseCredentialStore.deleteKeychainOnly(tokenKey)
        UserDefaults.standard.removeObject(forKey: cachedUsernameKey)
        UserDefaults.standard.removeObject(forKey: cachedDisplayNameKey)
        UserDefaults.standard.removeObject(forKey: cachedAvatarURLKey)
        UserDefaults.standard.removeObject(forKey: linkedChatUsernameKey)
        UserDefaults.standard.removeObject(forKey: "sharedProfile.username")
        UserDefaults.standard.removeObject(forKey: "sharedProfile.displayName")
        profile = nil
        loggedIn = false
        message = nil
    }

    private func cachedProfile() -> AccountProfile? {
        guard let username = UserDefaults.standard.string(forKey: cachedUsernameKey),
              let displayName = UserDefaults.standard.string(forKey: cachedDisplayNameKey) else { return nil }
        return AccountProfile(username: username, displayName: displayName,
                              avatarUrl: UserDefaults.standard.string(forKey: cachedAvatarURLKey))
    }

    private func cacheProfile(_ value: AccountProfile) {
        UserDefaults.standard.set(value.username, forKey: cachedUsernameKey)
        UserDefaults.standard.set(value.username.lowercased(), forKey: lastAvatarOwnerKey)
        UserDefaults.standard.set(value.displayName, forKey: cachedDisplayNameKey)
        if let avatarUrl = value.avatarUrl {
            UserDefaults.standard.set(avatarUrl, forKey: cachedAvatarURLKey)
        } else {
            UserDefaults.standard.removeObject(forKey: cachedAvatarURLKey)
        }
        // As telas de conversa usam estas chaves compartilhadas para mostrar o mesmo perfil.
        UserDefaults.standard.set(value.username, forKey: "sharedProfile.username")
        UserDefaults.standard.set(value.displayName, forKey: "sharedProfile.displayName")
    }

    private func prepareForAccountChange(to newProfile: AccountProfile) {
        if let oldUsername = UserDefaults.standard.string(forKey: cachedUsernameKey) ?? UserDefaults.standard.string(forKey: lastAvatarOwnerKey),
           oldUsername.caseInsensitiveCompare(newProfile.username) != .orderedSame {
            UserDefaults.standard.removeObject(forKey: "sharedProfile.avatarData")
        }
    }

    private func avatarCacheKey(for username: String) -> String {
        "gbox-account-avatar-\(username.lowercased())"
    }

    private func restoreAvatar(for username: String) {
        if let data = UserDefaults.standard.data(forKey: avatarCacheKey(for: username)) {
            UserDefaults.standard.set(data, forKey: "sharedProfile.avatarData")
        }
    }

    private func syncGlobalChatProfile(_ value: AccountProfile) async throws {
        _ = try await request(path: "/global-chat/profile", method: "POST", body: ["username": value.username])
        UserDefaults.standard.set(value.username.lowercased(), forKey: linkedChatUsernameKey)
        UserDefaults.standard.set(value.username, forKey: "sharedProfile.username")
        UserDefaults.standard.set(value.displayName, forKey: "sharedProfile.displayName")
    }

    private func requestProfile(path: String) async throws -> AccountProfile {
        let data = try await request(path: path)
        let result = try JSONDecoder().decode(AccountEnvelope.self, from: data)
        guard let profile = result.profile else { throw AccountError.invalid }
        return profile
    }

    private func request(path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        let requestBody: Data?
        if let body { requestBody = try JSONSerialization.data(withJSONObject: body) } else { requestBody = nil }
        guard let request = FilzaLicense.makeChatRequest(path: path, method: method, body: requestBody) else { throw AccountError.invalid }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AccountError.invalid }
        guard (200..<300).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw AccountError.server((object?["detail"] as? String) ?? (object?["message"] as? String) ?? "Servidor recusou a operação.")
        }
        return data
    }

    private func uploadAvatar(_ avatar: Data) async throws {
        let boundary = "AccountAvatar-\(UUID().uuidString)"
        var body = Data()
        body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"profile.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(avatar)
        body.appendUTF8("\r\n--\(boundary)--\r\n")
        guard var request = FilzaLicense.makeChatRequest(path: "/profile/avatar", method: "POST", body: body) else { throw AccountError.invalid }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw AccountError.server((object?["detail"] as? String) ?? (object?["message"] as? String) ?? "Não foi possível salvar a foto no servidor.")
        }
    }

    private func deleteAvatar() async throws {
        _ = try await request(path: "/profile/avatar", method: "DELETE")
    }
}

private enum AccountError: LocalizedError {
    case invalid
    case server(String)
    var errorDescription: String? {
        switch self {
        case .invalid: return "Resposta inválida da conta."
        case .server(let value): return value
        }
    }
}

struct AccountProfileView: View {
    @StateObject private var store = AccountStore()
    @State private var register = false
    @State private var username = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var avatarData: Data?
    @State private var removeAvatar = false

    var body: some View {
        NavigationStack {
            Form {
                if let profile = store.profile, store.loggedIn {
                    Section("Conta conectada") {
                        HStack(spacing: 12) {
                            profileAvatar(profile: profile)
                            VStack(alignment: .leading) {
                                Text(profile.displayName).font(.headline)
                                Text("@\(profile.username)").foregroundStyle(.secondary)
                            }
                        }
                        TextField("Nome", text: $displayName)
                        TextField("@username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        PhotosPicker(selection: $selectedPhoto, matching: .images) { Label("Trocar foto de perfil", systemImage: "photo") }
                        if avatarData != nil || profile.avatarUrl != nil || UserDefaults.standard.data(forKey: "sharedProfile.avatarData") != nil {
                            Button("Remover foto de perfil", role: .destructive) {
                                avatarData = nil
                                selectedPhoto = nil
                                removeAvatar = true
                            }
                        }
                        Button(store.loading ? "Salvando…" : "Salvar perfil") {
                            Task {
                                await store.save(displayName: displayName,
                                                 username: username.replacingOccurrences(of: "@", with: ""),
                                                 avatar: avatarData,
                                                 removeAvatar: removeAvatar)
                                avatarData = nil
                                removeAvatar = false
                            }
                        }
                        .disabled(store.loading || displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || username.isEmpty)
                        Button("Desconectar conta", role: .destructive) { Task { await store.logout() } }
                    }
                } else {
                    Section(register ? "Criar conta" : "Conectar conta") {
                        TextField("Username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        if register { TextField("Nome exibido", text: $displayName) }
                        SecureField("Senha (mínimo 8 caracteres)", text: $password)
                        Button(store.loading ? "Aguarde…" : (register ? "Criar e conectar" : "Entrar")) {
                            Task {
                                await store.authenticate(username: username.replacingOccurrences(of: "@", with: ""),
                                                        password: password,
                                                        displayName: displayName,
                                                        register: register)
                            }
                        }
                        .disabled(store.loading || username.isEmpty || password.isEmpty || (register && displayName.isEmpty))
                        Button(register ? "Já tenho conta" : "Criar nova conta") { register.toggle(); store.message = nil }
                    }
                }
                if let message = store.message {
                    Section {
                        Text(message).foregroundStyle(message.localizedCaseInsensitiveContains("salvo") || message.localizedCaseInsensitiveContains("conectada") ? AppTheme.cyberBlue : AppTheme.secondaryAccent)
                    }
                }
                Section {
                    Text("A conta fica vinculada ao servidor e permanece conectada ao trocar de aba. Depois de reinstalar o app, use o mesmo username e senha para restaurar o perfil.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Perfil")
            .task {
                await store.load()
                if let profile = store.profile {
                    username = profile.username
                    displayName = profile.displayName
                    avatarData = UserDefaults.standard.data(forKey: "sharedProfile.avatarData")
                }
            }
            .onChange(of: selectedPhoto) { item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        avatarData = UIImage(data: data)?.jpegData(compressionQuality: 0.84)
                        removeAvatar = false
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func profileAvatar(profile: AccountProfile) -> some View {
        if let data = avatarData ?? UserDefaults.standard.data(forKey: "sharedProfile.avatarData"),
           let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 58, height: 58).clipShape(Circle())
        } else if let url = profile.avatarUrl.flatMap(URL.init(string:)) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit()
                    .foregroundStyle(AppTheme.gboxGreen)
            }
            .frame(width: 58, height: 58).clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill").font(.system(size: 48)).foregroundStyle(AppTheme.gboxGreen)
                .frame(width: 58, height: 58)
        }
    }
}

private extension Data {
    mutating func appendUTF8(_ value: String) {
        if let data = value.data(using: .utf8) { append(data) }
    }
}
