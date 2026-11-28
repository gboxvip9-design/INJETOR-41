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
    private var enabledIDs: Set<String> = []

    private let cacheDir: URL
    private var refreshInFlight = false
    private var readyFilenames: Set<String> = []
    private var inFlightDownloads: [String: Task<URL?, Never>] = [:]

    init() {
        cacheDir = (try? PatchProjectLibrary.packageRootURL())
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(".fp-session", isDirectory: true)
                .appendingPathComponent(".packages", isDirectory: true)
    }

    // MARK: - Load catalog

    /// Publishes current catalog metadata without downloading every package.
    /// Downloads are authenticated and lazy, on the user's selection.
    func refresh() async {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        isRefreshing = true
        downloadError = nil
        defer {
            refreshInFlight = false
            isRefreshing = false
        }
        let result = await FilzaLicense.fetchCatalog()
        if let catalog = result.catalog {
            publishCatalog(catalog.items)
        } else {
            items = []
            downloadError = result.failureMessage
        }
        PatchProjectStore.shared.reload()
    }

    private func publishCatalog(_ incoming: [FilzaLicense.CatalogItem]) {
        // Each catalog refresh carries fresh short-lived download tokens. Always
        // publish the response so updated SHA-256 values and URLs replace stale data.
        items = incoming
    }

    private func filename(for item: FilzaLicense.CatalogItem) -> String {
        item.localFilename
    }

    /// Reuses a prefetch task when the user taps an item that is already being
    /// downloaded. Cache decryption and validation run away from the UI thread.
    private func ensureDownloaded(_ item: FilzaLicense.CatalogItem) async -> URL? {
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
            return destination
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
        if result != nil {
            readyFilenames.insert(filename)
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
            self?.enabledIDs = ids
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

            if await self.ensureDownloaded(item) == nil {
                message = "ERRO — NÃO FOI POSSÍVEL VALIDAR O DOWNLOAD. TENTE NOVAMENTE."
            } else {
                selectedID = await Task.detached(priority: .userInitiated) {
                    PatchProjectLibrary.load()
                        .first(where: { $0.packageURL.lastPathComponent == item.localFilename && $0.project != nil })?.uniqueID
                }.value
                if selectedID == nil {
                    message = "ERRO — PATCH BAIXADO, MAS AINDA NÃO ESTÁ PRONTO."
                }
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
            if !wasOn {
                packageReady = await self.ensureDownloaded(item) != nil
            }

            if !packageReady {
                message = "ERRO — NÃO FOI POSSÍVEL VALIDAR O DOWNLOAD. TENTE NOVAMENTE."
            } else {
                let result = await Task.detached(priority: .userInitiated) { () -> (String, Bool, Set<String>) in
                    var restored = Set<String>()
                    do {
                        if wasOn {
                            if let lib = PatchProjectLibrary.load().first(where: { $0.packageURL.lastPathComponent == filename }),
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
                            .first(where: { $0.packageURL.lastPathComponent == filename }),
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
