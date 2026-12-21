import SwiftUI
import PhotosUI
import UIKit

private struct ReferenceFeedResponse: Decodable {
    let items: [CommunityReference]
}

private struct ReferenceCommentsResponse: Decodable {
    let items: [ReferenceComment]
}

private struct ReferenceActionResponse: Decodable {
    let ok: Bool?
    let liked: Bool?
}

struct VerifiedReferenceAuthor: Decodable, Equatable {
    let displayName: String?
    let username: String?
    let tier: String?
}

struct CommunityReference: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
    let description: String
    let category: String
    let mediaUrl: String
    var likes: Int
    var comments: Int
    var likedByMe: Bool
    let createdAt: String
    let score: Int?
    let author: VerifiedReferenceAuthor?
    let canDelete: Bool?
}

private struct ReferenceComment: Identifiable, Decodable {
    let id: String
    let author: String
    let body: String
    let createdAt: String
}

private enum ReferenceCategory: String, CaseIterable, Identifiable {
    case all = "Todas"
    case hud = "HUD"
    case sensitivity = "Sensibilidade"
    case textures = "Texturas"
    case skins = "Skins"
    case gameplay = "Jogabilidade"
    case other = "Outros"

    var id: String { rawValue }
    var apiValue: String? { self == .all ? nil : rawValue }
}

private enum ReferenceSort: String, CaseIterable, Identifiable {
    case top = "Destaques"
    case recent = "Recentes"
    var id: String { rawValue }
    var apiValue: String { self == .top ? "top" : "recent" }
}

@MainActor
private final class ReferencesStore: ObservableObject {
    @Published private(set) var items: [CommunityReference] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    private var likeRequests = Set<String>()
    private let readOnly: Bool

    init(readOnly: Bool = false) { self.readOnly = readOnly }

    func refresh(sort: ReferenceSort, category: ReferenceCategory) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let effectiveSort: ReferenceSort = category == .all ? .recent : sort
            var query = "sort=\(effectiveSort.apiValue)&limit=20&offset=0"
            if let apiCategory = category.apiValue { query += "&category=\(apiCategory.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiCategory)" }
            let result: ReferenceFeedResponse = try await request("/references?\(query)")
            items = category == .all ? result.items.sorted { $0.createdAt > $1.createdAt } : result.items
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleLike(id: String) async {
        guard likeRequests.insert(id).inserted,
              let index = items.firstIndex(where: { $0.id == id }) else { return }
        defer { likeRequests.remove(id) }
        let prior = items[index].likedByMe
        items[index].likedByMe.toggle()
        items[index].likes = max(0, items[index].likes + (prior ? -1 : 1))
        do {
            let result: ReferenceActionResponse = try await request("/references/\(id)/like", method: prior ? "DELETE" : "POST")
            if let serverLiked = result.liked,
               let current = items.firstIndex(where: { $0.id == id }),
               items[current].likedByMe != serverLiked {
                items[current].likedByMe = serverLiked
                items[current].likes = max(0, items[current].likes + (serverLiked ? 1 : -1))
            }
        } catch {
            if let current = items.firstIndex(where: { $0.id == id }) {
                items[current].likedByMe = prior
                items[current].likes = max(0, items[current].likes + (prior ? 1 : -1))
            }
            errorMessage = error.localizedDescription
        }
    }

    func comments(for item: CommunityReference) async throws -> [ReferenceComment] {
        let result: ReferenceCommentsResponse = try await request("/references/\(item.id)/comments")
        return result.items
    }

