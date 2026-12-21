#!/usr/bin/env python3
"""Static security contract checks for the Filza V5 patch cache and UI."""
from __future__ import annotations

from pathlib import Path
import json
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
    swift_sources = [path.read_text(encoding="utf-8", errors="replace") for path in APP.rglob("*.swift")]
    require(not any(re.search(r"(?<!AppTheme)\.secondaryAccent\b", source) for source in swift_sources),
            "custom secondary accent uses explicit AppTheme qualification in SwiftUI styles")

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
    refresh = between(catalog, "    func refresh(force: Bool = false) async {", "    private func publishCatalog(")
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
    require('isAppDocuments: true' in app_browser
            and 'Text("Documentos")' in app_browser
            and '!isAppDocuments && !hasGranted' in file_browser
            and 'normalizedPath.hasPrefix(documentsRoot + "/")' in file_browser,
            "local Documents folder is listed beside app containers and remains confined to its own app sandbox")

    cleaner_service = read("ThreeOneOSFive/helpers/LimitedCleanerService.swift")
    cleaner_view = read("ThreeOneOSFive/views/CleanerView.swift")
    require('static let allowedRelativeDirectories = ["Library/Caches", "tmp"]' in cleaner_service
            and 'O_NOFOLLOW' in cleaner_service
            and 'rootValidator(root)' in cleaner_service,
            "cleaner stays limited to validated app caches and tmp without following symlinks")
    require('records.reduce(0) { $0 + $1.usage.cacheBytes }' in cleaner_view
            and 'records.reduce(0) { $0 + $1.usage.temporaryBytes }' in cleaner_view
            and 'selectedBundleIDs = Set(records.map(\\.id))' in cleaner_view
            and 'activeAlert = .confirmation' in cleaner_view,
            "cleaner presents measured categories, select-all and a confirmation before deletion")
    require('clipboardActionStrip' in file_browser
            and 'beginPaste(payload)' in file_browser
            and 'onCopy: { prepareTransfer(.copy) }' in file_browser,
            "file manager exposes visible copy/paste controls and preserves explicit copy selection")
    browser_state = read("ThreeOneOSFive/helpers/AppTabNavigationState.swift")
    require('struct FilesTabSession: Equatable, Codable' in browser_state
            and 'struct FileBrowserShortcuts: Equatable, Codable' in browser_state
            and 'struct FileBrowserSavedState: Equatable, Codable' in browser_state
            and 'completeFileProtectionUntilFirstUserAuthentication' in browser_state,
            "file browser tabs and shortcuts persist in protected, codable local state")
    require('shortcuts.wrappedValue.toggleFavorite(currentDestination)' in file_browser
            and 'shortcuts?.wrappedValue.recordRecent(currentDestination)' in file_browser
            and 'FilesTabStrip(session: filesTabSession)' in file_browser,
            "file browser supports favorite/recent folders and shows tab controls on compact layouts")
    require('resolvingSymlinksInPath()' in file_browser
            and 'normalizedPath.hasPrefix(rootPrefix)' in file_browser,
            "restored file-browser paths are confined to their resolved container root")

    view = read("ThreeOneOSFive/ContentView.swift")
    require('navigationButton(title: "Arquivos"' in view
            and 'navigationButton(title: "Limpeza"' in view
            and 'CleanerView()' in view,
            "Files and Cleaner are separate permanent navigation tabs")
    require('case ap = "AP"' in view and 'case .ap: return .ap' in view
            and 'ForEach(GameTab.allCases' in view,
            "AP is a visible game category rendered from GameTab.allCases and mapped to the remote catalog")
    brand_links = read("ThreeOneOSFive/BrandProtection.swift")
    require('Text("TEAM BR")' in view and 'CANAL DO WHATSAPP' in view
            and 'CANAL DO YOUTUBE' in view
            and 'TeamBRLinks.whatsappChannelURL' in view
            and 'TeamBRLinks.youtubeChannelURL' in view
            and 'https://whatsapp.com/channel/0029VbDw3ZTI1rcmrOfRA30t' in brand_links
            and 'https://youtube.com/@canibalmodsoficial?si=PYe9uMgSS1b0dh1E' in brand_links,
            "dashboard uses TEAM BR branding and the newly supplied WhatsApp/YouTube channels")
    require('https://magnataxitstore.nrxx.online' in brand_links
            and 'TeamBRLinks.keyPurchaseURL' in view,
            "home-screen key purchase uses the new TEAM BR website")
    require('SUPORTE NO WHATSAPP' in view
            and 'TeamBRLinks.whatsappSupportPhone' in view
            and 'TeamBRLinks.whatsappSupportURL' in view
            and '+55 66 9275-6046' in brand_links
            and 'https://wa.me/556692756046' in brand_links,
            "home screen displays the supplied WhatsApp support number and opens a direct conversation")
    social_design = read("ThreeOneOSFive/views/DesignSystem.swift")
    require('foregroundStyle(iconColor)' in social_design
            and 'iconColor: Color(red: 0.00, green: 0.92, blue: 0.18)' in view
            and 'iconColor: Color(red: 1.00, green: 0.08, blue: 0.08)' in view,
            "social card glyphs use strong green for WhatsApp and strong red for YouTube")
    require(all(f'navigationButton(title: "{title}"' in view for title in
                ("Arquivos", "Limpeza", "Feedbacks", "Chat", "Perfil"))
            and 'navigationButton(title: "Tutoriais"' not in view
            and 'TutorialsView()' not in view
            and 'navigationButton(title: "Postagens"' not in view
            and 'navigationButton(title: "Verificados"' not in view
            and 'PostsView(' not in view and 'VerifiedView(' not in view
            and 'path: "/posts"' not in view,
            "TEAM BR navigation keeps requested areas and removes Tutorials, Posts and Verified views/routes")
    localized_values = []
    for language in ("en", "vi", "zh-Hans"):
        strings = read(f"ThreeOneOSFive/{language}.lproj/Localizable.strings")
        localized_values.extend(line.partition(" = ")[2] for line in strings.splitlines() if " = " in line)
    require(all("GBOX IOS VIP" not in value for value in localized_values),
            "localized user-facing copy uses TEAM BR instead of the previous app name")
    require('isBusy: onlineCatalog.isRefreshing' not in view and 'LazyVStack(spacing: 10)' in view,
            "background catalog refresh does not dim the whole options list; rows are lazy-rendered")
    category_controls = between(view, "ForEach(GameTab.allCases, id: \\.self)", "if let downloadError = onlineCatalog.downloadError")
    require("pendingPatchID = nil" not in category_controls,
            "changing categories preserves an automatic patch selection")
    require('Text("Patchs")' in view
            and 'CATEGORIAS ONLINE' not in view
            and 'CATEGORÍAS ONLINE' not in view,
            "dashboard heading uses the requested Patchs wording, not Spanish")
    tutorials = read("ThreeOneOSFive/TutorialsView.swift")
    require('navigationButton(title: "Patchs"' in view
            and 'navigationButton(title: "Tutoriais"' not in view
            and 'TutorialsView()' not in view
            and 'withAnimation(.easeInOut(duration: 0.22))' in view,
            "dashboard omits the Tutorials tab while keeping animated navigation and draggable switches")
    require('navigationButton(title: "Arquivos", icon: "folder.fill", page: 2)' in view
            and 'AppDataBrowserView(' in view
            and 'tabSession: $fileBrowserSavedState.tabs' in view
            and 'shortcuts: $fileBrowserSavedState.shortcuts' in view
            and 'FileBrowserStateStore.save(savedState)' in view
            and 'PersonalFilesDirectoryView' not in view,
            "dedicated Files tab opens the app-container browser with persisted tabs and shortcuts")
    require('BrandProtection.channelURL' in tutorials and 'wa.me/5569992126777' not in tutorials,
            "no archived tutorial offer retains the previous WhatsApp contact")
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
        "Use a chave vinculada a este aparelho.", "SUA CHAVE AQUI",
        "Lembrar chave neste dispositivo", "JOGADORES\\nONLINE",
        "Chaves ativas agora na IPA",
        "Seja revendedor", "LICENÇA ATIVA",
        "Chave validada e sincronizada", "HORAS", "SEG",
    ]
    require(all(text in activation for text in portuguese_activation),
            "activation screen labels are translated to Brazilian Portuguese")
    require('TeamBRLinks.keyPurchaseURL' in activation
            and 'BrandProtection.openChannel()' in activation
            and 'Seja revendedor' in activation,
            "activation screen offers the new key-purchase link and the protected official channel")
    require('TeamBRLinks.keyPurchaseURL' in view
            and 'Text("ADQUIRIR CHAVE")' in view,
            "home screen offers direct key purchase")
    policy = read("ThreeOneOSFive/helpers/FilzaLicense.swift")
    require('"/ipa_lock/?app_id=gbox"' in policy
            and '"/check_msg/?app_id=gbox"' in policy,
            "GBOX policy requests are scoped independently with app_id=gbox")
    spanish_activation = [
        "ACCESS PORTAL", "ENTRAR EN FILZA", "Introduce tu key",
        "SUA KEY AQUI", "Recordar key", "ACCEDER AHORA",
        "JUGADORES ONLINE", "Keys activas ahora", "Actualizaciones",
        "LICENCIA ACTIVA", "Key validada y sincronizada", "HOURS", "SEC",
    ]
    require(not any(text in activation for text in spanish_activation),
            "activation screen contains none of the previous Spanish/English labels")
    codemagic = read("codemagic.yaml")
    expected_values = {}
    for name in ("EXPECTED_BUNDLE_ID", "EXPECTED_VERSION", "EXPECTED_BUILD"):
        match = re.search(rf'^\s*{name}:\s*"([^"]+)"\s*$', codemagic, re.MULTILINE)
        expected_values[name] = match.group(1) if match else ""
    expected_bundle_id = expected_values["EXPECTED_BUNDLE_ID"]
    expected_version = expected_values["EXPECTED_VERSION"]
    expected_build = expected_values["EXPECTED_BUILD"]
    require(all(expected_values.values()),
            "CodeMagic pins a non-empty bundle identity, version and build")
    require(f'Text("v{expected_version} Secure")' in view,
            "visible in-app version label matches the update release")
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == expected_bundle_id
            and info.get("CFBundleShortVersionString") == expected_version
            and info.get("CFBundleVersion") == expected_build,
            "source Info.plist matches the expected bundle identity, version and build")
    require(info.get("CFBundleDisplayName") == "$(APP_DISPLAY_NAME)"
            and info.get("CFBundleName") == "$(APP_DISPLAY_NAME)",
            "Info.plist expands the configurable app display name")
    project_settings = read("ThreeOneOSFive.xcodeproj/project.pbxproj")
    require(project_settings.count(f"CURRENT_PROJECT_VERSION = {expected_build};") == 2
            and project_settings.count(f"MARKETING_VERSION = {expected_version};") == 2
            and project_settings.count(f'PRODUCT_BUNDLE_IDENTIFIER = "{expected_bundle_id}";') == 2,
            "both Xcode configurations generate the expected bundle identity and version/build")
    xcode_name_defaults = re.findall(
        r'^\s*APP_DISPLAY_NAME\s*=\s*"([^"]+)";\s*$', project_settings, re.MULTILINE
    )
    codemagic_name_defaults = re.findall(
        r'^\s*APP_DISPLAY_NAME:\s*"([^"]+)"\s*$', codemagic, re.MULTILINE
    )
    require(len(xcode_name_defaults) == 2
            and all(name.strip() for name in xcode_name_defaults)
            and project_settings.count('INFOPLIST_KEY_CFBundleDisplayName = "$(APP_DISPLAY_NAME)";') == 2
            and project_settings.count('INFOPLIST_KEY_CFBundleName = "$(APP_DISPLAY_NAME)";') == 2
            and len(codemagic_name_defaults) == 1
            and bool(codemagic_name_defaults[0].strip())
            and 'APP_DISPLAY_NAME="$APP_DISPLAY_NAME"' in codemagic
            and '"$DISPLAY_NAME" = "$APP_DISPLAY_NAME"' in codemagic,
            "any non-empty APP_DISPLAY_NAME drives Xcode and CodeMagic identity validation")
    settings_view = read("ThreeOneOSFive/views/SettingsView.swift")
    require("iOS 27 ou superior: certificado pago obrigatório." in view
            and "iOS 27 ou superior: certificado pago obrigatório." in settings_view,
            "iOS 27 paid-certificate notice appears on the home screen and in Settings")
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

    icon_catalog = APP / "Assets.xcassets/AppIcon.appiconset/Contents.json"
    icon_entries = json.loads(icon_catalog.read_text(encoding="utf-8"))["images"]
    catalog_complete = all((icon_catalog.parent / entry["filename"]).is_file() for entry in icon_entries)
    icon_path = APP / "Assets.xcassets/AppIcon.appiconset/BrandIcon-ios-marketing-1024x1024@1x.png"
    mark_path = APP / "REALExternalMark.png"
    require(catalog_complete and icon_path.is_file() and mark_path.is_file(),
            "all AppIcon catalog files and required application artwork are present")
    logo_path = APP / "Assets.xcassets/TeamBRLogo.imageset/TeamBRLogo.jpg"
    logo_catalog = APP / "Assets.xcassets/TeamBRLogo.imageset/Contents.json"
    require(logo_path.is_file() and json.loads(logo_catalog.read_text(encoding="utf-8"))
            and 'Image("TeamBRLogo")' in design,
            "the supplied TEAM BR logo is bundled and used by the shared app mark")
    background_path = APP / "Assets.xcassets/TeamBRBackdrop.imageset/TeamBRBackdrop.jpeg"
    background_catalog = APP / "Assets.xcassets/TeamBRBackdrop.imageset/Contents.json"
    backdrop = read("ThreeOneOSFive/helpers/AnimatedHyperBackdrop.swift")
    require(background_path.is_file() and json.loads(background_catalog.read_text(encoding="utf-8"))
            and 'Image("TeamBRBackdrop")' in backdrop
            and "Color.black.opacity(0.22)" in backdrop,
            "the supplied TEAM BR vertical art is bundled as a readable app backdrop")
    catalog_source = read("ThreeOneOSFive/helpers/FilzaLicense.swift")
    require("imageURLValue(in: o)" in catalog_source
            and '"image_url"' in catalog_source
            and '"thumbnail_url"' in catalog_source,
            "catalog item parsing accepts common product-image field names")
    require("resolvedURL(for: rawValue)" in design
            and 'https://uploads.gboxiosvip.com.br/' in design
            and '"User-Agent"' in design,
            "product thumbnails normalize site-relative URLs and load with explicit image headers")
    print("Security source audit completed.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print("FAIL:", exc, file=sys.stderr)
        raise SystemExit(1)
