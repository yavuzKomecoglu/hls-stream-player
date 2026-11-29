import Foundation
import StreamCore

/// Self-contained links: the item travels in the URL, so a widget / Spotlight entry keeps working even
/// when the playlist it came from is not the selected one.
enum ItemLink {
    static let scheme = "hlsstreamplayer"

    static func url(for item: PlaylistItem) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "play"
        components.queryItems = [URLQueryItem(name: "item", value: encode(item))]
        return components.url!
    }

    static func item(from url: URL) -> PlaylistItem? {
        guard let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "item" })?.value else { return nil }
        return decode(value)
    }

    static func encode(_ item: PlaylistItem) -> String {
        let data = (try? JSONEncoder().encode(item)) ?? Data()
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> PlaylistItem? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONDecoder().decode(PlaylistItem.self, from: data)
    }
}
