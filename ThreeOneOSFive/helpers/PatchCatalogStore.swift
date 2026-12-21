import Foundation
import SwiftUI

/// Store for the patch-card UI and authenticated online catalog.
///
/// The Patch Hub is the sole source of selectable patches in this test build.
/// Metadata is fetched remotely and packages are downloaded only on selection,
/// then stored in the protected local cache for application.
@MainActor
final class PatchCatalogStore: ObservableObject {
    static let shared = PatchCatalogStore()
    @Published var items: [FilzaLicense.CatalogItem] = []
    @Published var downloadError: String? = nil
    @Published var activeID: String?
    @Published private(set) var isRefreshing = false
    @Published private var enabledIDs: Set<String> = []
    private var enabledStateSyncGeneration: UInt64 = 0

    private let cacheDir: URL
    private var lastRefreshAt: Date?
    private var refreshInFlight = false
    private var readyFilenames: Set<String> = []
    private var inFlightDownloads: [String: Task<Result<URL, PatchDownloadError>, Never>] = [:]

    init() {
        cacheDir = (try? PatchProjectLibrary.packageRootURL())
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(".fp-session", isDirectory: true)
                .appendingPathComponent(".packages", isDirectory: true)
    }

    // MARK: - Load catalog

    /// Publishes current catalog metadata without downloading every package.
    /// Downloads are authenticated and lazy, on the user's selection.
    func refresh(force: Bool = false) async {
        // `onAppear` and the scene becoming active both fire at launch; without
        // this guard the catalog was fetched twice back to back.
        if !force, !items.isEmpty, let lastRefreshAt,
           Date().timeIntervalSince(lastRefreshAt) < 20 {
            return
        }
        guard !refreshInFlight else { return }
        refreshInFlight = true
        lastRefreshAt = Date()
        isRefreshing = true
        downloadError = nil
        defer {
            refreshInFlight = false
            isRefreshing = false
        }
        let result = await FilzaLicense.fetchCatalog()
        if let catalog = result.catalog {
            let changed = publishCatalog(catalog.items)
            // The first launch sync may run before the remote catalog exists.
            // Reconcile again after catalog metadata is available so persisted
            // device journals can be mapped back to their visible cards.
            syncEnabledStates()
            if changed {
                // Only rescan the package folder when the catalog really changed:
                // decrypting every cached package on each periodic refresh was
                // causing visible hitches.
                PatchProjectStore.shared.reload()
            }
        } else {
            // Keep the cards that are already on screen. A temporary server
            // failure must not blank the whole library.
            downloadError = result.failureMessage
            if items.isEmpty {
                PatchProjectStore.shared.reload()
            }
        }
    }

    /// Publishes the response only when something actually changed, so a
    /// periodic refresh does not rebuild every card on screen.
    @discardableResult
    private func publishCatalog(_ incoming: [FilzaLicense.CatalogItem]) -> Bool {
        guard incoming.map(\.fingerprint) != items.map(\.fingerprint) else { return false }
        items = incoming
        return true
    }

    private func filename(for item: FilzaLicense.CatalogItem) -> String {
        item.localFilename
    }

    /// Reuses a prefetch task when the user taps an item that is already being
    /// downloaded. Cache decryption and validation run away from the UI thread.
    private func ensureDownloaded(_ item: FilzaLicense.CatalogItem) async -> Result<URL, PatchDownloadError> {
        let filename = filename(for: item)
        let destination = cacheDir.appendingPathComponent(filename)

        if let existing = inFlightDownloads[item.id] {
            return await existing.value
        }

        let validCache = await Task.detached(priority: .utility) {
            Self.isValidCachedPackage(at: destination)
        }.value
        if validCache {
            readyFilenames.insert(filename)
            return .success(destination)
        }

        // Re-check after the asynchronous disk validation: another caller may
        // have started or completed the download while this task was suspended.
        if let existing = inFlightDownloads[item.id] {
            return await existing.value
        }

        let task = Task.detached(priority: .userInitiated) {
            await FilzaLicense.downloadItem(item)
        }
        inFlightDownloads[item.id] = task
        let result = await task.value
        inFlightDownloads[item.id] = nil
        if case .success(let url) = result {
            readyFilenames.insert(url.lastPathComponent)
        }
        return result
    }

