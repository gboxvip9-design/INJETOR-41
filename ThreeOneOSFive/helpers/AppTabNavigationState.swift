import Foundation

enum AppSection: Int, CaseIterable, Identifiable {
    case home
    case files
    case patches
    case cleaner
    case wallpapers

    var id: Int { rawValue }
}

enum WallpaperFeatureSupportPolicy {
    static func isSupported(major: Int) -> Bool {
        switch major {
        case 17, 18, 26, 27:
            return true
        default:
            return false
        }
    }
}

struct FeatureVisibility: Equatable {
    static let cleanerStorageKey = "feature.cleaner.enabled"
    static let wallpapersStorageKey = "feature.wallpapers.enabled"

    let cleanerEnabled: Bool
    let wallpapersEnabled: Bool
    let wallpapersSupported: Bool

    init(
        cleanerEnabled: Bool,
        wallpapersEnabled: Bool,
        wallpapersSupported: Bool = true
    ) {
        self.cleanerEnabled = cleanerEnabled
        self.wallpapersEnabled = wallpapersEnabled
        self.wallpapersSupported = wallpapersSupported
    }

    var visibleSections: [AppSection] {
        AppSection.allCases.filter(isVisible)
    }

    func isVisible(_ section: AppSection) -> Bool {
        switch section {
        case .home, .patches:
            return true
        case .files, .cleaner, .wallpapers:
            return false
        }
    }
}

struct AppTabNavigationState: Equatable {
    private(set) var selectedTab: Int
    private(set) var filesTabs: FilesTabSession

    init(
        selectedTab: Int = 0,
        filesNavigationPath: [FileBrowserDestination] = []
    ) {
        self.selectedTab = selectedTab
        var session = FilesTabSession()
        session.setActiveNavigationPath(filesNavigationPath)
        filesTabs = session
    }

    mutating func select(_ tab: Int) {
        selectedTab = tab
    }

    mutating func setFilesNavigationPath(_ path: [FileBrowserDestination]) {
        filesTabs.setActiveNavigationPath(path)
    }

    var filesNavigationPath: [FileBrowserDestination] {
        filesTabs.activeTab?.navigationPath ?? []
    }

    mutating func setFilesTabs(_ session: FilesTabSession) {
        filesTabs = session
    }

    mutating func reconcileSelection(with visibility: FeatureVisibility) {
        guard let selectedSection = AppSection(rawValue: selectedTab),
              visibility.isVisible(selectedSection) else {
            selectedTab = AppSection.home.rawValue
            return
        }
    }
}

struct FileBrowserDestination: Hashable, Codable {
    let containerPath: String
    let startPath: String
    let title: String
    let bundleID: String?
    var isAppDocuments: Bool = false
}

struct FilesTabState: Identifiable, Equatable, Codable {
    let id: UUID
    var customTitle: String?
    var navigationPath: [FileBrowserDestination]

    func displayTitle(defaultTitle: String) -> String {
        customTitle ?? navigationPath.last?.title ?? defaultTitle
    }

    var currentPath: String? {
        navigationPath.last?.startPath
    }
}

struct FilesTabSession: Equatable, Codable {
    private(set) var tabs: [FilesTabState]
    private(set) var selectedTabID: UUID

    init(initialTabID: UUID = UUID()) {
        tabs = [FilesTabState(id: initialTabID, customTitle: nil, navigationPath: [])]
        selectedTabID = initialTabID
    }

    var activeTab: FilesTabState? {
        tabs.first { $0.id == selectedTabID }
    }

    mutating func setActiveNavigationPath(_ path: [FileBrowserDestination]) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedTabID }) else { return }
        tabs[index].navigationPath = path
    }

    mutating func openTab(
        id: UUID = UUID(),
        navigationPath: [FileBrowserDestination] = []
    ) {
        tabs.append(FilesTabState(id: id, customTitle: nil, navigationPath: navigationPath))
        selectedTabID = id
    }

    mutating func selectTab(_ id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        selectedTabID = id
    }

    mutating func renameTab(_ id: UUID, to name: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        tabs[index].customTitle = trimmed.isEmpty ? nil : trimmed
    }

    mutating func closeTab(_ id: UUID, replacementID: UUID = UUID()) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if tabs.count == 1 {
            tabs = [FilesTabState(id: replacementID, customTitle: nil, navigationPath: [])]
            selectedTabID = replacementID
            return
        }

        tabs.remove(at: index)
        if selectedTabID == id {
            selectedTabID = tabs[min(index, tabs.count - 1)].id
        }
    }

    mutating func closeOtherTabs(keeping id: UUID) {
        guard let keptTab = tabs.first(where: { $0.id == id }) else { return }
        tabs = [keptTab]
        selectedTabID = id
    }
}

struct FileBrowserShortcuts: Equatable, Codable {
    private(set) var favorites: [FileBrowserDestination] = []
    private(set) var recent: [FileBrowserDestination] = []

    mutating func toggleFavorite(_ destination: FileBrowserDestination) {
        if let index = favorites.firstIndex(of: destination) {
            favorites.remove(at: index)
        } else {
            favorites.insert(destination, at: 0)
        }
    }

    mutating func removeFavorite(_ destination: FileBrowserDestination) {
        favorites.removeAll { $0 == destination }
    }

    mutating func recordRecent(_ destination: FileBrowserDestination) {
        recent.removeAll { $0 == destination }
        recent.insert(destination, at: 0)
        if recent.count > 12 { recent = Array(recent.prefix(12)) }
    }

    func isFavorite(_ destination: FileBrowserDestination) -> Bool {
        favorites.contains(destination)
    }
}

struct FileBrowserSavedState: Equatable, Codable {
    var tabs = FilesTabSession()
    var shortcuts = FileBrowserShortcuts()
}

enum FileBrowserStateStore {
    private static let filename = "browser-state.json"

    static func load() -> FileBrowserSavedState {
        guard let url = stateURL(),
              let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(FileBrowserSavedState.self, from: data) else {
            return FileBrowserSavedState()
        }
        return state
    }

    static func save(_ state: FileBrowserSavedState) {
        guard let url = stateURL(),
              let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var protectedURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? protectedURL.setResourceValues(values)
    }

    private static func stateURL() -> URL? {
        guard let support = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let directory = support.appendingPathComponent(".file-browser-state", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: directory.path
        )
        return directory.appendingPathComponent(filename)
    }
}