    func addComment(_ text: String, to item: CommunityReference) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["body": text], options: [])
        let _: ReferenceActionResponse = try await request("/references/\(item.id)/comments", method: "POST", body: body)
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].comments += 1 }
    }

    func delete(_ item: CommunityReference) async throws {
        guard item.canDelete == true else { throw ReferencesError.server("Você não tem permissão para apagar esta referência.") }
        guard let authorizedRequest = FilzaLicense.makeClientRequest(path: "/references/\(item.id)", method: "DELETE") else {
            throw ReferencesError.missingKey
        }
        var request = authorizedRequest
        if let token = LicenseCredentialStore.string(for: "verified-seller-token"), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(token, forHTTPHeaderField: "X-Verified-Seller-Token")
        }
        try await send(request)
        items.removeAll { $0.id == item.id }
    }

    func report(_ item: CommunityReference) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["reason": "Conteúdo inadequado"], options: [])
        let _: ReferenceActionResponse = try await request("/references/\(item.id)/report", method: "POST", body: body)
    }

    func publish(title: String, description: String, category: ReferenceCategory, imageData: Data) async throws {
        let boundary = "GBox-\(UUID().uuidString)"
        var body = Data()
        appendField("title", value: title, boundary: boundary, to: &body)
        appendField("description", value: description, boundary: boundary, to: &body)
        appendField("category", value: category.rawValue, boundary: boundary, to: &body)
        body.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"reference.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(imageData)
        body.appendUTF8("\r\n--\(boundary)--\r\n")

        guard var request = FilzaLicense.makeClientRequest(path: "/references", method: "POST", body: body) else {
            throw ReferencesError.missingKey
        }
        if let token = LicenseCredentialStore.string(for: "verified-seller-token"), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(token, forHTTPHeaderField: "X-Verified-Seller-Token")
        }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        try await send(request)
    }

    func loadImage(id: String) async throws -> UIImage {
        let request = readOnly
            ? FilzaLicense.makePublicRequest(path: "/references/\(id)/media")
            : FilzaLicense.makeClientRequest(path: "/references/\(id)/media")
        guard let request else { throw ReferencesError.missingKey }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let image = UIImage(data: data) else { throw ReferencesError.invalidResponse }
        return image
    }

    private func appendField(_ name: String, value: String, boundary: String, to data: inout Data) {
        data.appendUTF8("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        let request = readOnly
            ? FilzaLicense.makePublicRequest(path: path, method: method, body: body)
            : FilzaLicense.makeClientRequest(path: path, method: method, body: body)
        guard let request else { throw ReferencesError.missingKey }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ReferencesError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw ReferencesError.server(detail ?? "HTTP \(http.statusCode)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func send(_ request: URLRequest) async throws {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ReferencesError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw ReferencesError.server(detail ?? "HTTP \(http.statusCode)")
        }
    }
}

private enum ReferencesError: LocalizedError {
    case missingKey
    case invalidResponse
    case server(String)
    var errorDescription: String? {
        switch self {
        case .missingKey: return "Ative uma chave válida para acessar a comunidade."
        case .invalidResponse: return "Resposta inválida do servidor de Referências."
        case .server(let detail): return detail
        }
    }
}

private extension Data {
    mutating func appendUTF8(_ text: String) {
        if let data = text.data(using: .utf8) { append(data) }
    }
}

struct ReferencesView: View {
    @StateObject private var store: ReferencesStore
    private let readOnly: Bool
    @State private var category: ReferenceCategory = .all
    @State private var sort: ReferenceSort = .recent
    @State private var showComposer = false
    @State private var commentsItem: CommunityReference?
    @State private var alertMessage: String?

    init(readOnly: Bool = false) {
        self.readOnly = readOnly
        _store = StateObject(wrappedValue: ReferencesStore(readOnly: readOnly))
    }