    private nonisolated static func isValidCachedPackage(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        do {
            // Migrate legacy plaintext cache entries, then verify encryption,
            // authentication, and package structure before treating them as ready.
            try PatchProjectLibrary.ensureProtectedAtRest(at: url)
            let data = try PatchProjectLibrary.readPackage(at: url)
            _ = try PatchPackageCodec.inspect(data)
            return true
        } catch {
            try? FileManager.default.removeItem(at: url)
            return false
        }
    }

    private static func normalizedCategory(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !raw.isEmpty else {
            return nil
        }
        let aliases = [
            "HOLOGRAMA": "HOLOGRAMAS",
            "TEXTURA": "TEXTURAS",
            "OUTRO": "OUTROS",
            "PATCH": "OUTROS",
            "PATCHS": "OUTROS"
        ]
        return aliases[raw] ?? raw
    }

    // MARK: - Enabled state (persisted per item id)

    func isEnabled(_ item: FilzaLicense.CatalogItem) -> Bool {
        enabledIDs.contains(item.id)
    }

    /// Clears the in-memory catalog state immediately after a full reset.
    /// The journals are already restored on disk; without this explicit clear,
    /// the old card could remain visually marked as active until a later sync.
    func clearEnabledStates() {
        activeID = nil
        enabledIDs.removeAll()
    }

    func syncEnabledStates() {
        enabledStateSyncGeneration &+= 1
        let generation = enabledStateSyncGeneration
        let catalog = items
        Task { [weak self] in
            let ids = await Task.detached(priority: .utility) {
                let libraries = PatchProjectLibrary.load()
                let pending = Set(DevicePatchService.pendingReceipts().map(\.projectID))
                return Set(catalog.compactMap { item -> String? in
                    guard let library = libraries.first(where: { $0.packageURL.lastPathComponent == item.localFilename }),
                          pending.contains(library.uniqueID) || pending.contains(library.id) else { return nil }
                    return item.id
                })
                }.value
            guard let self, self.enabledStateSyncGeneration == generation else { return }
            self.enabledIDs = ids
        }
    }

    // MARK: - Download only (automatic selection)

    func downloadOnly(_ item: FilzaLicense.CatalogItem, onMain: @escaping (String, UUID?) -> Void) {
        guard activeID == nil else {
            onMain("Aguarde o patch atual terminar.", nil)
            return
        }
        activeID = item.id

        Task { [weak self] in
            guard let self else { return }
            var message = "PATCH BAIXADO — PRONTO PARA SELECIONAR"
            var selectedID: UUID?

            switch await self.ensureDownloaded(item) {
            case .success(let url):
                selectedID = await Task.detached(priority: .userInitiated) {
                    PatchProjectLibrary.load()
                        .first(where: { $0.packageURL == url && $0.project != nil })?.uniqueID
                }.value
                if selectedID == nil {
                    message = "ERRO — PATCH BAIXADO, MAS AINDA NÃO ESTÁ PRONTO."
                }
            case .failure(let error):
                message = "ERRO — \(error.localizedDescription)"
            }

            self.activeID = nil
            onMain(message, selectedID)
        }
    }

    // MARK: - Toggle apply / restore

