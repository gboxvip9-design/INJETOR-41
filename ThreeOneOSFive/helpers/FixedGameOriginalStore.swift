import Foundation

/// Original de segurança do único jogo FF suportado por esta IPA.
///
/// Os dois arquivos são opcionais no bundle: quando `Originals/ff_normal_original`
/// não estiver presente, a restauração direta fica desativada em vez de gravar
/// conteúdo inválido no container do jogo.
enum FixedGameOriginalStore {
    private static let assets: [String: (bundleID: String, relativePath: String)] = [
        "ff_normal_original": (
            "com.dts.freefireth",
            "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D"
        ),
    ]

    /// Lê o recurso do bundle rejeitando arquivo ausente, vazio ou truncado.
    private static func bundledData(resourceName: String) -> Data? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: nil),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.intValue,
              size > 0,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              !data.isEmpty else { return nil }
        return data
    }

    static func data(bundleID: String, relativePath: String) -> Data? {
        guard let asset = assets.values.first(where: {
            $0.bundleID == bundleID && relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == $0.relativePath
        }) else { return nil }
        let resourceName = assets.first(where: { $0.value.bundleID == asset.bundleID && $0.value.relativePath == asset.relativePath })?.key
        guard let resourceName else { return nil }
        return bundledData(resourceName: resourceName)
    }

    static var directEntries: [(bundleID: String, relativePath: String, data: Data)] {
        assets.compactMap { name, asset in
            guard let data = bundledData(resourceName: name) else { return nil }
            return (asset.bundleID, asset.relativePath, data)
        }
    }

    /// Indica se os dois originais de segurança estão empacotados e utilizáveis.
    static var hasAnyBundledOriginal: Bool {
        !directEntries.isEmpty
    }

    static func isSupported(bundleID: String) -> Bool {
        assets.values.contains { $0.bundleID == bundleID }
    }
}
