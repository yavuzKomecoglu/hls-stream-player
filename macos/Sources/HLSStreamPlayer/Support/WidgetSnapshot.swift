import Foundation

/// What the app hands to the widgets (written as JSON into the shared app-group folder).
/// Shared by the app and the widget extension, so it must not depend on StreamCore.
struct WidgetSnapshot: Codable {
    struct Entry: Codable, Hashable {
        var title: String
        var subtitle: String
        /// File name of a small pre-rendered image in the shared folder (widgets cannot download images).
        var image: String?
        /// 0…1 for "continue watching", nil for channels.
        var progress: Double?
        var link: URL
    }

    var continueWatching: [Entry] = []
    var favoriteChannels: [Entry] = []
    var updatedAt = Date()

    /// `$(TeamIdentifierPrefix)com.hlsstreamplayer.shared`, resolved at build time into both Info.plists.
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String ?? "com.hlsstreamplayer.shared"
    static let fileName = "widgets.json"

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("Widgets", isDirectory: true)
    }

    static func load() -> WidgetSnapshot? {
        guard let url = folder?.appendingPathComponent(fileName), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}
