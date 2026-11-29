import Foundation
import StreamCore

extension RemoteItem {
    @MainActor init(_ item: PlaylistItem, position: Double? = nil) {
        let kind: Kind = switch item.type {
        case .live: .live
        case .movie: .movie
        case .series: .series
        }
        self.init(
            id: item.id,
            title: item.type == .series ? (item.seriesName ?? item.name) : item.name,
            subtitle: item.type == .series ? NowPlayingCenter.episodeText(item) : item.group,
            logo: item.logo?.absoluteString,
            kind: kind,
            link: ItemLink.encode(item),
            watchURL: Self.watchURL(for: item)?.absoluteString,
            userAgent: item.userAgent,
            referrer: item.referrer,
            position: position)
    }

    /// The watch has no VLC: only HLS and MP4-family files play there. Xtream live streams are offered as HLS
    /// (`.ts` → `.m3u8`, which every Xtream panel serves); MKV / AVI movies are not playable.
    static func watchURL(for item: PlaylistItem) -> URL? {
        let url = item.url
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let ext = url.pathExtension.lowercased()
        switch item.type {
        case .live:
            if ext == "m3u8" { return url }
            if ext == "ts" {
                return URL(string: url.absoluteString.replacingOccurrences(of: ".ts", with: ".m3u8", options: [.backwards, .anchored]))
            }
            // Short Xtream form `http://host/user/pass/123` → `/live/user/pass/123.m3u8`.
            let parts = url.pathComponents.filter { $0 != "/" }
            if ext.isEmpty, parts.count == 3, parts[2].allSatisfy(\.isNumber),
               var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                components.path = "/live/\(parts[0])/\(parts[1])/\(parts[2]).m3u8"
                return components.url
            }
            return nil
        case .movie, .series:
            return ["mp4", "m4v", "mov", "m3u8"].contains(ext) ? url : nil
        }
    }

    var playlistItem: PlaylistItem? { ItemLink.decode(link) }
}
