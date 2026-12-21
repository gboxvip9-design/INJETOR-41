import Foundation
import UIKit

enum TeamBRLinks {
    static let keyPurchaseURL = URL(string: "https://magnataxitstore.nrxx.online")!
    static let whatsappChannelURLString = "https://whatsapp.com/channel/0029VbDw3ZTI1rcmrOfRA30t"
    static let whatsappChannelURL = URL(string: whatsappChannelURLString)!
    static let whatsappSupportPhone = "+55 66 9275-6046"
    static let whatsappSupportURL = URL(string: "https://wa.me/556692756046")!
    static let youtubeChannelURL = URL(string: "https://youtube.com/@canibalmodsoficial?si=PYe9uMgSS1b0dh1E")!
}

/// Configuração oficial da marca. O canal não é editável por preferências ou conteúdo remoto.
enum BrandProtection {
    static var channelURL: URL {
        TeamBRLinks.whatsappChannelURL
    }

    static func openChannel() {
        let url = channelURL
        guard url.scheme == "https", url.host == "whatsapp.com", url.path.hasPrefix("/channel/") else { return }
        UIApplication.shared.open(url)
    }

    static var canonicalChannelIsIntact: Bool {
        channelURL.absoluteString == TeamBRLinks.whatsappChannelURLString
    }
}
