import SwiftUI
import UIKit

private struct VerifiedPost: Identifiable, Decodable {
    let id: String
    let title: String
    let description: String?
    let videoId: String?
    let youtubeUrl: String?
    let displayName: String
    let username: String?
    let tier: String
    var likes: Int
    var likedByMe: Bool
    let createdAt: String?

    enum CodingKeys: String, CodingKey { case id, title, description, videoId, youtubeUrl, displayName, username, tier, likes, likedByMe, createdAt }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) { id = s } else { id = String(try c.decode(Int.self, forKey: .id)) }
        title = (try? c.decode(String.self, forKey: .title)) ?? "Publicação"
        description = try? c.decode(String.self, forKey: .description)
        videoId = try? c.decode(String.self, forKey: .videoId)
        youtubeUrl = try? c.decode(String.self, forKey: .youtubeUrl)
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? "Revendedor verificado"
        username = try? c.decode(String.self, forKey: .username)
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "Pro"
        likes = (try? c.decode(Int.self, forKey: .likes)) ?? 0
        likedByMe = (try? c.decode(Bool.self, forKey: .likedByMe)) ?? false
        createdAt = try? c.decode(String.self, forKey: .createdAt)
    }
    var videoURL: URL? {
        if let youtubeUrl, let url = URL(string: youtubeUrl), ["youtube.com", "www.youtube.com", "youtu.be", "m.youtube.com"].contains(url.host?.lowercased() ?? "") { return url }
        guard let videoId, !videoId.isEmpty, videoId.count <= 20, videoId.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(videoId)")
    }
    var thumbnail: URL? { videoId.flatMap { URL(string: "https://img.youtube.com/vi/\($0)/hqdefault.jpg") } }
}

private struct SellerSession: Codable {
    let token: String
    let seller: Seller
    let needsDisplayName: Bool
    struct Seller: Codable { let id: String?; let displayName: String?; let tier: String? }
}

@MainActor
private final class VerifiedSellersModel: ObservableObject {
    @Published var posts: [VerifiedPost] = []
    @Published var myPosts: [VerifiedPost] = []
    @Published var session: SellerSession?
    @Published var busy = false
    @Published var isPublishing = false
    @Published var error: String?
    private let tokenAccount = "verified-seller-token"
    private let base = "/verified-sellers"
    @Published var isLoadingMine = false
    @Published var deletingIDs = Set<String>()
    @Published var isDeletingAll = false

    func load() async {
        await restoreSession()
        do {
            let data = try await request(path: "", method: "GET", auth: false)
            let envelope = try JSONDecoder().decode(FeedEnvelope.self, from: data)
            posts = envelope.items
        } catch { self.error = error.localizedDescription }
    }
    private struct FeedEnvelope: Decodable { let items: [VerifiedPost] }
    private struct Message: Decodable { let message: String?; let error: String?; let detail: String? }

