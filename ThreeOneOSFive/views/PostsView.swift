import SwiftUI
import AVKit
import UIKit

private struct PostFeedResponse: Decodable {
    let items: [FeedPost]
}

private struct PostCategoriesResponse: Decodable {
    let items: [PostCategory]
}

struct PostCategory: Identifiable, Decodable, Equatable {
    let name: String
    let count: Int
    var id: String { name }
}

private struct PostCommentsResponse: Decodable {
    let items: [FeedComment]
}

private struct PostActionResponse: Decodable {
    let ok: Bool
    let liked: Bool?
    let views: Int?
    let shares: Int?
}

struct FeedPost: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
    let caption: String
    let mediaType: String
    let mediaUrl: String
    var likes: Int
    var comments: Int
    var views: Int
    var shares: Int
    var likedByMe: Bool
    let createdAt: String
    let category: String?

    enum CodingKeys: String, CodingKey {
        case id, title, caption, likes, comments, views, shares, category
        case mediaType = "mediaType"
        case mediaUrl = "mediaUrl"
        case likedByMe = "likedByMe"
        case createdAt = "createdAt"
    }

    var displayCaption: String {
        PostCaptionLinks.textWithoutLinks(caption)
    }

    var actionURL: URL? {
        PostCaptionLinks.firstURL(in: caption)
    }

    var actionTitle: String {
        guard let actionURL else { return "ABRIR LINK" }
        let target = ((actionURL.host ?? "") + actionURL.path).lowercased()
        return ["produto", "product", "shop", "store", "loja"].contains { target.contains($0) }
            ? "ACESSAR PRODUTO"
            : "ABRIR LINK"
    }
}