    private var taskKey: String { "\(sort.rawValue)-\(category.rawValue)" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                categoryPicker
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if store.isLoading && store.items.isEmpty { ProgressView("Carregando referências…").padding(.top, 54) }
                        if let message = store.errorMessage, store.items.isEmpty { emptyState(message, icon: "wifi.exclamationmark") }
                        if !store.isLoading && store.items.isEmpty && store.errorMessage == nil {
                            emptyState("Ainda não há referências nesta categoria. Publique a primeira.", icon: "photo.on.rectangle.angled")
                        }
                        ForEach(store.items) { item in
                            ReferenceCard(item: item, store: store, readOnly: readOnly, onComments: { commentsItem = item }, onReport: { report(item) }, onDelete: { Task { do { try await store.delete(item) } catch { alertMessage = error.localizedDescription } } })
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.visible)
                .refreshable { await store.refresh(sort: sort, category: category) }
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .navigationTitle(readOnly ? "Feedbacks" : "Referências")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !readOnly {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showComposer = true } label: { Image(systemName: "plus.circle.fill").foregroundStyle(AppTheme.gboxGreen) }
                            .accessibilityLabel("Publicar referência")
                    }
                }
            }
            .task(id: taskKey) { await store.refresh(sort: sort, category: category) }
            .sheet(isPresented: $showComposer) {
                ReferenceComposerView { title, description, selectedCategory, imageData in
                    try await store.publish(title: title, description: description, category: selectedCategory, imageData: imageData)
                    await store.refresh(sort: sort, category: category)
                }
            }
            .sheet(item: $commentsItem) { item in
                ReferenceCommentsView(item: item, store: store)
                    .presentationDetents([.medium, .large])
            }
            .alert("Comunidade", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("OK", role: .cancel) { alertMessage = nil }
            } message: { Text(alertMessage ?? "") }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("COMUNIDADE WePlayersUS")
                        .font(.system(size: 10, weight: .black, design: .monospaced)).tracking(1.2).foregroundStyle(AppTheme.gboxGreen)
                    Text(readOnly ? "Feedbacks da comunidade" : "Inspire e compartilhe")
                        .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                if !readOnly {
                    Button { showComposer = true } label: {
                        Label("Publicar", systemImage: "plus")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 13).frame(height: 38)
                            .background(AppTheme.gboxGreen, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(readOnly ? "Prévia pública. Identidade aparece apenas para revendedores verificados." : "Compartilhe prints e ideias. Clientes comuns permanecem anônimos; destaques priorizam curtidas e comentários.")
                .font(.system(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.60))
                .fixedSize(horizontal: false, vertical: true)
            Picker("Ordenar", selection: $sort) {
                ForEach(ReferenceSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ReferenceCategory.allCases) { item in
                    let selected = item == category
                    Button { withAnimation(.easeInOut(duration: 0.16)) { category = item } } label: {
                        Text(item.rawValue)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(selected ? .black : .white.opacity(0.74))
                            .padding(.horizontal, 13).frame(height: 34)
                            .background(selected ? AppTheme.gboxGreen : AppTheme.consoleBackground, in: Capsule())
                            .overlay(Capsule().stroke(selected ? AppTheme.gboxGreen : .white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 4)
    }

    private func emptyState(_ text: String, icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(AppTheme.gboxGreen.opacity(0.8))
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 30).padding(.top, 52)
    }

    private func report(_ item: CommunityReference) {
        Task {
            do { try await store.report(item); alertMessage = "Denúncia enviada. Obrigado por ajudar a manter a comunidade segura." }
            catch { alertMessage = error.localizedDescription }
        }
    }
}

private struct ReferenceCard: View {
    let item: CommunityReference
    @ObservedObject var store: ReferencesStore
    let readOnly: Bool
    let onComments: () -> Void
    let onReport: () -> Void
    let onDelete: () -> Void
    @State private var actionError: String?
    @State private var confirmDelete = false
    @State private var image: UIImage?
    @State private var showLike = false
    @State private var showShare = false
    @State private var shareItems: [Any] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(item.category.uppercased())
                    .font(.system(size: 9, weight: .black, design: .monospaced)).tracking(0.7)
                    .foregroundStyle(AppTheme.gboxGreen)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(AppTheme.gboxGreen.opacity(0.12), in: Capsule())
                Spacer()
                if !readOnly || item.canDelete == true {
                    Menu {
                        if !readOnly { Button(role: .destructive, action: onReport) { Label("Denunciar referência", systemImage: "flag") } }
                        if item.canDelete == true { Button(role: .destructive) { confirmDelete = true } label: { Label("Apagar minha referência", systemImage: "trash") } }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.65)).frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Mais opções")
                }
            }
            if let author = item.author, let displayName = author.displayName, !displayName.isEmpty {
                HStack(spacing: 6) {
                    Text(displayName).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    if let username = author.username, !username.isEmpty {
                        Text("@\(username.hasPrefix("@") ? String(username.dropFirst()) : username)")
                            .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.62))
                    }
                    Label("Verificado", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.blue).padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke(Color(red: 0.96, green: 0.70, blue: 0.17), lineWidth: 1))
                }
                .accessibilityElement(children: .combine)
            }
            Text(item.title)
                .font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.black.opacity(0.6))
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                } else {
                    ProgressView("Carregando imagem…").tint(.white).task { await loadImage() }
                }
                if showLike {
                    Image(systemName: "heart.fill").font(.system(size: 76, weight: .bold)).foregroundStyle(.white)
                        .shadow(color: .pink.opacity(0.8), radius: 17).transition(.scale.combined(with: .opacity)).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 270).clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if !readOnly { like() } }
            if !item.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(item.description).font(.system(size: 13)).foregroundStyle(.white.opacity(0.76)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if readOnly {
                    Label("\(item.likes)", systemImage: "heart")
                        .foregroundStyle(.white.opacity(0.72)).frame(minHeight: 42)
                    Label("\(item.comments)", systemImage: "bubble.right")
                        .foregroundStyle(.white.opacity(0.72)).frame(minHeight: 42)
                } else {
                    Button { like() } label: {
                        Label("\(item.likes)", systemImage: item.likedByMe ? "heart.fill" : "heart")
                            .foregroundStyle(item.likedByMe ? .pink : .white)
                            .frame(minWidth: 62, minHeight: 42).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(item.likedByMe ? "Descurtir" : "Curtir")
                    Button(action: onComments) {
                        Label("\(item.comments)", systemImage: "bubble.right")
                            .foregroundStyle(.white).frame(minWidth: 68, minHeight: 42).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Ver e adicionar comentários")
                    Spacer(minLength: 4)
                    Button(action: prepareShare) {
                        Label("Compartilhar", systemImage: "square.and.arrow.up")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.86))
                            .frame(minHeight: 42).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .padding(12)
        .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(item.author != nil ? Color(red: 0.96, green: 0.70, blue: 0.17).opacity(0.78) : AppTheme.gboxGreen.opacity(0.22), lineWidth: item.author != nil ? 1.4 : 1))
        .shadow(color: item.author != nil ? Color(red: 0.96, green: 0.70, blue: 0.17).opacity(0.10) : .clear, radius: 10, y: 3)
        .confirmationDialog("Apagar sua referência?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar referência", role: .destructive, action: onDelete)
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Esta publicação será removida permanentemente.") }
        .alert("Referências", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) { Button("OK", role: .cancel) { actionError = nil } } message: { Text(actionError ?? "") }
        .sheet(isPresented: $showShare, onDismiss: { shareItems = [] }) {
            ReferenceActivitySheet(items: shareItems).ignoresSafeArea()
        }
    }

    private func like() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !item.likedByMe {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.52)) { showLike = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) { withAnimation(.easeOut(duration: 0.2)) { showLike = false } }
        }
        Task { await store.toggleLike(id: item.id) }
    }

    private func loadImage() async {
        do { image = try await store.loadImage(id: item.id) }
        catch { /* o feed continua navegável; falha de mídia fica restrita ao card */ }
    }

    private func prepareShare() {
        let text = [item.title, item.description, URL(string: item.mediaUrl)?.absoluteString]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        if let image { shareItems = [image, text] } else { shareItems = [text] }
        showShare = true
    }
}

