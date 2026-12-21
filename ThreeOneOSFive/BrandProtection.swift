import Foundation
import UIKit

enum WePlayersUSLinks {
    static let whatsappChannelURLString = "https://whatsapp.com/channel/0029Vb9eHiqAO7RADN5phi0x"
    static let whatsappChannelURL = URL(string: whatsappChannelURLString)!
    static let telegramChannelURL = URL(string: "https://t.me/WePlayersUS")!
    static let youtubeChannelURL = URL(string: "https://youtube.com/@1989-yt?si=jHjqDKWDpo747oxr")!
}

/// Links oficiais e fixos da marca WePlayersUS.
enum BrandProtection {
    static var channelURL: URL { WePlayersUSLinks.whatsappChannelURL }

    static func openChannel() {
        let url = channelURL
        guard url.scheme == "https", url.host == "whatsapp.com", url.path.hasPrefix("/channel/") else { return }
        UIApplication.shared.open(url)
    }

    static var canonicalChannelIsIntact: Bool {
        channelURL.absoluteString == WePlayersUSLinks.whatsappChannelURLString
    }
}
