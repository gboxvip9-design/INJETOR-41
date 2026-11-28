#!/usr/bin/env python3
"""Static security contract checks for the Filza V5 patch cache and UI."""
from __future__ import annotations

from pathlib import Path
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "ThreeOneOSFive"


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)
    print("PASS:", message)


def between(source: str, start: str, end: str) -> str:
    i = source.find(start)
    if i < 0:
        raise ValueError("missing source marker: " + start)
    j = source.find(end, i + len(start))
    if j < 0:
        raise ValueError("missing source marker: " + end)
    return source[i:j]


def main() -> int:
    project = read("ThreeOneOSFive/helpers/PatchProjectLibrary.swift")
    crypto = between(project, "enum PatchAtRestCrypto", "struct PatchLibraryItem")
    save = between(project, "    static func save(", "    static func installImportedPackage(")
    ensure = between(project, "    static func ensureProtectedAtRest(", "    static func save(")
    load = between(project, "    static func load(", "    private static func migrateOpaqueCatalogURLIfNeeded(")

    require('AES.GCM.seal(data, using: try key(), authenticating: Data(filename.utf8))' in crypto,
            "cache payloads use authenticated AES-GCM with filename-bound AAD")
    require('AES.GCM.open(box, using: try key(), authenticating: Data(filename.utf8))' in crypto,
            "cache reads authenticate ciphertext and reject tampering or renamed files")
    require('result.append(combined)' in crypto and 'private static let magic = Data("FPENC1\\0".utf8)' in crypto,
            "encrypted files use the explicit FPENC1 AES-GCM envelope")
    require('PatchAtRestCrypto.seal(data, filename: destination.lastPathComponent)' in save
            and '.completeFileProtection' in save,
            "every saved local package is encrypted before atomic, file-protected write")
    require('try ensureProtectedAtRest(at: url, fileManager: fileManager)' in load
            and 'if !isProtectedAtRest(at: url)' in load
            and 'try? fileManager.removeItem(at: url)' in load,
            "legacy plaintext is encrypted before use or deleted on migration failure")
    imported = between(project, "    static func installImportedPackage(", "    static func delete(")
    require('previousData.write' not in imported and '_ = try? save(' in imported,
            "failed package replacement restores the previous item only through encrypted save")
    require('for: .applicationSupportDirectory' in project
            and 'appendingPathComponent(".fp-session"' in project
            and 'appendingPathComponent(".packages"' in project
            and 'values.isHidden = true' in project,
            "package cache is persistent in hidden Application Support, not tmp/Documents")

    catalog = read("ThreeOneOSFive/helpers/PatchCatalogStore.swift")
    catalog_exists = between(catalog, "    private nonisolated static func isValidCachedPackage(at url: URL) -> Bool {", "    private static func normalizedCategory(")
    require('ensureProtectedAtRest(at: url)' in catalog_exists
            and 'readPackage(at: url)' in catalog_exists,
            "remote catalog only reports a cache ready after protected read succeeds")
    refresh = between(catalog, "    func refresh() async {", "    private func publishCatalog(")
    require("PatchProjectStore.shared.reload()" in refresh
            and "fetchCatalog" in refresh
            and "publishCatalog(" in refresh,
            "catalog refresh fetches the authenticated site catalog while keeping package downloads lazy")
    store_source = read("ThreeOneOSFive/helpers/PatchProjectStore.swift")
    require("installBundledOfficialPatches" not in store_source
            and "loadBundledItem" not in project
            and "retiredBundledNames" in project,
            "old IPA patches are not installed and their prior cache names are purged")

    license = read("ThreeOneOSFive/helpers/FilzaLicense.swift")
    cache_name = between(license, "        static func cacheFilename(", "        var localFilename")
    require('SHA256.hash(data: source)' in cache_name and '.r7v' in cache_name
            and 'catalogID' in cache_name and 'remoteFilename' in cache_name,
            "local .r7v filenames are stable opaque SHA-256 names, not server titles")

    license_catalog = between(license, "    static func fetchCatalog()", "    private static func openTransport(")
    license_download = between(license, "    static func downloadItem(", "    // MARK: - Active Keys Counter")
    require('X-Filza-Device' in license_catalog and 'X-Filza-Device' in license_download
            and 'failureMessage' in license_catalog and 'HTTP \\(http.statusCode)' in license_catalog,
            "client sends device binding for reseller keys and reports catalog authorization failures")
    require('uploads.gboxiosvip.com.br/api/v1' in license
            and 'validar_key.php' in license
            and 'Data("FPT1".utf8)' in license
            and 'Telegram' not in license,
            "client keeps the existing key API and uses the GBOX Patch Hub for FPT1 downloads, without Telegram")

    workspace = read("ThreeOneOSFive/helpers/PatchWorkspaceService.swift")
    require('removeItem(at: url)' in workspace
            and not re.search(r'createDirectory|write\s*\(|synchronizeWorkspace|snapshotWorkspace|documentsRootURL', workspace),
            "workspace compatibility service only removes legacy data; it cannot create plaintext workspaces")
    store = read("ThreeOneOSFive/helpers/PatchProjectStore.swift")
    require('PatchProjectLibrary.purgeLegacyBundledArtifacts()' in store
            and 'PatchWorkspaceService.clearWorkspaceArtifacts' in project,
            "legacy plaintext workspace folders are removed during app startup")
    project_views = read("ThreeOneOSFive/views/PatchProjectsView.swift")
    require('workspaceURL' not in project_views and 'synchronizeWorkspace' not in project_views,
            "patch UI has no workspace path/link and applies from the in-memory model")
    app_browser = read("ThreeOneOSFive/views/AppDataBrowserView.swift")
    require('workspaceURL' not in app_browser and 'documentsRootURL' not in app_browser,
            "app-data browser does not expose a plaintext workspace route")
    file_browser = read("ThreeOneOSFive/views/FileBrowserView.swift")
    require('.workspaces' in file_browser and '.fp-session' in file_browser and 'pathComponents.contains' in file_browser,
            "file browser hides internal cache paths and blocks legacy workspace deep links")

    view = read("ThreeOneOSFive/ContentView.swift")
    require('case ap = "AP"' in view and 'case .ap: return .ap' in view
            and 'ForEach(GameTab.allCases' in view,
            "AP is a visible game category rendered from GameTab.allCases and mapped to the remote catalog")
    require('GBOX IOS VIP' in view and 'CANAL DO WHATSAPP' in view
            and 'CANAL DO YOUTUBE' in view
            and '0029VbC4Nlc2ER6YstkeMR38' in view
            and 'gboxiosvip' in view.lower(),
            "dashboard uses GBox branding and exposes the official social channels")
    require('isBusy: onlineCatalog.isRefreshing' not in view and 'LazyVStack(spacing: 10)' in view,
            "background catalog refresh does not dim the whole options list; rows are lazy-rendered")
    category_controls = between(view, "ForEach(GameTab.allCases, id: \\.self)", "let remoteItems = remoteCatalogItems")
    require("pendingPatchID = nil" not in category_controls,
            "changing categories preserves an automatic patch selection")
    require('Text("Patchs")' in view
            and 'CATEGORIAS ONLINE' not in view
            and 'CATEGORÍAS ONLINE' not in view,
            "dashboard heading uses the requested Patchs wording, not Spanish")
    tutorials = read("ThreeOneOSFive/TutorialsView.swift")
    require('navigationButton(title: "Patchs"' in view
            and 'navigationButton(title: "Tutoriais"' in view
            and 'TutorialsView()' in view
            and 'withAnimation(.easeInOut(duration: 0.22))' in view,
            "dashboard restores the bottom Patches/Tutorials navigation without swipe gestures over draggable switches")
    require('videoID: "ldIFZy8wYYM"' in tutorials
            and 'Link(destination: url)' in tutorials
            and 'www.youtube.com/watch?v=' in tutorials
            and 'Abrir tutorial oficial no YouTube' in tutorials
            and 'Tutorial oficial GBOX' in tutorials,
            "tutorial page opens the requested YouTube video externally")
    require('Text("v5.0.12 Secure")' in view,
            "visible in-app version label matches the update release")
    manual_guidance = "Entre no jogo até 40%, volte aqui e ative o patch escolhido e retorne ao jogo. Espere chegar ao lobby, volte aqui e desative o patch escolhido e então retorne ao jogo."
    require(manual_guidance in view,
            "manual mode shows the requested Portuguese 40%-to-lobby instructions")
    activation = read("ThreeOneOSFive/helpers/LicenseActivationView.swift")
    require('verseCard' in activation
            and 'Peça a Deus que abençoe os seus planos, e eles darão certo.' in activation
            and 'PROVÉRBIOS 16:3' in activation,
            "original Portuguese Proverbs 16:3 verse card is present on the activation screen")
    portuguese_activation = [
        "ACESSO DE LICENÇA", "ACESSAR PAINEL",
        "Use a licença vinculada a este dispositivo.", "SUA CHAVE AQUI",
        "Lembrar chave neste dispositivo", "JOGADORES\\nONLINE",
        "Chaves ativas agora na IPA",
        "Canal oficial de atualizações", "LICENÇA ATIVA",
        "Chave validada e sincronizada", "HORAS", "SEG",
    ]
    require(all(text in activation for text in portuguese_activation),
            "activation screen labels are translated to Brazilian Portuguese")
    spanish_activation = [
        "ACCESS PORTAL", "ENTRAR EN FILZA", "Introduce tu key",
        "SUA KEY AQUI", "Recordar key", "ACCEDER AHORA",
        "JUGADORES ONLINE", "Keys activas ahora", "Actualizaciones",
        "LICENCIA ACTIVA", "Key validada y sincronizada", "HOURS", "SEC",
    ]
    require(not any(text in activation for text in spanish_activation),
            "activation screen contains none of the previous Spanish/English labels")
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    require(info.get("CFBundleShortVersionString") == "5.0.12"
            and info.get("CFBundleVersion") == "20",
            "source Info.plist has the GBOX IOS VIP bundle identity and required version/build")
    project_settings = read("ThreeOneOSFive.xcodeproj/project.pbxproj")
    require(project_settings.count("CURRENT_PROJECT_VERSION = 20;") == 2
            and project_settings.count("MARKETING_VERSION = 5.0.12;") == 2,
            "both Xcode configurations generate the new version/build")
    require("TutorialsView.swift in Sources" in project_settings
            and "Tutorials folder in Resources" not in project_settings,
            "Xcode compiles the embedded YouTube TutorialsView without local tutorial resources")
    require("OfficialPatchContainer.swift" not in project_settings
            and "OfficialPatches" not in project_settings
            and ".mfp" not in view
            and "remoteCatalogItems" in view
            and "filteredLocalItems" not in view,
            "Xcode and the patch screen contain no bundled packages and use the remote catalog only")
    design = read("ThreeOneOSFive/views/DesignSystem.swift")
    require('DragGesture(minimumDistance: 4)' in design
            and 'Arraste para a esquerda' in design
            and 'Arraste para a direita' in design,
            "patch cards retain a real draggable switch")

    anti = read("ThreeOneOSFive/helpers/AntiCrack.swift")
    resource_tests = read("tools/validate_ipa_resources.py")
    require('signatureOffset' in anti
            and '["mov", "mp4", "m4v"].contains(mediaType) ? 4 : 0' in anti,
            "integrity check recognizes ISO-BMFF video ftyp at offset 4")
    require('bundleID == "com.apple.mobile.MobileHouseArrest"' in anti
            and 'Bundle ID divergente — bloqueando interface protegida' in anti
            and 'return appContainerIsValid && canonicalBrand' in anti
            and 'if !resourcesMatch' in anti
            and 'diferenças não bloqueiam a instalação' in anti,
            "a changed Bundle ID is blocked, while normalized media cannot trigger a false startup block")
    require('APPROVED_TUTORIAL_SHA256' in resource_tests
            and 'criticalFiles' in anti
            and 'FileHandle(forReadingFrom: resolvedURL)' in anti,
            "resource audit remains available while tutorial media is hosted by YouTube")

    icon_path = APP / "Assets.xcassets/AppIcon.appiconset/BrandIcon-ios-marketing-1024x1024@1x.png"
    mark_path = APP / "REALExternalMark.png"
    require(icon_path.is_file() and mark_path.is_file()
            and (APP / "GBoxMark.jpg").is_file(),
            "GBox artwork is present in the AppIcon catalog, header mark, and app resources")
    print("Security source audit completed.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print("FAIL:", exc, file=sys.stderr)
        raise SystemExit(1)