    private func request(path: String, method: String, body: [String: Any]? = nil, auth: Bool = true) async throws -> Data {
        let bodyData = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        guard var req = FilzaLicense.makeClientRequest(path: base + path, method: method, body: bodyData) else {
            throw NSError(domain: "VerifiedSellers", code: 1, userInfo: [NSLocalizedDescriptionKey: "É necessária uma chave de app ativa para acessar esta área."])
        }
        if auth, let token = session?.token ?? LicenseCredentialStore.string(for: tokenAccount) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(token, forHTTPHeaderField: "X-Verified-Seller-Token")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let decoded = try? JSONDecoder().decode(Message.self, from: data)
            throw NSError(domain: "VerifiedSellers", code: status, userInfo: [NSLocalizedDescriptionKey: decoded?.detail ?? decoded?.message ?? decoded?.error ?? "Falha na API (HTTP \(status))."])
        }
        return data
    }
    private func restoreSession() async {
        guard let token = LicenseCredentialStore.string(for: tokenAccount) else { return }
        do {
            let data = try await request(path: "/auth/me", method: "GET")
            let response = try JSONDecoder().decode(LoginEnvelope.self, from: data)
            session = response.session(token: token)
        } catch {
            if (error as NSError).code == 401 { LicenseCredentialStore.deleteKeychainOnly(tokenAccount); session = nil }
            else { session = nil }
        }
    }
    private struct LoginEnvelope: Decodable {
        let token: String?
        let expiresAt: String?
        let seller: SellerSession.Seller
        let needsDisplayName: Bool?
        func session(token fallback: String? = nil) -> SellerSession { .init(token: token ?? fallback ?? "", seller: seller, needsDisplayName: needsDisplayName ?? (seller.displayName?.isEmpty ?? true)) }
    }
    func login(username: String, password: String) async -> String? {
        busy = true; defer { busy = false }
        do {
            let data = try await request(path: "/auth/login", method: "POST", body: ["username": username, "password": password], auth: false)
            let result = try JSONDecoder().decode(LoginEnvelope.self, from: data)
            guard let token = result.token, !token.isEmpty else { throw NSError(domain: "VerifiedSellers", code: 2, userInfo: [NSLocalizedDescriptionKey: "Resposta de login sem token."]) }
            LicenseCredentialStore.saveKeychainOnly(token, for: tokenAccount)
            let meData = try await request(path: "/auth/me", method: "GET")
            let me = try JSONDecoder().decode(LoginEnvelope.self, from: meData)
            session = me.session(token: token)
            return nil
        } catch { LicenseCredentialStore.deleteKeychainOnly(tokenAccount); session = nil; return error.localizedDescription }
    }
    func setDisplayName(_ name: String) async -> String? {
        guard let active = session, !active.token.isEmpty else { return "Entre com uma conta de revendedor criada pelo administrador antes de escolher o nome público." }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 32, !clean.contains("<"), !clean.contains(">") else { return "Escolha um nome público válido (até 32 caracteres)." }
        do {
            let data = try await request(path: "/profile", method: "POST", body: ["displayName": clean])
            if let updated = try? JSONDecoder().decode(LoginEnvelope.self, from: data), let token = session?.token { session = updated.session(token: token) }
            else { session = .init(token: active.token, seller: .init(id: active.seller.id, displayName: clean, tier: active.seller.tier), needsDisplayName: false) }
            return nil
        } catch { return error.localizedDescription }
    }
    func publish(title: String, description: String, youtube: String) async -> String? {
        guard !isPublishing else { return "Sua publicação já está sendo enviada. Aguarde a resposta antes de tentar novamente." }
        isPublishing = true
        defer { isPublishing = false }
        error = nil
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines), d = description.trimmingCharacters(in: .whitespacesAndNewlines), y = youtube.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 100, d.count <= 1000, !t.contains("<"), !t.contains(">"), !d.contains("<"), !d.contains(">"), let url = URL(string: y), ["youtube.com", "www.youtube.com", "youtu.be", "m.youtube.com"].contains(url.host?.lowercased() ?? ""), url.scheme == "https" else { error = "Informe título/descrição sem HTML e um link HTTPS válido do YouTube."; return error }
        do { _ = try await request(path: "/posts", method: "POST", body: ["title": t, "description": d, "youtubeUrl": y]); await refreshFeed(); return nil } catch { self.error = error.localizedDescription; return error.localizedDescription }
    }
    func loadMine() async {
        guard session != nil, !isLoadingMine else { return }
        isLoadingMine = true; defer { isLoadingMine = false }
        do {
            let data = try await request(path: "/posts/mine", method: "GET")
            myPosts = try JSONDecoder().decode(FeedEnvelope.self, from: data).items
        } catch { self.error = error.localizedDescription }
    }
    func deletePost(_ post: VerifiedPost) async -> Bool {
        guard deletingIDs.insert(post.id).inserted else { return false }
        defer { deletingIDs.remove(post.id) }
        do { _ = try await request(path: "/posts/\(post.id)", method: "DELETE"); await loadMine(); await refreshFeed(); return true }
        catch { self.error = error.localizedDescription; await loadMine(); await refreshFeed(); return false }
    }
    func deleteAll() async -> Bool {
        guard !isDeletingAll, !myPosts.isEmpty else { return false }
        isDeletingAll = true; defer { isDeletingAll = false }
        do { _ = try await request(path: "/posts/mine", method: "DELETE"); myPosts = []; await refreshFeed(); return true }
        catch { self.error = error.localizedDescription; await loadMine(); return false }
    }
    func deleteSelected(_ ids: Set<String>) async -> Bool {
        guard !ids.isEmpty, !isDeletingAll else { return false }
        isDeletingAll = true; defer { isDeletingAll = false }
        do {
            for id in ids { _ = try await request(path: "/posts/\(id)", method: "DELETE") }
            await loadMine(); await refreshFeed(); return true
        } catch { self.error = error.localizedDescription; await loadMine(); await refreshFeed(); return false }
    }
    func toggleLike(_ post: VerifiedPost) async {
        do { _ = try await request(path: "/posts/\(post.id)/like", method: post.likedByMe ? "DELETE" : "POST"); if let i = posts.firstIndex(where: { $0.id == post.id }) { posts[i].likedByMe.toggle(); posts[i].likes = max(0, posts[i].likes + (posts[i].likedByMe ? 1 : -1)) } }
        catch { self.error = error.localizedDescription }
    }
    func refreshFeed() async { do { let data = try await request(path: "", method: "GET", auth: false); posts = try JSONDecoder().decode(FeedEnvelope.self, from: data).items } catch { self.error = error.localizedDescription } }
    func logout() async {
        do { _ = try await request(path: "/auth/logout", method: "POST") } catch { /* Still clear local credentials on explicit logout. */ }
        LicenseCredentialStore.deleteKeychainOnly(tokenAccount); session = nil
    }
}

