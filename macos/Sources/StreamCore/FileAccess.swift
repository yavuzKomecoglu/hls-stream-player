import Foundation

/// Playlist files picked by the user. In the App Store version the sandbox forgets them when the app quits, so a
/// bookmark is kept for each; elsewhere the plain path keeps working and the bookmark is only a fallback.
public enum FileAccess {
    private static let key = "playlist.bookmarks"

    /// Call while the file is accessible, i.e. right after it was picked, dropped or opened.
    public static func remember(_ url: URL, defaults: UserDefaults = .standard) {
        guard let bookmark = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) else { return }
        var all = defaults.dictionary(forKey: key) ?? [:]
        all[url.path] = bookmark
        defaults.set(all, forKey: key)
    }

    public static func forget(_ url: URL, defaults: UserDefaults = .standard) {
        guard var all = defaults.dictionary(forKey: key), all.removeValue(forKey: url.path) != nil else { return }
        defaults.set(all, forKey: key)
    }

    public static func read(_ url: URL, defaults: UserDefaults = .standard) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch {
            var stale = false
            guard let bookmark = defaults.dictionary(forKey: key)?[url.path] as? Data,
                  let scoped = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale),
                  scoped.startAccessingSecurityScopedResource() else { throw error }
            defer { scoped.stopAccessingSecurityScopedResource() }
            return try Data(contentsOf: scoped)
        }
    }
}
