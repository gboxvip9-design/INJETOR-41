import SwiftUI
import UIKit
@preconcurrency import UserNotifications



/// Manages the FF NORMAL/MAX patch timer cycle.
/// Uses a class (reference semantics) so closures always see current state.
final class PatchTimerCoordinator: ObservableObject {
    @Published var isActive = false
    @Published var remainingSeconds: Double = 0

    private var displayTimer: Timer?
    private var applyWorkItem: DispatchWorkItem?
    private var restoreWorkItem: DispatchWorkItem?
    private var generation: Int = 0

    func start(
        item: PatchLibraryItem,
        applyDelay: Double,
        restoreDelay: Double,
        onApply: @escaping () -> Void,
        onRestore: @escaping () -> Void,
        onFinished: @escaping () -> Void
    ) {
        // Cancel any previous cycle
        cancel()
        generation += 1
        let gen = generation

        isActive = true
        remainingSeconds = restoreDelay

        let startTime = Date()

        // Display countdown
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            let elapsed = Date().timeIntervalSince(startTime)
            self.remainingSeconds = max(0, restoreDelay - elapsed)
            if self.remainingSeconds <= 0 {
                timer.invalidate()
                self.displayTimer = nil
            }
        }

        // Apply after delay
        let applyItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == gen else { return }
            log("coordinator: APPLY firing gen=\(gen)")
            onApply()
        }
        applyWorkItem = applyItem
        DispatchQueue.main.asyncAfter(deadline: .now() + applyDelay, execute: applyItem)

        // Restore after delay
        let restoreItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == gen else { return }
            log("coordinator: RESTORE firing gen=\(gen)")
            onRestore()
        }
        restoreWorkItem = restoreItem
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay, execute: restoreItem)

        // Finished callback after restore completes
        // Give extra time for the background thread to finish
        let finishItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == gen else { return }
            log("coordinator: FINISHED gen=\(gen)")
            self.isActive = false
            self.remainingSeconds = 0
            onFinished()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay + 2.0, execute: finishItem)
    }

    func cancel() {
        generation += 1
        displayTimer?.invalidate()
        displayTimer = nil
        applyWorkItem?.cancel()
        applyWorkItem = nil
        restoreWorkItem?.cancel()
        restoreWorkItem = nil
        isActive = false
        remainingSeconds = 0
    }
}


private func chatRows(from data: Data, key: String) -> [[String: Any]]? {
    guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
    func extract(_ value: Any, depth: Int) -> [[String: Any]]? {
        guard depth <= 4 else { return nil }
        if let rows = value as? [[String: Any]] { return rows }
        guard let object = value as? [String: Any] else { return nil }
        let rowKeys = key == "conversations" ? ["conversations", "items", "results"] : [key, "items", "results"]
        for rowKey in rowKeys {
            if let rows = object[rowKey] as? [[String: Any]] { return rows }
        }
        for wrapper in ["data", "result", "payload", "response"] {
            if let nested = object[wrapper], let rows = extract(nested, depth: depth + 1) { return rows }
        }
        return nil
    }
    return extract(root, depth: 0)
}