private enum PostCaptionLinks {
    private static let detector = try? NSRegularExpression(
        pattern: #"(?i)(?:https?://|www\.)[^\s<>()]+"#
    )
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,!?;:]}\"")

    static func matches(in text: String) -> [NSTextCheckingResult] {
        guard let detector else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func firstURL(in text: String) -> URL? {
        let nsText = text as NSString
        for match in matches(in: text) {
            let raw = nsText.substring(with: match.range)
                .trimmingCharacters(in: trailingPunctuation)
            let normalized = raw.lowercased().hasPrefix("www.") ? "https://\(raw)" : raw
            guard let components = URLComponents(string: normalized),
                  let scheme = components.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  let host = components.host, !host.isEmpty else { continue }
            return components.url
        }
        return nil
    }

    static func textWithoutLinks(_ text: String) -> String {
        let mutable = NSMutableString(string: text)
        for match in matches(in: text).reversed() {
            mutable.replaceCharacters(in: match.range, with: "")
        }
        return (mutable as String)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct FeedComment: Identifiable, Decodable {
    let id: String
    let author: String
    let body: String
    let createdAt: String
}

@MainActor
final class PostFeedStore: ObservableObject {
    @Published private(set) var posts: [FeedPost] = []
    @Published private(set) var categories: [PostCategory] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    private var likeRequests = Set<String>()
    private var refreshToken = 0

    func refresh(category: String? = nil) async {
        refreshToken += 1
        let token = refreshToken
        isLoading = true
        defer { if token == refreshToken { isLoading = false } }
        do {
            var path = "/posts?limit=20&offset=0"
            if let category, !category.isEmpty {
                let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#?/%"))
                let escaped = category.addingPercentEncoding(withAllowedCharacters: allowed) ?? category
                path += "&category=\(escaped)"
            }
            let response: PostFeedResponse = try await request(path)
            let categoryResponse: PostCategoriesResponse? = try? await request("/posts/categories")
            guard token == refreshToken else { return }
            posts = response.items
            if let categoryResponse { categories = categoryResponse.items }
            errorMessage = nil
        } catch {
            guard token == refreshToken else { return }
            errorMessage = error.localizedDescription
        }
    }

    func toggleLike(postID: String) async {
        guard likeRequests.insert(postID).inserted,
              let index = posts.firstIndex(where: { $0.id == postID }) else { return }
        defer { likeRequests.remove(postID) }

        let wasLiked = posts[index].likedByMe
        let newLikedState = !wasLiked
        posts[index].likedByMe = newLikedState
        posts[index].likes = max(0, posts[index].likes + (newLikedState ? 1 : -1))

        do {
            let result: PostActionResponse = try await request(
                "/posts/\(postID)/like",
                method: newLikedState ? "POST" : "DELETE"
            )
            if let currentIndex = posts.firstIndex(where: { $0.id == postID }),
               let serverLikedState = result.liked,
               serverLikedState != posts[currentIndex].likedByMe {
                posts[currentIndex].likedByMe = serverLikedState
                posts[currentIndex].likes = max(0, posts[currentIndex].likes + (serverLikedState ? 1 : -1))
            }
        } catch {
            if let currentIndex = posts.firstIndex(where: { $0.id == postID }) {
                posts[currentIndex].likedByMe = wasLiked
                posts[currentIndex].likes = max(0, posts[currentIndex].likes + (wasLiked ? 1 : -1))
            }
            errorMessage = error.localizedDescription
        }
    }

    func loadComments(for post: FeedPost) async throws -> [FeedComment] {
        let response: PostCommentsResponse = try await request("/posts/\(post.id)/comments")
        return response.items
    }

    func addComment(_ text: String, to post: FeedPost) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["body": text], options: [])
        let _: PostActionResponse = try await request("/posts/\(post.id)/comments", method: "POST", body: body)
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index].comments += 1 }
    }

    func record(_ event: String, for post: FeedPost) async {
        guard ["view", "share"].contains(event) else { return }
        do {
            let result: PostActionResponse = try await request("/posts/\(post.id)/\(event)", method: "POST")
            if let index = posts.firstIndex(where: { $0.id == post.id }) {
                if event == "view" { posts[index].views = result.views ?? (posts[index].views + 1) }
                if event == "share" { posts[index].shares = result.shares ?? (posts[index].shares + 1) }
            }
        } catch { /* métricas são secundárias; não interrompem o feed */ }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        guard let request = FilzaLicense.makeClientRequest(path: path, method: method, body: body) else {
            throw PostFeedError.missingKey
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PostFeedError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw PostFeedError.server(detail ?? "HTTP \(http.statusCode)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

private enum PostFeedError: LocalizedError {
    case missingKey
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Ative uma chave válida para acessar as postagens."
        case .invalidResponse: return "Resposta inválida do servidor de postagens."
        case .server(let detail): return detail
        }
    }
}

struct PostsView: View {
    @StateObject private var store = PostFeedStore()
    @State private var commentsPost: FeedPost?
    @State private var viewedIDs = Set<String>()
    @State private var selectedCategory: String?

    var body: some View {
        GeometryReader { geometry in
            NavigationStack {
                VStack(spacing: 0) {
                    categoryPicker
                    ScrollView {
                    LazyVStack(spacing: 12) {
                        if store.isLoading && store.posts.isEmpty {
                            ProgressView("Carregando postagens…")
                                .padding(.top, 80)
                        }
                        if let errorMessage = store.errorMessage, store.posts.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "play.rectangle.on.rectangle")
                                    .font(.system(size: 36))
                                    .foregroundStyle(.secondary)
                                Text(errorMessage).font(.subheadline.weight(.semibold))
                                Text("As postagens são publicadas pelo administrador.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        }
                        if !store.isLoading && store.posts.isEmpty && store.errorMessage == nil {
                            VStack(spacing: 9) {
                                Image(systemName: "square.stack.3d.up").font(.system(size: 32)).foregroundStyle(.secondary)
                                Text("Nenhuma postagem nesta categoria.").font(.subheadline.weight(.semibold))
                                Text("Novidades publicadas pelo administrador aparecerão aqui.").font(.caption).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 56)
                        }
                        ForEach(store.posts) { post in
                            PostCardView(
                                post: post,
                                mediaHeight: min(330, max(205, geometry.size.height * 0.37)),
                                onLike: { Task { await store.toggleLike(postID: post.id) } },
                                onComments: { commentsPost = post },
                                onShare: { Task { await store.record("share", for: post) } },
                                onAppear: {
                                    guard viewedIDs.insert(post.id).inserted else { return }
                                    Task { await store.record("view", for: post) }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    }
                    .scrollIndicators(.visible)
                    .background(AppTheme.pageBackground.ignoresSafeArea())
                }
                .background(AppTheme.pageBackground.ignoresSafeArea())
                .navigationTitle("Postagens")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { Task { await store.refresh(category: selectedCategory) } } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Atualizar postagens")
                    }
                }
                .task(id: selectedCategory ?? "__all__") { await store.refresh(category: selectedCategory) }
                .refreshable { await store.refresh(category: selectedCategory) }
                .sheet(item: $commentsPost) { post in
                    PostCommentsView(post: post, store: store)
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                categoryButton("Todas", count: nil, selected: selectedCategory == nil) { selectedCategory = nil }
                ForEach(store.categories) { item in
                    categoryButton(item.name, count: item.count, selected: selectedCategory == item.name) {
                        selectedCategory = item.name
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(AppTheme.pageBackground)
    }

    private func categoryButton(_ title: String, count: Int?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).lineLimit(1)
                if let count { Text("\(count)").foregroundStyle(selected ? .black.opacity(0.65) : .white.opacity(0.48)) }
            }
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(selected ? .black : .white.opacity(0.76))
            .padding(.horizontal, 11)
            .frame(height: 31)
            .background(selected ? AppTheme.gboxGreen : AppTheme.consoleBackground, in: Capsule())
            .overlay(Capsule().stroke(selected ? AppTheme.gboxGreen : .white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct PostCardView: View {
    let post: FeedPost
    let mediaHeight: CGFloat
    let onLike: () -> Void
    let onComments: () -> Void
    let onShare: () -> Void
    let onAppear: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLikeBurst = false
    @State private var shareImage: UIImage?
    @State private var shareItems: [Any] = []
    @State private var isPreparingShare = false
    @State private var isSharePresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(post.title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                AuthenticatedPostMediaView(
                    post: post,
                    height: mediaHeight,
                    onImageLoaded: { shareImage = $0 },
                    onDoubleTapLike: performLike
                )
                if showLikeBurst {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 76, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .pink.opacity(0.85), radius: 18)
                        .scaleEffect(showLikeBurst ? 1 : 0.35)
                        .opacity(showLikeBurst ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
            .onAppear(perform: onAppear)

            if !post.displayCaption.isEmpty {
                Text(post.displayCaption)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let actionURL = post.actionURL {
                Button { openURL(actionURL) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right.square.fill")
                        Text(post.actionTitle)
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .tracking(0.6)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .black))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(AppTheme.gboxGreen.opacity(0.20), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.gboxGreen.opacity(0.42), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre o link que o administrador incluiu na legenda")
            }

            HStack(spacing: 0) {
                Button(action: performLike) {
                    Label {
                        Text("\(post.likes)").contentTransition(.numericText())
                    } icon: {
                        Image(systemName: post.likedByMe ? "heart.fill" : "heart")
                            .foregroundStyle(post.likedByMe ? .pink : .white)
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 64, minHeight: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.likedByMe ? "Descurtir postagem" : "Curtir postagem")

                Button(action: onComments) {
                    Label("\(post.comments)", systemImage: "bubble.right")
                        .foregroundStyle(.white)
                        .frame(minWidth: 64, minHeight: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ver comentários")

                Label("\(post.views)", systemImage: "play.fill")
                    .foregroundStyle(.white.opacity(0.74))
                    .frame(minWidth: 60, minHeight: 42)
                    .accessibilityLabel("\(post.views) visualizações")

                Spacer(minLength: 4)

                Button(action: prepareShare) {
                    HStack(spacing: 6) {
                        if isPreparingShare {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                        }
                        Text("\(post.shares)")
                            .contentTransition(.numericText())
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 58, minHeight: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isPreparingShare)
                .accessibilityLabel("Compartilhar postagem")
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 4)
        }
        .padding(11)
        .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(AppTheme.gboxGreen.opacity(0.22), lineWidth: 1))
        .sheet(isPresented: $isSharePresented, onDismiss: { shareItems = [] }) {
            PostShareActivitySheet(items: shareItems) { completed in
                if completed { onShare() }
            }
            .ignoresSafeArea()
        }
    }

    private func performLike() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !post.likedByMe {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.30, dampingFraction: 0.55)) {
                showLikeBurst = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
                withAnimation(.easeOut(duration: 0.22)) { showLikeBurst = false }
            }
        }
        onLike()
    }

    private func prepareShare() {
        guard !isPreparingShare else { return }
        isPreparingShare = true
        Task { @MainActor in
            var image = shareImage
            if post.mediaType == "image", image == nil,
               let request = FilzaLicense.makeClientRequest(path: "/posts/\(post.id)/media") {
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    if (response as? HTTPURLResponse)?.statusCode == 200 {
                        image = UIImage(data: data)
                        shareImage = image
                    }
                } catch { /* texto continua compartilhável mesmo se a imagem não carregar */ }
            }

            let messageParts = [post.title, post.displayCaption, post.actionURL?.absoluteString]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let message = messageParts.joined(separator: "\n\n")
            if let image {
                shareItems = [image, message]
            } else if let mediaURL = URL(string: post.mediaUrl) {
                shareItems = [message, mediaURL]
            } else {
                shareItems = [message]
            }
            isPreparingShare = false
            isSharePresented = true
        }
    }
}

private struct AuthenticatedPostMediaView: View {
    let post: FeedPost
    let height: CGFloat
    let onImageLoaded: (UIImage) -> Void
    let onDoubleTapLike: () -> Void

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if post.mediaType == "video" {
                if let player {
                    VideoPlayer(player: player)
                        .onAppear { player.play() }
                        .onDisappear { player.pause() }
                } else if failed {
                    mediaFailure
                } else {
                    ProgressView("Carregando vídeo…")
                        .tint(.white)
                        .task { await loadVideo() }
                }
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black)
            } else if failed {
                mediaFailure
            } else {
                ProgressView("Carregando imagem…")
                    .tint(.white)
                    .task { await loadImage() }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(.black)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onDoubleTapLike)
        .accessibilityElement(children: .contain)
    }

    private var mediaFailure: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
            Text("Mídia indisponível")
        }
        .foregroundStyle(.white)
    }

    @MainActor
    private func loadVideo() async {
        guard let url = URL(string: post.mediaUrl),
              let authorized = FilzaLicense.makeClientRequest(path: "/posts/\(post.id)/media") else {
            failed = true
            return
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": authorized.allHTTPHeaderFields ?? [:]])
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
    }

    @MainActor
    private func loadImage() async {
        guard let request = FilzaLicense.makeClientRequest(path: "/posts/\(post.id)/media") else {
            failed = true
            return
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let loaded = UIImage(data: data) else { failed = true; return }
            image = loaded
            onImageLoaded(loaded)
        } catch { failed = true }
    }
}

private struct PostShareActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    let onComplete: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            DispatchQueue.main.async { onComplete(completed) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct PostCommentsView: View {
    let post: FeedPost
    @ObservedObject var store: PostFeedStore
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [FeedComment] = []
    @State private var draft = ""
    @State private var isLoading = true
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading {
                    ProgressView("Carregando comentários…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "bubble.left").font(.system(size: 30)).foregroundStyle(.secondary)
                        Text("Sem comentários").font(.headline)
                        Text("Seja a primeira pessoa a comentar.").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(comments) { comment in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(comment.author).font(.caption.weight(.bold))
                                Spacer()
                                Text(comment.createdAt)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(comment.body).font(.body)
                        }
                        .padding(.vertical, 3)
                    }
                    .listStyle(.plain)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                        .padding(.bottom, 4)
                }
                HStack(spacing: 10) {
                    TextField("Escreva um comentário…", text: $draft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending { ProgressView() } else { Image(systemName: "paperplane.fill") }
                    }
                    .accessibilityLabel("Enviar comentário")
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                }
                .padding()
            }
            .navigationTitle("Comentários (\(post.comments))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Fechar") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do { comments = try await store.loadComments(for: post) }
        catch { errorMessage = error.localizedDescription }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await store.addComment(text, to: post)
            draft = ""
            comments = try await store.loadComments(for: post)
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