    func toggle(_ item: FilzaLicense.CatalogItem, onMain: @escaping (String) -> Void) {
        guard activeID == nil else {
            onMain("Aguarde o patch atual terminar.")
            return
        }
        let wasOn = isEnabled(item)
        activeID = item.id
        let filename = item.localFilename
        let itemID = item.id
        let categoryKey = Self.normalizedCategory(item.cat)
        let sameCategoryPeers = categoryKey.map { selectedCategory in
            items.filter { candidate in
                candidate.id != item.id && Self.normalizedCategory(candidate.cat) == selectedCategory
            }
        } ?? []

        Task { [weak self] in
            guard let self else { return }
            var message: String
            var resultOn = wasOn
            var restoredPeerIDs = Set<String>()
            var packageReady = wasOn
            var packageURL: URL?
            var downloadFailure: PatchDownloadError?
            if !wasOn {
                switch await self.ensureDownloaded(item) {
                case .success(let url):
                    packageReady = true
                    packageURL = url
                case .failure(let error):
                    packageReady = false
                    downloadFailure = error
                }
            }

            if !packageReady {
                message = downloadFailure.map { "ERRO — \($0.localizedDescription)" }
                    ?? "ERRO — NÃO FOI POSSÍVEL VALIDAR O DOWNLOAD. TENTE NOVAMENTE."
            } else {
                let lookupName = packageURL?.lastPathComponent ?? filename
                let result = await Task.detached(priority: .userInitiated) { () -> (String, Bool, Set<String>) in
                    var restored = Set<String>()
                    do {
                        if wasOn {
                            if let lib = PatchProjectLibrary.load().first(where: { $0.packageURL.lastPathComponent == lookupName }),
                               let receipt = DevicePatchService.latestReceipt(projectID: lib.uniqueID) {
                                try DevicePatchService.restore(receipt: receipt, allowModifiedPatchedFiles: true)
                                return ("CONCLUÍDO", false, restored)
                            }
                            return ("DESATIVADO — NENHUM PATCH ATIVO", false, restored)
                        }

                        let libraries = PatchProjectLibrary.load()
                        let peerProjectIDs = Set(sameCategoryPeers.compactMap { peer in
                            libraries.first(where: { $0.packageURL.lastPathComponent == peer.localFilename })?.uniqueID
                        })
                        if !peerProjectIDs.isEmpty {
                            let recovery = DevicePatchService.restorePendingOriginals(
                                reconnect: true,
                                projectIDs: peerProjectIDs
                            )
                            guard recovery.failures.isEmpty, recovery.remainingIDs.isEmpty else {
                                throw PatchPackageError.restoreFailed
                            }
                            restored.formUnion(sameCategoryPeers.map(\.id))
                        }

                        guard let library = PatchProjectLibrary.load()
                            .first(where: { $0.packageURL.lastPathComponent == lookupName }),
                              var project = library.project else {
                            return ("ERRO — O PATCH AINDA NÃO ESTÁ PRONTO. TENTE NOVAMENTE.", false, restored)
                        }
                        project.id = library.uniqueID
                        _ = try DevicePatchService.apply(project: project)
                        return ("CONCLUÍDO", true, restored)
                    } catch {
                        return ("ERRO — \(error.localizedDescription)", wasOn, restored)
                    }
                }.value
                message = result.0
                resultOn = result.1
                restoredPeerIDs = result.2
            }

            for peerID in restoredPeerIDs { self.enabledIDs.remove(peerID) }
            if resultOn { self.enabledIDs.insert(itemID) }
            else { self.enabledIDs.remove(itemID) }
            self.activeID = nil
            onMain(message)
        }
    }

    // MARK: - AFC Fallback Accessors
    // Used by KernelExploit.run() when falling back to AFC on iOS 27+.

    func currentPatchData() -> Data? {
        guard let item = items.first(where: { readyFilenames.contains($0.localFilename) }) ?? items.first else { return nil }
        let localURL = cacheDir.appendingPathComponent(item.localFilename)
        return try? PatchProjectLibrary.readPackage(at: localURL)
    }

    func currentPatchName() -> String? {
        guard let item = items.first(where: { readyFilenames.contains($0.localFilename) }) ?? items.first else { return nil }
        return item.name
    }
}