struct VerifiedSellersView: View {
    @StateObject private var model = VerifiedSellersModel()
    @State private var showLogin = false
    @State private var showComposer = false
    @State private var showName = false
    @State private var showMine = false
    @State private var selectedPostIDs = Set<String>()
    @State private var postPendingDelete: VerifiedPost?
    @State private var confirmDeleteSelected = false
    @State private var confirmDeleteAll = false
    private let whatsapp = WePlayersUSLinks.whatsappChannelURL
    var body: some View {
        ZStack {
            AnimatedHyperBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack { VStack(alignment: .leading, spacing: 4) { Text("VERIFICADOS").font(.system(size: 10, weight: .black, design: .monospaced)).tracking(1.2).foregroundStyle(AppTheme.cyberBlue); Text("Revendedores").font(.system(size: 27, weight: .black, design: .rounded)).foregroundStyle(.white) }; Spacer(); if let session = model.session { HStack(spacing: 10) { Button { showMine = true; Task { await model.loadMine() } } label: { Image(systemName: "rectangle.stack.person.crop").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 42, height: 42).background(Color.white.opacity(0.12), in: Circle()) }.accessibilityLabel("Meus posts"); Button { if session.needsDisplayName { showName = true } else { showComposer = true } } label: { Image(systemName: "plus").font(.system(size: 16, weight: .black)).foregroundStyle(.white).frame(width: 44, height: 44).background(AppTheme.cyberBlue, in: Circle()) }.accessibilityLabel(session.needsDisplayName ? "Escolher nome público" : "Criar publicação") } } else { Button { showLogin = true } label: { Label("Entrar", systemImage: "person.crop.circle.badge.key.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 13).frame(height: 42).background(AppTheme.cyberBlue, in: Capsule()) }.accessibilityLabel("Entrar com conta de revendedor") } }
                    Text("Conteúdo publicado por revendedores com perfil verificado.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                    Link(destination: whatsapp) { Label("Quero me tornar verificado", systemImage: "checkmark.seal.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 46).background(Color.blue.opacity(0.75), in: RoundedRectangle(cornerRadius: 14)) }
                    if let session = model.session { HStack { Text(session.seller.displayName ?? "Sessão ativa").foregroundStyle(.white); Spacer(); Button("Sair") { Task { await model.logout() } }.foregroundStyle(.orange) }.font(.system(size: 12, weight: .semibold)) }
                    if model.posts.isEmpty { Text("Nenhuma publicação por enquanto.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity).padding(30).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18)) }
                    ForEach(model.posts) { post in postCard(post) }
                }.padding(18)
            }.refreshable { await model.refreshFeed() }
        }
        .task { await model.load(); if model.session?.needsDisplayName == true { showName = true } }
        .sheet(isPresented: $showLogin) { loginSheet }
        .sheet(isPresented: $showName) { nameSheet }
        .sheet(isPresented: $showComposer) { composerSheet }
        .sheet(isPresented: $showMine) { myPostsSheet }
        .alert("Verificados", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("OK", role: .cancel) { model.error = nil } } message: { Text(model.error ?? "") }
        .preferredColorScheme(.dark)
    }
    private func postCard(_ post: VerifiedPost) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) { Text(post.displayName).font(.system(size: 14, weight: .bold)).foregroundStyle(.white); if let username = post.username, !username.isEmpty { Text("@\(username.hasPrefix("@") ? String(username.dropFirst()) : username)").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.62)) }; VerificationBadge(tier: post.tier); Spacer(minLength: 0) }
            Text(post.title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            if let description = post.description, !description.isEmpty { Text(description).font(.system(size: 13)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true) }
            if let image = post.thumbnail { AsyncImage(url: image) { phase in if let img = phase.image { img.resizable().scaledToFill() } else { Color.black.opacity(0.4) } }.frame(height: 190).clipped().overlay(alignment: .center) { Image(systemName: "play.circle.fill").font(.system(size: 48)).foregroundStyle(.white) }.clipShape(RoundedRectangle(cornerRadius: 13)).onTapGesture { if let url = post.videoURL { UIApplication.shared.open(url) } } }
            HStack { Button { Task { await model.toggleLike(post) } } label: { Label("\(post.likes)", systemImage: post.likedByMe ? "heart.fill" : "heart").foregroundStyle(post.likedByMe ? .pink : .white.opacity(0.75)) }; Spacer(); if let url = post.videoURL { Button { UIApplication.shared.open(url) } label: { Label("Assistir no YouTube", systemImage: "arrow.up.right.square").foregroundStyle(AppTheme.cyberBlue) } } }.font(.system(size: 12, weight: .semibold))
        }.padding(15).background(LinearGradient(colors: [Color.white.opacity(0.105), Color.blue.opacity(0.055)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.goldTone.opacity(0.42), lineWidth: 1))
    }
    private func verifiedTierColor(_ tier: String) -> Color {
        let normalized = tier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["premium", "gold", "vip", "premium_gold"].contains(normalized) ? Color(red: 0.98, green: 0.70, blue: 0.20) : AppTheme.cyberBlue
    }
    private var loginSheet: some View { SellerLoginForm { user, pass in let failure = await model.login(username: user, password: pass); if failure == nil { showLogin = false; if model.session?.needsDisplayName == true { showName = true } else { showComposer = true } }; return failure } }
    private var nameSheet: some View { SingleTextForm(title: "Escolha seu nome público", placeholder: "Nome público", actionTitle: "Salvar nome") { value in let failure = await model.setDisplayName(value); if failure == nil { showName = false }; return failure } }
    private var composerSheet: some View { PostComposer { title, desc, url in
        return await model.publish(title: title, description: desc, youtube: url)
    } }
    private var myPostsSheet: some View {
        NavigationStack {
            List {
                if model.myPosts.isEmpty { Text(model.isLoadingMine ? "Carregando…" : "Você ainda não tem publicações.").foregroundStyle(.secondary) }
                ForEach(model.myPosts) { post in
                    HStack { Button { if selectedPostIDs.contains(post.id) { selectedPostIDs.remove(post.id) } else { selectedPostIDs.insert(post.id) } } label: { Image(systemName: selectedPostIDs.contains(post.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(selectedPostIDs.contains(post.id) ? AppTheme.cyberBlue : .secondary) }.buttonStyle(.plain).accessibilityLabel(selectedPostIDs.contains(post.id) ? "Desmarcar publicação" : "Selecionar publicação"); VStack(alignment: .leading, spacing: 4) { Text(post.title).fontWeight(.semibold); Text(post.createdAt ?? "").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button(role: .destructive) { postPendingDelete = post } label: { if model.deletingIDs.contains(post.id) { ProgressView() } else { Image(systemName: "trash") } }.disabled(model.deletingIDs.contains(post.id)).accessibilityLabel("Apagar publicação") }
                }
            }
            .navigationTitle("Meus posts")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { showMine = false } }
                ToolbarItem(placement: .automatic) { Button("Apagar (\(selectedPostIDs.count))", role: .destructive) { confirmDeleteSelected = true }.disabled(selectedPostIDs.isEmpty || model.isDeletingAll) }
                ToolbarItem(placement: .confirmationAction) { Button(role: .destructive) { confirmDeleteAll = true } label: { if model.isDeletingAll { ProgressView() } else { Text("Apagar todos") } }.disabled(model.myPosts.isEmpty || model.isDeletingAll) }
            }
            .confirmationDialog("Apagar esta publicação?", isPresented: Binding(get: { postPendingDelete != nil }, set: { if !$0 { postPendingDelete = nil } }), titleVisibility: .visible) {
                Button("Apagar publicação", role: .destructive) { if let post = postPendingDelete { Task { if await model.deletePost(post) { selectedPostIDs.remove(post.id) } }; postPendingDelete = nil } }
                Button("Cancelar", role: .cancel) { postPendingDelete = nil }
            }
            .confirmationDialog("Apagar as publicações selecionadas?", isPresented: $confirmDeleteSelected, titleVisibility: .visible) {
                Button("Apagar seleção", role: .destructive) { let ids = selectedPostIDs; Task { if await model.deleteSelected(ids) { selectedPostIDs.subtract(ids) } } }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Somente os posts da sua conta de revendedor serão removidos.") }
            .confirmationDialog("Apagar todos os seus posts?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Apagar todos", role: .destructive) { Task { if await model.deleteAll() { selectedPostIDs.removeAll() } } }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Esta ação remove todas as suas publicações de revendedor e não pode ser desfeita.") }
            .task { if model.myPosts.isEmpty { await model.loadMine() } }
        }
    }
}

private extension Color { static let goldTone = Color(red: 0.96, green: 0.70, blue: 0.17) }

private struct SellerLoginForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""; @State private var password = ""
    @State private var busy = false
    @State private var errorMessage: String?
    let action: (String, String) async -> String?
    var body: some View { NavigationStack { Form { Section("Conta de revendedor") { TextField("Usuário", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled(); SecureField("Senha", text: $password) }; if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }; Button(busy ? "Entrando…" : "Entrar") { Task { busy = true; errorMessage = await action(username, password); busy = false } }.disabled(username.isEmpty || password.isEmpty || busy) }.navigationTitle("Verificados").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } } }.presentationDetents([.medium]) }
}
private struct SingleTextForm: View {
    @Environment(\.dismiss) private var dismiss
    let title: String; let placeholder: String; let actionTitle: String; let action: (String) async -> String?
    @State private var value = ""
    @State private var busy = false
    @State private var errorMessage: String?
    var body: some View { NavigationStack { Form { Section { TextField(placeholder, text: $value).textInputAutocapitalization(.words).autocorrectionDisabled().onChange(of: value) { value = String($0.filter { !$0.isNewline && $0 != "<" && $0 != ">" }.prefix(32)) } }; if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }; Button(busy ? "Salvando…" : actionTitle) { Task { busy = true; errorMessage = await action(value); busy = false } }.disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy) }.navigationTitle(title).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }.presentationDetents([.medium]) } }
}
private struct PostComposer: View {
    @Environment(\.dismiss) private var dismiss
    let action: (String, String, String) async -> String?
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var title = ""; @State private var description = ""; @State private var url = ""
    var body: some View { NavigationStack { Form { Section("Publicação") { TextField("Título", text: $title).onChange(of: title) { title = String($0.filter { $0 != "<" && $0 != ">" }.prefix(100)) }; TextField("Descrição", text: $description, axis: .vertical).lineLimit(3...6).onChange(of: description) { description = String($0.filter { $0 != "<" && $0 != ">" }.prefix(1000)) }; TextField("Link HTTPS do YouTube", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled() }; Button { Task { guard !isSending else { return }; isSending = true; errorMessage = nil; errorMessage = await action(title, description, url); if errorMessage == nil { dismiss() }; isSending = false } } label: { if isSending { HStack { ProgressView(); Text("Publicando…") } } else { Text("Publicar") } }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || url.isEmpty || isSending); if let errorMessage { Text(errorMessage).foregroundStyle(.red) } }.navigationTitle("Nova publicação").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(isSending) } }.presentationDetents([.large]) } }
}