@MainActor
private final class NavigationUnreadStore: ObservableObject {
    @Published var counts: [Int: Int] = [:]
    private var latest: [Int: Set<String>] = [:]
    private var seen: [Int: Set<String>] = [:]
    private var initializedUnreadBaselines = Set<Int>()
    private var activePage = 0
    private var licenseIsActive = false
    @Published var privateUnreadTotal = 0
    private var privateUnreadCounts = UserDefaults.standard.dictionary(forKey: "privateChat.notificationUnreadCounts.v1") as? [String: Int] ?? [:]
    private var didInitializePrivateUnreadBaseline = UserDefaults.standard.bool(forKey: "privateChat.notificationUnreadBaseline.v1")
    private var privateMessageFetches = Set<String>()
    init() {
        _ = ChatLocalHistoryPolicy.installationCutoff()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        for page in [5, 7] {
            seen[page] = Set(UserDefaults.standard.stringArray(forKey: "nav.seen.\(page)") ?? [])
            if UserDefaults.standard.bool(forKey: "nav.unreadBaseline.initialized.\(page)") {
                initializedUnreadBaselines.insert(page)
            }
        }
        Task { await pollLoop() }
    }
    func opened(_ page: Int) {
        activePage = page
        if let current = latest[page] {
            seen[page] = current
            UserDefaults.standard.set(Array(current), forKey: "nav.seen.\(page)")
        }
        counts[page] = 0
        updateAppIconBadge()
    }
    func setLicenseActive(_ active: Bool) {
        licenseIsActive = active
    }
    private func pollLoop() async {
        while !Task.isCancelled {
            var requests: [(Int, URLRequest, String)] = []
            if licenseIsActive {
                if let request = FilzaLicense.makeClientRequest(path: "/references?sort=recent&limit=50&offset=0") {
                    requests.append((5, request, "items"))
                }
            }
            if let request = FilzaLicense.makeChatRequest(path: "/global-chat") {
                requests.append((7, request, "messages"))
            }
            if let request = FilzaLicense.makeChatRequest(path: "/conversations") {
                requests.append((8, request, "conversations"))
            }
            for (page, req, key) in requests {
                if page == 5, !licenseIsActive { continue }
                do {
                    let (data, _) = try await URLSession.shared.data(for: req)
                    guard let rows = chatRows(from: data, key: key) else { continue }
                    if page == 8 {
                        processPrivateConversations(rows)
                        continue
                    }
                    let ids = Set(rows.compactMap { row -> String? in
                        guard let value = row["id"] else { return nil }
                        return String(describing: value)
                    })
                    if !initializedUnreadBaselines.contains(page) {
                        // The first successful poll establishes the baseline.
                        // Old history must not appear as dozens of unread messages.
                        seen[page] = ids
                        UserDefaults.standard.set(Array(ids), forKey: "nav.seen.\(page)")
                        UserDefaults.standard.set(true, forKey: "nav.unreadBaseline.initialized.\(page)")
                        initializedUnreadBaselines.insert(page)
                        counts[page] = 0
                    } else if activePage == page {
                        seen[page] = ids
                        UserDefaults.standard.set(Array(ids), forKey: "nav.seen.\(page)")
                        counts[page] = 0
                    } else {
                        counts[page] = ids.subtracting(seen[page] ?? []).count
                    }
                    latest[page] = ids
                } catch { }
            }
            updateAppIconBadge()
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
    }
    private func processPrivateConversations(_ rows: [[String: Any]]) {
        let locallyAvailableIDs = ChatLocalHistoryPolicy.cachePrivateConversationRows(rows)
        var hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: "privateChat.hiddenConversationIDs.v1") ?? [])
        var hiddenUsernames = Set((UserDefaults.standard.stringArray(forKey: "privateChat.hiddenConversationUsernames.v1") ?? []).map { $0.lowercased() })
        let center = UNUserNotificationCenter.current()
        var unreadTotal = 0
        for row in rows {
            guard let rawID = row["id"] ?? row["conversationId"] ?? row["conversation_id"],
                  let id = (rawID as? String) ?? (rawID as? NSNumber)?.stringValue,
                  !id.isEmpty, id.lowercased() != "global" else { continue }
            guard locallyAvailableIDs.contains(id) else {
                privateUnreadCounts[id] = 0
                continue
            }
            let username = ((row["username"] as? String) ?? "").lowercased()
            let unreadValue = row["unreadCount"] ?? row["unread_count"] ?? row["unread"]
            let unread = (unreadValue as? Int) ?? ((unreadValue as? String).flatMap { Int($0) }) ?? 0
            if unread > 0 {
                unreadTotal += unread
                hiddenIDs.remove(id)
                if !username.isEmpty { hiddenUsernames.remove(username) }
            }
            let isHidden = hiddenIDs.contains(id) || (!username.isEmpty && hiddenUsernames.contains(username))
            guard !isHidden else {
                privateUnreadCounts[id] = unread
                continue
            }
            let previous = privateUnreadCounts[id]
            let hasNewMessages = previous.map { unread > $0 } ?? (unread > 0)
            if hasNewMessages {
                let rawTitle = (row["displayName"] as? String) ?? (row["display_name"] as? String) ?? (row["title"] as? String)
                let title = rawTitle.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
                    ?? (username.isEmpty ? "Chat privado" : "@\(username)")
                let preview = (row["preview"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = preview.flatMap { $0.isEmpty ? nil : $0 } ?? "Você recebeu uma nova mensagem privada."
                content.sound = .default
                content.threadIdentifier = "private-chat-\(id)"
                let notificationID = "private-chat-\(id)"
                center.removePendingNotificationRequests(withIdentifiers: [notificationID])
                center.removeDeliveredNotifications(withIdentifiers: [notificationID])
                let request = UNNotificationRequest(identifier: notificationID, content: content, trigger: nil)
                center.add(request)
            }
            privateUnreadCounts[id] = unread
        }
        UserDefaults.standard.set(Array(hiddenIDs), forKey: "privateChat.hiddenConversationIDs.v1")
        UserDefaults.standard.set(Array(hiddenUsernames), forKey: "privateChat.hiddenConversationUsernames.v1")
        UserDefaults.standard.set(privateUnreadCounts, forKey: "privateChat.notificationUnreadCounts.v1")
        privateUnreadTotal = unreadTotal
        didInitializePrivateUnreadBaseline = true
        UserDefaults.standard.set(true, forKey: "privateChat.notificationUnreadBaseline.v1")
        Task { await cacheIncomingPrivateMessages(rows, eligibleIDs: locallyAvailableIDs) }
    }
    private func cacheIncomingPrivateMessages(_ rows: [[String: Any]], eligibleIDs: Set<String>) async {
        let defaults = UserDefaults.standard
        for row in rows {
            guard let rawID = row["id"] ?? row["conversationId"] ?? row["conversation_id"],
                  let id = (rawID as? String) ?? (rawID as? NSNumber)?.stringValue,
                  eligibleIDs.contains(id) else { continue }
            guard !privateMessageFetches.contains(id) else { continue }
            privateMessageFetches.insert(id)
            defer { privateMessageFetches.remove(id) }
            let unreadValue = row["unreadCount"] ?? row["unread_count"] ?? row["unread"]
            let unread = (unreadValue as? Int) ?? ((unreadValue as? String).flatMap { Int($0) }) ?? 0
            guard unread > 0 else { continue }
            let cacheKey = "privateChat.messages.\(id)"
            let cachedRows = defaults.data(forKey: cacheKey)
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
            let cachedIDs = Set(cachedRows.compactMap { message -> String? in
                let value = message["id"] ?? message["messageId"] ?? message["message_id"]
                return (value as? String) ?? (value as? NSNumber)?.stringValue
            })
            let updatedAt = (row["updatedAt"] as? String) ?? (row["updated_at"] as? String)
                ?? (row["lastMessageAt"] as? String) ?? (row["last_message_at"] as? String) ?? ""
            let remoteVersion = "\(updatedAt)|\(unread)"
            let versionKey = "privateChat.messageHistoryVersions.v1"
            var versions = defaults.dictionary(forKey: versionKey) as? [String: String] ?? [:]
            if !cachedRows.isEmpty, versions[id] == remoteVersion { continue }
            var safeIDCharacters = CharacterSet.alphanumerics
            safeIDCharacters.insert(charactersIn: "-._~")
            let pathID = id.addingPercentEncoding(withAllowedCharacters: safeIDCharacters) ?? id
            guard let request = FilzaLicense.makeChatRequest(path: "/conversations/\(pathID)") else { continue }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let serverRows = chatRows(from: data, key: "messages"), !serverRows.isEmpty else { continue }
                let acceptedRows = ChatLocalHistoryPolicy.filterPrivateMessageRows(serverRows, preserving: cachedIDs)
                guard !acceptedRows.isEmpty else { continue }
                var mergedByID: [String: [String: Any]] = [:]
                for message in cachedRows + acceptedRows {
                    let value = message["id"] ?? message["messageId"] ?? message["message_id"]
                    guard let messageID = (value as? String) ?? (value as? NSNumber)?.stringValue else { continue }
                    mergedByID[messageID] = message
                }
                let merged = mergedByID.values.sorted {
                    (($0["createdAt"] as? String) ?? ($0["created_at"] as? String) ?? "")
                        < (($1["createdAt"] as? String) ?? ($1["created_at"] as? String) ?? "")
                }
                let bounded = Array(merged.suffix(300))
                guard JSONSerialization.isValidJSONObject(bounded),
                      let encoded = try? JSONSerialization.data(withJSONObject: bounded) else { continue }
                defaults.set(encoded, forKey: cacheKey)
                versions[id] = remoteVersion
                defaults.set(versions, forKey: versionKey)
            } catch { continue }
        }
    }
    private func updateAppIconBadge() {
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(0) }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appState: AppState
    @AppStorage("filzaBypass.automaticPatchMode") private var automaticPatchMode = false
    @State private var showSettings = false
    @State private var revealLicenseKey = false
    @StateObject private var patchStore = PatchProjectStore.shared
    @StateObject private var onlineCatalog = PatchCatalogStore.shared
    @State private var patchOperationBusy = false
    @State private var pairingRecoveryBusy = false
    @State private var fileAccessMessage: String?
    @State private var fileAccessChecking = false
    @State private var resetInProgress = false
    @State private var patchMessage = "READY — SELECT A PATCH"
    @State private var activationFailureDetails = ""
    @State private var showActivationFailureAlert = false
    @State private var selectedGameTab: GameTab = .ffNormal
    @State private var activePatchID: UUID?
    @State private var pendingPatchID: UUID?
    @State private var pendingPatchName: String?
    @State private var pendingPatchCategory: String?
    @State private var selectionTapLocked = false
    @State private var patchTimerActive = false
    @State private var appliedPatchIDs: Set<UUID> = []
    @State private var showManualRestorePrompt = false
    @StateObject private var timerCoordinator = PatchTimerCoordinator()
    @State private var currentTestPatchName: String?
    @State private var selectedMainPage = 0
    @StateObject private var navigationUnread = NavigationUnreadStore()
    @State private var fileBrowserSavedState = FileBrowserStateStore.load()

    private let keyPurchaseURL = TeamBRLinks.keyPurchaseURL
    private let whatsappChannelURL = TeamBRLinks.whatsappChannelURL
    private let youtubeChannelURL = TeamBRLinks.youtubeChannelURL

    enum GameTab: String, CaseIterable {
        case ffNormal = "FF NORMAL"
        case ap = "AP"
        case textures = "TEXTURAS"
        case others = "OUTROS"

        // Every category is populated exclusively by the authenticated site catalog.
        static var allCases: [GameTab] { [.ffNormal, .ap, .textures, .others] }

        var category: PatchCatalog.Category {
            switch self {
            case .ffNormal: return .ffNormal
            case .ap: return .ap
            case .textures: return .textures
            case .others: return .others
            }
        }

        var icon: String {
            switch self {
            case .ffNormal: return "flame.fill"
            case .ap: return "shield.lefthalf.filled"
            case .textures: return "square.grid.2x2.fill"
            case .others: return "shippingbox.fill"
            }
        }

        var displayTitle: String {
            switch self {
            case .ffNormal: return "FF Normal"
            case .ap: return "AP"
            case .textures: return "Texturas"
            case .others: return "Outros"
            }
        }

        var gradientColors: [Color] {
            switch self {
            case .ffNormal: return [AppTheme.accent, Color(red: 0.04, green: 0.16, blue: 0.09)]
            case .ap: return [AppTheme.cyberBlue, Color(red: 0.025, green: 0.085, blue: 0.055)]
            case .textures: return [AppTheme.secondaryAccent, Color(red: 0.035, green: 0.13, blue: 0.075)]
            case .others: return [Color(red: 0.12, green: 0.42, blue: 0.25), Color(red: 0.02, green: 0.065, blue: 0.04)]
            }
        }
    }