private struct ReferenceActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct ReferenceComposerView: View {
    @Environment(\.dismiss) private var dismiss
    let onPublish: (String, String, ReferenceCategory, Data) async throws -> Void
    @State private var title = ""
    @State private var description = ""
    @State private var category: ReferenceCategory = .hud
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var imageData: Data?
    @State private var isPublishing = false
    @State private var errorMessage: String?

    private var canPublish: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData != nil && !isPublishing
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Publicação") {
                    TextField("Título da referência", text: $title).textInputAutocapitalization(.sentences).accessibilityLabel("Título")
                    Picker("Categoria", selection: $category) {
                        ForEach(ReferenceCategory.allCases.filter { $0 != .all }) { Text($0.rawValue).tag($0) }
                    }
                    TextEditor(text: $description).frame(minHeight: 88).overlay(alignment: .topLeading) {
                        if description.isEmpty { Text("Descrição opcional…").foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    }
                }
                Section("Imagem") {
                    PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                        Label(selectedImage == nil ? "Escolher print ou imagem" : "Trocar imagem", systemImage: "photo.on.rectangle.angled")
                    }
                    if let selectedImage {
                        Image(uiImage: selectedImage).resizable().scaledToFit().frame(maxHeight: 250).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text("A imagem será reduzida e enviada como JPEG. Não publique dados pessoais.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let errorMessage { Section { Text(errorMessage).font(.footnote).foregroundStyle(.red) } }
            }
            .navigationTitle("Nova referência")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(isPublishing) }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await publish() } } label: {
                        if isPublishing { ProgressView() } else { Text("Publicar").fontWeight(.bold) }
                    }
                    .disabled(!canPublish)
                }
            }
            .onChange(of: selectedPhoto) { item in Task { await loadPhoto(item) } }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let original = UIImage(data: data) else {
                errorMessage = "Não foi possível abrir a imagem selecionada."; return
            }
            let maxSide: CGFloat = 1920
            let scale = min(1, maxSide / max(original.size.width, original.size.height))
            let size = CGSize(width: max(1, original.size.width * scale), height: max(1, original.size.height * scale))
            let renderer = UIGraphicsImageRenderer(size: size)
            let resized = renderer.image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
            guard let jpeg = resized.jpegData(compressionQuality: 0.84), jpeg.count <= 9_500_000 else {
                errorMessage = "A imagem ficou muito grande. Escolha uma imagem menor."; return
            }
            selectedImage = resized
            imageData = jpeg
            errorMessage = nil
        } catch { errorMessage = "Falha ao carregar imagem: \(error.localizedDescription)" }
    }

    private func publish() async {
        guard let imageData, canPublish else { return }
        isPublishing = true
        defer { isPublishing = false }
        do {
            try await onPublish(title.trimmingCharacters(in: .whitespacesAndNewlines), description.trimmingCharacters(in: .whitespacesAndNewlines), category, imageData)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct ReferenceCommentsView: View {
    let item: CommunityReference
    @ObservedObject var store: ReferencesStore
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [ReferenceComment] = []
    @State private var draft = ""
    @State private var isLoading = true
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading {
                    ProgressView("Carregando comentários…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    VStack(spacing: 9) {
                        Image(systemName: "bubble.left").font(.system(size: 30)).foregroundStyle(.secondary)
                        Text("Sem comentários ainda").font(.headline)
                        Text("Comece a conversa com respeito.").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(comments) { comment in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Spacer(); Text(comment.createdAt).font(.caption2).foregroundStyle(.secondary) }
                            Text(comment.body).font(.body)
                        }.padding(.vertical, 3)
                    }.listStyle(.plain)
                }
                if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.red).padding(.horizontal).padding(.bottom, 4) }
                HStack(spacing: 10) {
                    TextField("Escreva um comentário…", text: $draft, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...4)
                    Button { Task { await send() } } label: { if isSending { ProgressView() } else { Image(systemName: "paperplane.fill") } }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                        .accessibilityLabel("Enviar comentário")
                }.padding()
            }
            .navigationTitle("Comentários (\(item.comments))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Fechar") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        isLoading = true; defer { isLoading = false }
        do { comments = try await store.comments(for: item) } catch { errorMessage = error.localizedDescription }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        isSending = true; defer { isSending = false }
        do { try await store.addComment(text, to: item); draft = ""; comments = try await store.comments(for: item); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }
}