    private var remoteCatalogItems: [FilzaLicense.CatalogItem] {
        onlineCatalog.items
            .filter { item in
                let category = item.cat?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                switch selectedGameTab.category {
                case .ffNormal: return category == "FF NORMAL"
                case .ap: return category == "AP"
                case .textures: return category == "TEXTURAS" || category == "TEXTURA"
                case .others: return category == "OUTROS" || category == "OUTRO" || category == "PATCH" || category == "PATCHS"
                }
            }
            .sorted { lhs, rhs in
                if (lhs.rank ?? 0) != (rhs.rank ?? 0) { return (lhs.rank ?? 0) < (rhs.rank ?? 0) }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    private let persistedPatchIDsKey = "com.hyperregedit.appliedPatchIDs"

    private func restorePersistedPatchIDs() {
        let values = UserDefaults.standard.stringArray(forKey: persistedPatchIDsKey) ?? []
        let stored = Set(values.compactMap(UUID.init(uuidString:)))
        DispatchQueue.global(qos: .utility).async {
            let pending = Set(DevicePatchService.pendingReceipts().map(\.projectID))
            DispatchQueue.main.async {
                guard !self.patchOperationBusy else { return }
                self.appliedPatchIDs = stored.intersection(pending).union(pending)
                self.persistAppliedPatchIDs()
                self.onlineCatalog.syncEnabledStates()
            }
        }
    }

    private func persistAppliedPatchIDs() {
        UserDefaults.standard.set(appliedPatchIDs.map(\.uuidString), forKey: persistedPatchIDsKey)
    }

    private var dashboardPage: some View {
        ZStack {
            AnimatedHyperBackdrop()
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        brandHeader
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                            Text("iOS 27 ou superior: certificado pago obrigatório.")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.86))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.accent.opacity(0.36), lineWidth: 0.8))
                        .padding(.top, 12)
                        acquireKeyCard.padding(.top, 12)
                        socialLinksSection.padding(.top, 16)
                        devicePanel.padding(.top, 16)
                        if patchStore.isLoading {
                            HStack(spacing: 8) {
                                ProgressView().tint(AppTheme.secondaryAccent)
                                Text("Carregando patches…")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 18)
                        }
                        if shouldShowPairingRecovery {
                            pairingRecoveryPanel.padding(.top, 16)
                        }
                        patchSection.padding(.top, 20)
                        if showManualRestorePrompt && !automaticPatchMode && !isPersistentCategory(selectedGameTab.category) {
                            manualRestorePrompt
                                .id("manualRestorePrompt")
                                .padding(.top, 16)
                        }
                        launchSection.padding(.top, 24)
                        footerSection.padding(.top, 24)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .onChange(of: showManualRestorePrompt) { isVisible in
                    guard isVisible else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        withAnimation(.easeInOut(duration: 0.20)) {
                            proxy.scrollTo("manualRestorePrompt", anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var manualRestorePrompt: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule().fill(AppTheme.rgbRed).frame(width: 3, height: 76)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.rgbRed)
                    Text("Restauração manual")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("Depois da injeção, use este botão para restaurar o original salvo no aparelho.")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
                if isFreeFireGameTab {
                    Button { forceOriginalFileInSelectedGame() } label: {
                        Label(forceOriginalButtonTitle, systemImage: "arrow.down.doc.fill")
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(LinearGradient(colors: [AppTheme.secondaryAccent, AppTheme.rgbRed], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.rgbRed.opacity(0.52), lineWidth: 0.9))
    }

    private var bottomNavigation: some View {
        VStack(spacing: 0) {
            Rectangle().fill(AppTheme.signalEdge).frame(height: 1)
            HStack(spacing: 5) {
                if licenseManager.isActive {
                    navigationButton(title: "Patchs", icon: "square.grid.2x2.fill", page: 0)
                    navigationButton(title: "Arquivos", icon: "folder.fill", page: 2)
                    navigationButton(title: "Limpeza", icon: "trash.slash.fill", page: 3)
                    navigationButton(title: "Feedbacks", icon: "sparkles.rectangle.stack", page: 5)
                }
                navigationButton(title: "Chat", icon: "bubble.left.and.bubble.right.fill", page: 7)
                navigationButton(title: "Perfil", icon: "person.crop.circle.fill", page: 8)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
        }
        .background(AppTheme.pageBackground)
    }

    private func selectMainPage(_ page: Int) {
        guard licenseManager.isActive || page == 7 || page == 8 else { return }
        withAnimation(.easeInOut(duration: 0.22)) { selectedMainPage = page }
        navigationUnread.opened(page)
    }

    private func navigationButton(title: String, icon: String, page: Int) -> some View {
        Button {
            selectMainPage(page)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .black))
                Text(title)
                    .font(.system(size: 7, weight: .black, design: .rounded))
                    .tracking(0.05)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            .overlay(alignment: .topTrailing) {
                let count = (navigationUnread.counts[page] ?? 0) + (page == 7 ? navigationUnread.privateUnreadTotal : 0)
                if count > 0 {
                    Text(count > 99 ? "99+" : String(count)).font(.system(size: 8, weight: .black, design: .rounded)).foregroundStyle(.white).padding(.horizontal, count > 9 ? 4 : 0).frame(minWidth: 15, minHeight: 15).background(Color.red, in: Capsule()).offset(x: 2, y: -2)
                }
            }
            .foregroundStyle(selectedMainPage == page ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity, minHeight: 46)
            .background {
                if selectedMainPage == page {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppTheme.rgbGradient)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppTheme.consoleBackground)
                }
            }
            .background(AppTheme.consoleBackground.opacity(0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(selectedMainPage == page ? AppTheme.accent : AppTheme.gboxGreen.opacity(0.30), lineWidth: selectedMainPage == page ? 1.2 : 0.8).allowsHitTesting(false))
            .shadow(color: selectedMainPage == page ? AppTheme.accent.opacity(0.32) : .clear, radius: 12, y: 5)
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        let visiblePage = licenseManager.isActive ? selectedMainPage : 8
        Group {
            if visiblePage == 0 {
                dashboardPage
                    .transition(.opacity)
            } else if visiblePage == 2 {
                AppDataBrowserView(
                    tabSession: $fileBrowserSavedState.tabs,
                    shortcuts: $fileBrowserSavedState.shortcuts
                )
                .transition(.opacity)
            } else if visiblePage == 3 {
                CleanerView()
                    .transition(.opacity)
            } else if visiblePage == 5 {
                ReferencesView()
                    .transition(.opacity)
            } else if visiblePage == 7 {
                ConversationCenterView()
                    .transition(.opacity)
            } else {
                AccountProfileView()
                    .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomNavigation
        }
        .animation(.easeInOut(duration: 0.22), value: selectedMainPage)
        .onChange(of: fileBrowserSavedState) { savedState in
            FileBrowserStateStore.save(savedState)
        }
        .onAppear {
            navigationUnread.setLicenseActive(licenseManager.isActive)
            if !licenseManager.isActive {
                selectedMainPage = 8
                navigationUnread.opened(8)
            }
        }
        .onChange(of: licenseManager.isActive) { isActive in
            navigationUnread.setLicenseActive(isActive)
            if !isActive {
                selectedMainPage = 8
                navigationUnread.opened(8)
            }
        }
        .transition(.opacity)
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                await licenseManager.refreshActiveCount()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(item: $patchStore.passwordRequest, onDismiss: patchStore.cancelUnlock) { _ in
            PatchUnlockPrompt(store: patchStore)
        }
            .onAppear {
                // Esta versão usa exclusivamente o fluxo Manual. Zera também
                // uma preferência antiga que possa ter vindo de uma instalação
                // anterior com o modo automático ligado.
                automaticPatchMode = false
                restorePersistedPatchIDs()
                self.patchStore.reload()
                Task { await onlineCatalog.refresh() }
                reconnectSavedAirLiftIfNeeded()
                recoverExpiredTemporaryPatchIfNeeded()
        }
        .onChange(of: scenePhase, perform: { phase in
            if phase == .background {
                BackgroundTaskKeeper.shared.appDidEnterBackground()
                // Keep the verified, hidden session cache so returning to the app
                // does not redownload every package. It is still outside Documents,
                // excluded from backup, protected at rest, and cleared on explicit
                // cleanup/license reset.
                self.patchStore.reload()
                return
            }
            guard phase == .active, !patchOperationBusy else { return }
            BackgroundTaskKeeper.shared.appWillEnterForeground()
            reconnectSavedAirLiftIfNeeded()
            recoverExpiredTemporaryPatchIfNeeded()
            self.patchStore.reload()
            Task { await onlineCatalog.refresh() }
        })
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000_000)
                guard !Task.isCancelled else { continue }
                await onlineCatalog.refresh()
            }
        }
        .alert("Falha na operação do patch", isPresented: $showActivationFailureAlert) {
            Button("Copiar detalhes") {
                UIPasteboard.general.string = activationFailureDetails
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(activationFailureDetails)
        }
    }

    // MARK: - Brand Header

    private var brandHeader: some View {
        HStack(spacing: 14) {
            AppLogo(size: 64)
                .clipShape(Circle())
                .overlay(Circle().stroke(AppTheme.gboxGreen.opacity(0.70), lineWidth: 1.2))
                .shadow(color: AppTheme.gboxGreen.opacity(0.35), radius: 12)
            VStack(alignment: .leading, spacing: 4) {
                Text("TEAM BR")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(AppTheme.gboxGreen)
                    .shadow(color: AppTheme.gboxGreen.opacity(0.45), radius: 8)
                Text("FREE FIRE • PATCHS VIP")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.58))
            }
            Spacer(minLength: 2)
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.gboxGreen.opacity(0.65), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Configurações")
        }
        .padding(.vertical, 5)
    }

    private var acquireKeyCard: some View {
        Link(destination: keyPurchaseURL) {
            HStack(spacing: 12) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppTheme.pageBackground)
                    .frame(width: 42, height: 42)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("ADQUIRIR CHAVE")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                    Text("Ative seu acesso TEAM BR VIP")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.66))
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.accent.opacity(0.52), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Adquirir chave TEAM BR VIP")
    }

    private var socialLinksSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(AppTheme.gboxGreen)
                Text("FREE FIRE")
                    .font(.system(size: 25, weight: .black, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(AppTheme.gboxGreen)
                    .shadow(color: AppTheme.gboxGreen.opacity(0.36), radius: 8)
                Spacer()
            }
            HStack(spacing: 4) {
                quickGameTabButton("FREE FIRE NORMAL", tab: .ffNormal)
            }
            .padding(4)
            .background(Color.black.opacity(0.34), in: Capsule())
            .overlay(Capsule().stroke(AppTheme.gboxGreen.opacity(0.56), lineWidth: 1).allowsHitTesting(false))
            GBoxSocialCard(
                title: "SUPORTE NO WHATSAPP",
                subtitle: "Mensagem: \(TeamBRLinks.whatsappSupportPhone)",
                icon: "bubble.left.and.bubble.right.fill",
                colors: [Color(red: 0.00, green: 0.48, blue: 0.10), Color(red: 0.00, green: 0.72, blue: 0.16)],
                url: TeamBRLinks.whatsappSupportURL,
                iconColor: Color(red: 0.00, green: 0.92, blue: 0.18)
            )
            GBoxSocialCard(
                title: "CANAL DO WHATSAPP",
                subtitle: "Acompanhe novidades e avisos",
                icon: "bubble.left.and.bubble.right.fill",
                colors: [AppTheme.cyberBlue, AppTheme.accent],
                url: whatsappChannelURL,
                iconColor: Color(red: 0.00, green: 0.92, blue: 0.18)
            )
            GBoxSocialCard(
                title: "CANAL DO YOUTUBE",
                subtitle: "Acompanhe vídeos e novidades",
                icon: "play.rectangle.fill",
                colors: [AppTheme.secondaryAccent, Color(red: 0.62, green: 0.24, blue: 0.08)],
                url: youtubeChannelURL,
                iconColor: Color(red: 1.00, green: 0.08, blue: 0.08)
            )
        }
    }

    private func quickGameTabButton(_ title: String, tab: GameTab) -> some View {
        let selected = selectedGameTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { selectedGameTab = tab }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .black : .bold, design: .rounded))
                .foregroundStyle(selected ? .white : .white.opacity(0.55))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        LinearGradient(colors: [AppTheme.gboxGreen, AppTheme.cyberBlue], startPoint: .leading, endPoint: .trailing)
                            .clipShape(Capsule())
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Device Panel

    @EnvironmentObject private var licenseManager: LicenseManager

    private var licenseKeyText: String {
        guard let key = licenseManager.rememberedKey(), !key.isEmpty else { return "KEY NÃO DISPONÍVEL" }
        guard !revealLicenseKey else { return key }
        let hiddenCount = max(0, key.count - 4)
        return String(repeating: "•", count: hiddenCount) + String(key.suffix(4))
    }

    private var devicePanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "iphone").font(.system(size: 12, weight: .medium))
                Text("\(AppInfo.displayMachineName) · iOS \(AppInfo.osVersion)")
                    .font(.system(size: 12, weight: .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 5)
                HStack(spacing: 6) {
                    Circle().fill(appState.isSupported ? AppTheme.gboxGreen : AppTheme.rgbRed).frame(width: 7, height: 7)
                    Text(appState.isSupported ? "COMPATÍVEL" : "NÃO COMPATÍVEL")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(appState.isSupported ? AppTheme.gboxGreen : AppTheme.rgbRed)
                }
            }
            .foregroundStyle(.white.opacity(0.76))
            .padding(.vertical, 10)

            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)

            HStack(spacing: 8) {
                Image(systemName: "clock").font(.system(size: 12, weight: .regular)).foregroundStyle(AppTheme.secondaryAccent)
                Text("Licença").font(.system(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.55))
                LicenseCountdownLabel(expiration: licenseManager.expirationDate)
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 6)
                Text("\(licenseManager.activeKeysCount.map(String.init) ?? "—") em uso")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.64))
            }
            .padding(.vertical, 10)
            licenseKeyStatusRow
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 4)
        .background(AppTheme.glassTint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(AppTheme.consoleBackground.opacity(0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 1.1))
        .shadow(color: AppTheme.gboxGreen.opacity(0.18), radius: 14, y: 6)
    }

    private var licenseKeyStatusRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(AppTheme.secondaryAccent)
            Text("Chave").font(.system(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.55))
            Text(licenseKeyText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { revealLicenseKey.toggle() }
            } label: {
                Image(systemName: revealLicenseKey ? "eye.slash.fill" : "eye.fill")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(licenseManager.rememberedKey() == nil)
            .accessibilityLabel(revealLicenseKey ? "Ocultar key" : "Mostrar key")
        }
        .padding(.top, 4)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5) }
    }

    private func deviceStatusTile(icon: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 8, weight: .black, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.48))
                Text(value)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.consoleBackground.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.24), lineWidth: 1))
    }

    // MARK: - Patch Section

    private var patchSection: some View {
        // Computed once per render instead of twice (count + list), and only
        // the visible rows are built thanks to LazyVStack below.
        let remoteItems = remoteCatalogItems
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PATCH LIBRARY / 01")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(AppTheme.secondaryAccent)
                    Text("Patchs")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Escolha uma categoria")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                }
                Spacer()
                Text("\(remoteItems.count) opções")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(AppTheme.cyberBlue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(AppTheme.cyberBlue.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(AppTheme.cyberBlue.opacity(0.35), lineWidth: 0.8))
            }

            HStack(spacing: 7) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 12, weight: .black))
                Text("Manual")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                Spacer()
                Text("ATIVADO")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(AppTheme.gboxGreen)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .padding(.horizontal, 14)
            .background(AppTheme.glassTint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background(AppTheme.consoleBackground.opacity(0.94), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppTheme.gboxGreen.opacity(0.06)).allowsHitTesting(false))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 1.5).allowsHitTesting(false))
            .shadow(color: AppTheme.gboxGreen.opacity(0.30), radius: 15, y: 6)
            .padding(.top, 4)

            Text("Entre no jogo até 40%, volte aqui e ative o patch escolhido e retorne ao jogo. Espere chegar ao lobby, volte aqui e desative o patch escolhido e então retorne ao jogo.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.glassTint.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .background(AppTheme.consoleBackground.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.8))
                .overlay(alignment: .leading) { Capsule().fill(AppTheme.signalEdge).frame(width: 3, height: 32).padding(.leading, 0.5) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(GameTab.allCases, id: \.self) { tab in
                        Button {
                            guard !selectionTapLocked else { return }
                            selectionTapLocked = true
                            withAnimation(.easeInOut(duration: 0.16)) { selectedGameTab = tab }
                            DispatchQueue.main.async { selectionTapLocked = false }
                        } label: {
                            HStack(spacing: 7) {
                                HStack(spacing: 6) {
                                    Image(systemName: tab.icon).font(.system(size: 11, weight: .bold))
                                    Text(tab.displayTitle).font(.system(size: 11, weight: selectedGameTab == tab ? .black : .semibold, design: .rounded))
                                }
                                .foregroundStyle(selectedGameTab == tab ? .white : .white.opacity(0.62))
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background {
                                if selectedGameTab == tab {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.rgbGradient.opacity(0.84))
                                } else {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.glassTint)
                                }
                            }
                            .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selectedGameTab == tab ? AppTheme.accent : AppTheme.gboxGreen.opacity(0.38), lineWidth: selectedGameTab == tab ? 1.25 : 0.9).allowsHitTesting(false))
                            .shadow(color: selectedGameTab == tab ? AppTheme.accent.opacity(0.32) : AppTheme.cyberBlue.opacity(0.12), radius: 10, y: 4)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 15)
            }
            .padding(.bottom, 10)

            if let downloadError = onlineCatalog.downloadError {
                Text(downloadError)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(AppTheme.secondaryAccent.opacity(0.9))
                    .padding(.vertical, 8)
            }

            if remoteItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nenhum patch remoto nesta categoria")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                    Text("Os patches publicados no catálogo do site aparecerão aqui.")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(.white.opacity(0.48))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 22)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(remoteItems, id: \.id) { remote in
                        PremiumPatchCard(
                            name: remote.name,
                            target: selectedGameTab.rawValue,
                            color: AppTheme.gboxGreen,
                            isEnabled: onlineCatalog.isEnabled(remote),
                            isPending: false,
                            isBusy: onlineCatalog.activeID != nil || patchOperationBusy,
                            isAvailable: false,
                            isDownloadable: true,
                            previewURL: remote.img
                        ) {
                            let remoteCategory = selectedGameTab.category
                            if (automaticPatchMode || remoteCategory == .ap) && !isPersistentCategory(remoteCategory) {
                                onlineCatalog.downloadOnly(remote) { message, downloadedID in
                                    patchMessage = message
                                    patchStore.reload()
                                    guard let downloadedID else { return }
                                    pendingPatchID = downloadedID
                                    pendingPatchName = remote.name
                                    pendingPatchCategory = remoteCategory.rawValue
                                    patchMessage = "PRONTO — ABRA O JOGO PARA APLICAR"
                                }
                            } else {
                                onlineCatalog.toggle(remote) { message in
                                    patchMessage = message
                                    patchStore.reload()
                                }
                            }
                        }
                    }
                }
            }

            if patchOperationBusy || patchMessage != "READY — SELECT A PATCH" {
                StatusMessageBar(
                    message: patchMessage,
                    isSuccess: patchMessage.localizedCaseInsensitiveContains("successful"),
                    isBusy: patchOperationBusy
                )
            }
        }
    }

    private func modeSelectionButton(_ title: String, icon: String, automatic: Bool) -> some View {
        let selected = automaticPatchMode == automatic
        return Button {
            setPatchMode(automatic: automatic)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 12, weight: .black))
                Text(title).font(.system(size: 12, weight: selected ? .black : .semibold, design: .rounded))
            }
            .foregroundStyle(selected ? .white : .white.opacity(0.58))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AppTheme.rgbGradient)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.clear)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(selected ? AppTheme.accent.opacity(0.35) : Color.clear, lineWidth: 0.8).allowsHitTesting(false))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Launch Section

    private var launchSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("02 / JOGO")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(AppTheme.secondaryAccent)
                    Text("Abrir Free Fire")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppTheme.cyberBlue)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.cyberBlue.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            PremiumLaunchButton(title: "Free Fire", subtitle: "Normal", color: AppTheme.accent, assetName: "FreeFireNormal") {
                openGame(scheme: "freefireth")
            }
            HStack(spacing: 10) {
                Button { forceRestoreSelectedCategory() } label: {
                    Label("Restaurar", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(AppTheme.referenceCard, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                Button { selectMainPage(3) } label: {
                    Label("Limpar cache", systemImage: "trash.slash")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.84))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 0.7).allowsHitTesting(false))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 0.8))
    }

    private func setPatchMode(automatic: Bool) {
        guard automaticPatchMode != automatic, !patchOperationBusy else { return }
        if backgroundRunLoopTimer != nil || patchTimerActive {
            stopBackgroundTimer()
            timerCoordinator.cancel()
            patchTimerActive = false
            pendingPatchID = nil
            pendingPatchName = nil
            pendingPatchCategory = nil
        }
        automaticPatchMode = automatic
        if automatic {
            showManualRestorePrompt = false
        } else {
            clearTemporaryPatchState()
        }
        patchMessage = automatic ? "MODO AUTOMÁTICO ATIVO" : "MODO MANUAL ATIVO"
        // A troca de modo não aplica/restaura nada e não reinicia o túnel.
        // Antes, sair do automático aplicava o patch pendente imediatamente;
        // durante a recuperação do RSD isso podia derrubar o pareamento.
        // No modo Manual, a aplicação ocorre somente quando o usuário toca
        // explicitamente no patch.
    }

    // MARK: - Footer

    private var footerSection: some View {
        VStack(spacing: 8) {
            Button { BrandProtection.openChannel() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Canal oficial")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                        Text("Avisos e atualizações")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.46))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 12)
                .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            Text("v6.0.0 Secure")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.white.opacity(0.38))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Helpers

    private func isPatchApplied(_ item: PatchLibraryItem) -> Bool {
        // Journal snapshots are loaded off-main. Never wait for a remote write lock during SwiftUI rendering.
        appliedPatchIDs.contains(item.uniqueID)
    }

    private func category(for item: PatchLibraryItem) -> PatchCatalog.Category? {
        guard let remote = onlineCatalog.items.first(where: {
            $0.localFilename == item.packageURL.lastPathComponent
        }) else { return nil }
        switch remote.cat?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "FF NORMAL": return .ffNormal
        case "AP": return .ap
        case "TEXTURA", "TEXTURAS": return .textures
        case "OUTRO", "OUTROS", "PATCH", "PATCHS": return .others
        default: return nil
        }
    }

    private func isPersistentCategory(_ category: PatchCatalog.Category) -> Bool {
        switch category {
        case .textures, .others:
            return true
        default:
            return false
        }
    }

    private var shouldShowPairingRecovery: Bool {
        let v = AppInfo.versionTuple
        let wasNativelyUnsupported = !ExploitSupportPolicy.isSupported(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
        guard wasNativelyUnsupported else { return false }
        let store = AirLiftPairingStore.shared
        return appState.isSupported || store.hasPersistentResetRecoveryAfterPairing
    }

    private var pairingRecoveryPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vai usar outra opção?")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Caso deseje usar outra opção, clique nesse botão, feche e abra a IPA")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
            Button { restoreOriginals(reconnect: true) } label: {
                HStack(spacing: 8) {
                    if pairingRecoveryBusy { ProgressView().tint(.white) }
                    else { Image(systemName: "arrow.triangle.2.circlepath") }
                    Text(pairingRecoveryBusy ? "Reconectando e restaurando…" : "Reconectar e restaurar originais")
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
            .disabled(patchOperationBusy || onlineCatalog.activeID != nil)

            Button { checkFileAccess(forceReconnect: false) } label: {
                HStack(spacing: 8) {
                    if fileAccessChecking { ProgressView().tint(.white) }
                    else { Image(systemName: "doc.text.magnifyingglass") }
                    Text(fileAccessChecking ? "Verificando acesso…" : "Verificar acesso aos arquivos")
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered)
            .tint(AppTheme.secondaryAccent)
            if let fileAccessMessage {
                Text(fileAccessMessage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(fileAccessMessage.hasPrefix("OK") ? AppTheme.cyberBlue : AppTheme.secondaryAccent)
                    .fixedSize(horizontal: false, vertical: true)
                Button { checkFileAccess(forceReconnect: true) } label: {
                    Label("Reconectar e obter acesso aos arquivos", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                Text("O emparelhamento está salvo, mas a sessão de arquivos ainda não respondeu. Mantenha o LocalDevVPN ligado e toque no botão para tentar novamente.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                resetFromZero()
            } label: {
                HStack(spacing: 8) {
                    if resetInProgress { ProgressView().tint(AppTheme.rgbRed) }
                    else { Image(systemName: "trash.slash") }
                    Text(resetInProgress ? "Resetando e aguardando…" : "Resetar do zero")
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered)
            .tint(AppTheme.rgbRed)
            // A reset may be requested while the recovery button is still
            // finishing. It is serialized on operationQueue instead of being
            // silently ignored by the old patchOperationBusy guard.
            .disabled(resetInProgress || onlineCatalog.activeID != nil)
        }
        .padding(14)
        .background(AppTheme.panelGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.signalEdge, lineWidth: 0.8))
    }

    private func checkFileAccess(forceReconnect: Bool) {
        guard !fileAccessChecking else { return }
        fileAccessChecking = true
        fileAccessMessage = nil
        DevicePatchService.operationQueue.async {
            do {
                if WorseQueryAccess.isRequired {
                    let bundleID = "com.dts.freefireth"
                    try DevicePatchService.verifyDirectFileAccess(bundleID: bundleID)
                    DispatchQueue.main.async {
                        self.fileAccessMessage = "OK — COM ACESSO AOS ARQUIVOS"
                        self.fileAccessChecking = false
                    }
                    return
                }

                if forceReconnect || AirLiftTransport.shared.state != .connected {
                    guard AirLiftTransport.shared.connectWithRecovery(pin: nil, attempts: 5) else {
                        throw AirLiftTransportError.tunnelUnavailable
                    }
                }
                let target = ("com.dts.freefireth", "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D")
                try AirTrafficPatchTransaction.verifyFileAccess(bundleID: target.0, relativePath: target.1)
                DispatchQueue.main.async { self.fileAccessMessage = "OK — COM ACESSO AOS ARQUIVOS"; self.fileAccessChecking = false }
            } catch {
                DispatchQueue.main.async { self.fileAccessMessage = "PAIRING — PAREADO, MAS SEM ACESSO AOS ARQUIVOS\n\(error.localizedDescription)"; self.fileAccessChecking = false }
            }
        }
    }

    private func forceRestoreSelectedCategory() {
        let selectedCategory = selectedGameTab.category
        let categoryIDs = Set(patchStore.items.compactMap { item -> UUID? in
            guard category(for: item) == selectedCategory else { return nil }
            return item.uniqueID
        })
        restoreOriginals(reconnect: false, onlyIDs: categoryIDs)
    }

    /// Returns this installation to the first-run state without uninstalling.
    private func resetFromZero() {
        guard !resetInProgress, onlineCatalog.activeID == nil else {
            patchMessage = "AGUARDE O RESET ATUAL TERMINAR"
            return
        }
        stopBackgroundTimer()
        timerCoordinator.cancel()
        patchTimerActive = false
        patchOperationBusy = true
        pairingRecoveryBusy = true
        resetInProgress = true
        pendingPatchID = nil
        pendingPatchName = nil
        pendingPatchCategory = nil
        activePatchID = nil
        currentTestPatchName = nil
        patchMessage = "RESTAURANDO E RESETANDO..."

        DevicePatchService.operationQueue.async {
            let result = DevicePatchService.restorePendingOriginals(reconnect: true)
            DispatchQueue.main.async {
                guard result.failures.isEmpty else {
                    self.patchOperationBusy = false
                    self.pairingRecoveryBusy = false
                    self.resetInProgress = false
                    self.patchMessage = "RESET INCOMPLETO — TENTE NOVAMENTE"
                    self.activationFailureDetails = "Antes de resetar, todos os originais precisam ser confirmados.\n\n" + result.failures.joined(separator: "\n\n")
                    self.showActivationFailureAlert = true
                    return
                }
                DevicePatchService.discardResolvedJournals()
                self.appliedPatchIDs.removeAll()
                self.persistAppliedPatchIDs()
                self.clearTemporaryPatchState()
                self.showManualRestorePrompt = false
                AirLiftPairingStore.shared.clearConnectionConfirmationForThisInstallation()
                AirLiftPairingStore.shared.deletePairingFile()
                AirLiftTransport.shared.disconnect()
                self.patchOperationBusy = false
                self.pairingRecoveryBusy = false
                self.resetInProgress = false
                self.patchMessage = "FECHE E ABRA O EXTERNAL NOVAMENTE PARA PODER USAR OUTRA OPÇÃO"
                self.patchStore.reload()
                self.onlineCatalog.clearEnabledStates()
                self.onlineCatalog.syncEnabledStates()
                self.appState.refreshAirLiftConnectionState()
                // O iOS não permite que uma IPA encerre o próprio processo
                // de forma suportada. O estado abaixo deixa o reset concluído
                // e exige fechar e abrir a IPA para iniciar novamente.
            }
        }
    }

    /// Cancel future timers, but never overlap a write already in progress.
    private func restoreOriginals(reconnect: Bool, onlyIDs: Set<UUID>? = nil) {
        guard !patchOperationBusy, onlineCatalog.activeID == nil else {
            patchMessage = "AGUARDE A OPERAÇÃO ATUAL TERMINAR"
            return
        }
        stopBackgroundTimer()
        timerCoordinator.cancel()
        patchTimerActive = false
        patchOperationBusy = true
        pairingRecoveryBusy = reconnect
        pendingPatchID = nil
        pendingPatchName = nil
        pendingPatchCategory = nil
        activePatchID = nil
        currentTestPatchName = nil
        patchMessage = reconnect ? "RECONECTANDO E RESTAURANDO..." : "RESTAURANDO ORIGINAIS..."

        DevicePatchService.operationQueue.async {
            let result = DevicePatchService.restorePendingOriginals(reconnect: reconnect, projectIDs: onlyIDs)
            DispatchQueue.main.async {
                if result.failures.isEmpty {
                    if let onlyIDs { self.appliedPatchIDs.subtract(onlyIDs) }
                    else { self.appliedPatchIDs.removeAll() }
                    self.clearTemporaryPatchState()
                    self.showManualRestorePrompt = false
                    self.patchMessage = reconnect
                        ? "CONEXÃO PRONTA — ESCOLHA OUTRO PATCH"
                        : (result.restoredTransactions > 0 ? "ORIGINAIS RESTAURADOS" : "NENHUM PATCH ATIVO")
                } else {
                    self.appliedPatchIDs.subtract(result.restoredIDs)
                    self.appliedPatchIDs.formUnion(result.remainingIDs)
                    self.showManualRestorePrompt = !result.remainingIDs.isEmpty
                    self.patchMessage = "RESTAURAÇÃO INCOMPLETA — TENTE NOVAMENTE"
                    self.activationFailureDetails = "Não foi possível restaurar todos os originais. Os patches pendentes continuam marcados.\n\n" + result.failures.joined(separator: "\n\n")
                    self.showActivationFailureAlert = true
                }
                self.persistAppliedPatchIDs()
                self.patchOperationBusy = false
                self.pairingRecoveryBusy = false
                self.patchStore.reload()
                self.onlineCatalog.syncEnabledStates()
                self.appState.refreshAirLiftConnectionState()
            }
        }
    }

    /// FF/AP only: persistent categories are left intact by the manual FF button.
    private func forceRestoreFFOnly() {
        let ffIDs = Set(patchStore.items.compactMap { item -> UUID? in
            guard let itemCategory = category(for: item), !isPersistentCategory(itemCategory) else { return nil }
            return item.uniqueID
        })
        restoreOriginals(reconnect: false, onlyIDs: ffIDs)
    }

    /// Restore the journaled bytes directly, like the Amazon reference IPA.
    /// DevicePatchService restores the AirTraffic connection only when the
    /// actual journal operation needs it, so a stale session does not block
    /// an otherwise valid restore before it starts.
    private func restoreManualOriginalFromDevice() {
        // A recuperação manual deve descobrir o journal real no disco. O
        // conjunto em memória pode ficar desatualizado após reinício ou
        // atualização e, nesse caso, o botão aparecia mas não restaurava nada.
        restoreOriginals(reconnect: true, onlyIDs: nil)
    }

    private var forceOriginalButtonTitle: String {
        "FORZAR ARCHIVO EN FREE FIRE"
    }

    private var isFreeFireGameTab: Bool {
        selectedGameTab == .ffNormal
    }

    private func forceOriginalFileInSelectedGame() {
        guard isFreeFireGameTab, !patchOperationBusy, onlineCatalog.activeID == nil else {
            patchMessage = "AGUARDE A OPERAÇÃO ATUAL TERMINAR"
            return
        }
        let bundleID = "com.dts.freefireth"
        let gameName = "FREE FIRE"
        patchOperationBusy = true
        pairingRecoveryBusy = true
        patchMessage = "FORZANDO ARCHIVO EN \(gameName)..."
        DevicePatchService.operationQueue.async {
            var lastError: Error?
            var completed = false
            for attempt in 1...8 {
                do {
                    try DevicePatchService.forceOriginalForCurrentBackend(bundleID: bundleID)
                    completed = true
                    break
                } catch {
                    lastError = error
                    if attempt < 8 { Thread.sleep(forTimeInterval: 0.6) }
                }
            }
            DispatchQueue.main.async {
                self.patchOperationBusy = false
                self.pairingRecoveryBusy = false
                if completed {
                    self.patchMessage = "COMPLETADO — ARCHIVO FORZADO EN \(gameName)"
                } else {
                    self.patchMessage = "NO COMPLETADO — NO SE CONFIRMÓ EL ARCHIVO"
                    self.activationFailureDetails = lastError?.localizedDescription ?? "No fue posible confirmar la escritura."
                    self.showActivationFailureAlert = true
                }
            }
        }
    }

    private func startAutoRestoreTimer(item: PatchLibraryItem, delay: Double) {
        UserDefaults.standard.set(item.uniqueID.uuidString, forKey: "temporaryPatchID")
        UserDefaults.standard.set(Date().addingTimeInterval(delay).timeIntervalSince1970, forKey: "temporaryPatchRestoreDeadline")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard let _ = item.project else { return }
            patchOperationBusy = true
            patchMessage = "PROCESSANDO..."
            DevicePatchService.operationQueue.async {
                var message: String
                do {
                    if let receipt = DevicePatchService.latestReceipt(projectID: item.uniqueID) {
                        try DevicePatchService.restore(receipt: receipt, allowModifiedPatchedFiles: true)
                        message = "RESTORE SUCCESSFUL"
                    } else {
                        message = "RESTORE SUCCESSFUL — NO ACTIVE JOURNAL"
                    }
                } catch {
                    message = "ERROR — \(error.localizedDescription)"
                }
                DispatchQueue.main.async {
                    patchMessage = message.lowercased().contains("successful")
                        ? "PATCH DESATIVADO"
                        : "NÃO FOI POSSÍVEL DESATIVAR"
                    if message.lowercased().contains("successful") {
                        PatchAudioFeedback.originalRestored()
                        self.appliedPatchIDs.remove(item.uniqueID)
                        self.persistAppliedPatchIDs()
                    }
                    if message.lowercased().contains("successful") { self.clearTemporaryPatchState() }
                    patchOperationBusy = false
                    activePatchID = nil
                    self.patchStore.reload()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        self.patchStore.reload()
                    }
                }
            }
        }
    }

    @State private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    @State private var backgroundRunLoopTimer: Timer?
    @State private var timerStartDate: Date?
    @State private var hasApplied = false
    @State private var autoApplySucceeded = false
    @State private var hasRestored = false

    private func startGameLaunchTimer(
        pendingID: UUID,
        pendingName: String,
        pendingCategory: String
    ) {

        guard let capturedItem = patchStore.items.first(where: { $0.uniqueID == pendingID }) else {
            log("timer: item not found for \(pendingID)")
            return
        }

        // Cancel any previous cycle
        stopBackgroundTimer()

        log("timer: START patch=\(pendingName) id=\(pendingID)")

        // Keep the process alive after the game takes the foreground. A plain
        // main-run-loop timer is suspended by iOS when this app backgrounds.
        BackgroundKeepAliveManager.shared.beginHold(reason: "automatic-cycle")

        // Request background execution time
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "PatchTimer") { [self] in
            log("timer: background task EXPIRED")
            // Preserve the persisted deadline; foreground recovery will finish
            // the restore if iOS suspends the process.
            self.backgroundTaskID = .invalid
        }
        log("timer: bg task id=\(backgroundTaskID.rawValue)")

        let isAP = (pendingCategory == "AP")
        let isPersistent = ["TEXTURAS", "HOLOGRAMAS", "OUTROS"].contains(pendingCategory)
        // Aplicar quase imediatamente evita que o jogo avance vários segundos
        // antes do patch, especialmente quando o iOS suspende a interface ao
        // abrir o Free Fire. A restauração continua no fim do ciclo automático.
        let applyMark: Double = isAP ? 0.0 : 0.50
        let restoreMark: Double = isAP ? 5.0 : 16.80

        if !isPersistent {
            UserDefaults.standard.set(pendingID.uuidString, forKey: "temporaryPatchID")
            UserDefaults.standard.set(Date().addingTimeInterval(restoreMark).timeIntervalSince1970, forKey: "temporaryPatchRestoreDeadline")
        }

        patchTimerActive = true
        currentTestPatchName = pendingName
        patchMessage = "PROCESSANDO..."
        hasApplied = false
        autoApplySucceeded = false
        hasRestored = false
        timerStartDate = Date()

        // Use the main run loop while the background task is active.
        let bgRunLoop = RunLoop.main

        let previousSameCategoryIDs = isPersistent
            ? Set<UUID>()
            : Set(patchStore.items.compactMap { candidate in
                guard candidate.uniqueID != capturedItem.uniqueID,
                      category(for: candidate) == PatchCatalog.Category(rawValue: pendingCategory),
                      isPatchApplied(candidate) else { return nil }
                return candidate.uniqueID
            })

        backgroundRunLoopTimer = Timer(timeInterval: 0.5, repeats: true) { [self] _ in
            guard let startDate = timerStartDate else { return }
            let elapsed = Date().timeIntervalSince(startDate)

            // === APPLY at 7.5s ===
            if elapsed >= applyMark && !self.hasApplied {
                self.hasApplied = true
                log("timer: APPLY at \(String(format: "%.1f", elapsed))s")
                DispatchQueue.main.async { [self] in
                    self.patchOperationBusy = true
                    self.patchMessage = "PROCESSANDO..."
                }
                DevicePatchService.operationQueue.async {
                    var message: String
                    do {
                        if !previousSameCategoryIDs.isEmpty {
                            let recovery = DevicePatchService.restorePendingOriginals(
                                reconnect: true,
                                projectIDs: previousSameCategoryIDs
                            )
                            guard recovery.failures.isEmpty, recovery.remainingIDs.isEmpty else {
                                throw PatchPackageError.restoreFailed
                            }
                        }
                        let project = capturedItem.project!
                        log("timer: calling DevicePatchService.apply...")
                        _ = try DevicePatchService.apply(project: project)
                        message = "INJECT SUCCESSFUL"
                        log("timer: apply SUCCEEDED")
                    } catch {
                        message = "ERROR — \(error.localizedDescription)"
                        log("timer: apply FAILED: \(error.localizedDescription)")
                    }
                    DispatchQueue.main.async { [self] in
                        self.patchMessage = message.lowercased().contains("successful")
                            ? "\(pendingName) ATIVADO"
                            : message
                        if message.lowercased().contains("successful") {
                            self.autoApplySucceeded = true
                            PatchAudioFeedback.bypassActivated()
                            self.appliedPatchIDs.insert(pendingID)
                            self.persistAppliedPatchIDs()
                        } else {
                            self.activationFailureDetails = message.replacingOccurrences(of: "ERROR — ", with: "")
                            self.showActivationFailureAlert = true
                        }
                        self.patchOperationBusy = !isPersistent && self.hasRestored
                        if isPersistent {
                            self.patchTimerActive = false
                            self.pendingPatchID = nil
                            self.pendingPatchName = nil
                            self.currentTestPatchName = nil
                            self.stopBackgroundTimer()
                        }
                        self.patchStore.reload()
                    }
                }
            }

            // Only the three new categories remain active; legacy FF/AP behavior is unchanged.
            if !isPersistent && self.autoApplySucceeded && elapsed >= restoreMark && !self.hasRestored {
                self.hasRestored = true
                log("timer: RESTORE at \(String(format: "%.1f", elapsed))s")
                DispatchQueue.main.async { [self] in
                    self.patchOperationBusy = true
                    self.patchMessage = "PROCESSANDO..."
                }
                DevicePatchService.operationQueue.async {
                    var message: String
                    do {
                        if let receipt = DevicePatchService.latestReceipt(projectID: capturedItem.uniqueID) {
                            log("timer: restoring...")
                            try DevicePatchService.restore(receipt: receipt, allowModifiedPatchedFiles: true)
                            message = "RESTORE SUCCESSFUL"
                            log("timer: restore SUCCEEDED")
                        } else {
                            message = "RESTORE SUCCESSFUL — NO ACTIVE JOURNAL"
                            log("timer: NO RECEIPT")
                        }
                    } catch {
                        message = "ERROR — \(error.localizedDescription)"
                        log("timer: restore FAILED: \(error.localizedDescription)")
                    }
                    DispatchQueue.main.async { [self] in
                        self.patchMessage = message.lowercased().contains("successful")
                            ? "FOI DESATIVADO"
                            : message
                        if message.lowercased().contains("successful") {
                            PatchAudioFeedback.originalRestored()
                            self.appliedPatchIDs.remove(pendingID)
                            self.persistAppliedPatchIDs()
                            self.clearTemporaryPatchState()
                        }
                        self.patchOperationBusy = false
                        self.patchTimerActive = false
                        self.pendingPatchID = nil
                        self.pendingPatchName = nil
                        self.activePatchID = nil
                        self.currentTestPatchName = nil
                        self.patchStore.reload()
                        self.stopBackgroundTimer()
                        log("timer: CLEANUP done")
                    }
                }
            }
        }
        bgRunLoop.add(backgroundRunLoopTimer!, forMode: .common)
        log("timer: bg run loop timer started on \(bgRunLoop)")
    }

    private func stopBackgroundTimer() {
        BackgroundKeepAliveManager.shared.endHold(reason: "automatic-cycle")
        backgroundRunLoopTimer?.invalidate()
        backgroundRunLoopTimer = nil
        timerStartDate = nil
        hasApplied = false
        autoApplySucceeded = false
        hasRestored = false
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
    }

    private func recoverExpiredTemporaryPatchIfNeeded() {
        guard !patchOperationBusy,
              let idString = UserDefaults.standard.string(forKey: "temporaryPatchID"),
              let id = UUID(uuidString: idString),
              let deadline = UserDefaults.standard.object(forKey: "temporaryPatchRestoreDeadline") as? Double,
              Date().timeIntervalSince1970 >= deadline,
              let receipt = DevicePatchService.latestReceipt(projectID: id) else { return }

        patchOperationBusy = true
        activePatchID = id
        DevicePatchService.operationQueue.async {
            let succeeded = (try? DevicePatchService.restore(receipt: receipt, allowModifiedPatchedFiles: true)) != nil
            DispatchQueue.main.async {
                if succeeded {
                    self.appliedPatchIDs.remove(id)
                    self.persistAppliedPatchIDs()
                }
                self.patchOperationBusy = false
                self.activePatchID = nil
                self.patchTimerActive = false
                if succeeded { self.clearTemporaryPatchState() }
                self.patchStore.reload()
            }
        }
    }

    private func clearTemporaryPatchState() {
        UserDefaults.standard.removeObject(forKey: "temporaryPatchID")
        UserDefaults.standard.removeObject(forKey: "temporaryPatchRestoreDeadline")
    }

    private func reconnectSavedAirLiftIfNeeded() {
        guard !patchOperationBusy,
              AirLiftPairingStore.shared.hasPairingFile else { return }
        DispatchQueue.global(qos: .utility).async {
            let connected = AirLiftTransport.shared.reconnectSavedPairingIfNeeded()
            DispatchQueue.main.async {
                guard connected else { return }
                // A saved pairing plus an active LocalDevVPN is enough to
                // restore compatibility on the next launch; no second manual
                // pairing action is needed.
                AirLiftPairingStore.shared.markConnectionConfirmedForThisInstallation()
                self.appState.refreshAirLiftConnectionState()
            }
        }
    }

    private func openGame(scheme: String) {
        guard !patchOperationBusy, !patchTimerActive, onlineCatalog.activeID == nil,
              let url = URL(string: "\(scheme)://") else { return }
        DispatchQueue.main.async { [self] in
            log("openGame: opening \(scheme) in manual mode; pendingID=\(String(describing: pendingPatchID))")
            log("openGame: manual mode; no automatic timer will run")
            UIApplication.shared.open(url, options: [:]) { success in
                log("launch: \(scheme) success=\(success)")
            }
        }
    }
}

// Os callbacks permanecem sem efeito para preservar a sequência dos handlers.
private enum PatchAudioFeedback {
    static func bypassActivated() {}
    static func originalRestored() {}
}

/// Self-contained license countdown.
///
/// The countdown used to live in `ContentView`'s own state, so every tick
/// invalidated the whole dashboard (header, patch cards, footer) even though
/// only this text changed. Keeping the clock inside a leaf view limits the
/// redraw to these few characters, which is what makes scrolling smooth while
/// a license is being displayed.
private struct LicenseCountdownLabel: View {
    let expiration: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Self.text(for: expiration, now: context.date))
                .foregroundStyle(Self.color(for: expiration, now: context.date))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    static func text(for expiration: Date?, now: Date) -> String {
        guard let expiration else { return "VITALÍCIA" }
        let remaining = expiration.timeIntervalSince(now)
        guard remaining > 0 else { return "EXPIRADO" }
        let totalSeconds = Int(remaining)
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m \(seconds)s" }
        if hours > 0 { return "\(hours)h \(minutes)m \(seconds)s" }
        if minutes > 0 { return "\(minutes)m \(seconds)s" }
        return "\(seconds)s"
    }

    static func color(for expiration: Date?, now: Date) -> Color {
        guard let expiration else { return AppTheme.secondaryAccent }
        let remaining = expiration.timeIntervalSince(now)
        if remaining < 0 { return AppTheme.rgbRed }
        if remaining < 86_400 { return AppTheme.cyberBlue }
        if remaining < 7 * 86_400 { return AppTheme.rgbRed }
        return AppTheme.gboxGreen
    }
}
