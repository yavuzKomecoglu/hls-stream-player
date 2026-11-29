import CoreSpotlight
import StreamCore
import UniformTypeIdentifiers

/// Makes favorites, recent channels and unfinished movies / episodes findable from Spotlight (⌘Space).
/// Choosing a result opens HLS Stream Player and plays it (see `AppDelegate`).
@MainActor
final class SpotlightIndexer {
    private unowned let services: MacServices
    private var pending: Task<Void, Never>?
    static let domain = "com.hlsstreamplayer.library"
    static let prefix = "item:"

    init(services: MacServices) {
        self.services = services
    }

    func start() { observe() }

    private func observe() {
        withObservationTracking {
            _ = services.model.userState.favorites.count
            _ = services.model.userState.history.first?.item.id
            _ = services.model.selectedSourceID
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.scheduleReindex()
                self?.observe()
            }
        }
        scheduleReindex()
    }

    private func scheduleReindex() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            reindex()
        }
    }

    private func reindex() {
        let model = services.model
        var seen = Set<String>()
        var entries: [(PlaylistItem, String)] = []
        func add(_ items: [PlaylistItem], _ kind: String) {
            for item in items where seen.insert(item.stateKey).inserted { entries.append((item, kind)) }
        }
        add(model.continueWatching, String(localized: "İzlemeye devam et"))
        add(model.favorites(of: .live), String(localized: "Favori kanal"))
        add(model.favorites(of: .movie), String(localized: "Favori film"))
        add(model.recentChannels, String(localized: "Son izlenen kanal"))
        add(model.userState.history.map(\.item), String(localized: "Son izlenen"))

        let items = entries.prefix(200).map { item, kind -> CSSearchableItem in
            let attributes = CSSearchableItemAttributeSet(contentType: .movie)
            let title = item.type == .series ? "\(item.seriesName ?? item.name) – \(NowPlayingCenter.episodeText(item))" : item.name
            attributes.title = title
            attributes.displayName = title
            attributes.contentDescription = "\(kind) · \(item.type == .live ? String(localized: "Canlı TV") : item.type == .movie ? String(localized: "Film") : String(localized: "Dizi")) · \(item.group) — HLS Stream Player"
            attributes.keywords = ["HLS Stream Player", "HLS", item.group, item.type == .live ? String(localized: "kanal") : String(localized: "film")]
            if let url = item.logo, let image = ImageCache.shared.cached(url) { attributes.thumbnailData = image.tiffRepresentation }
            return CSSearchableItem(uniqueIdentifier: Self.prefix + ItemLink.encode(item), domainIdentifier: Self.domain, attributeSet: attributes)
        }
        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [Self.domain]) { _ in
            index.indexSearchableItems(Array(items)) { _ in }
        }
    }

    static func item(fromIdentifier identifier: String) -> PlaylistItem? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return ItemLink.decode(String(identifier.dropFirst(prefix.count)))
    }
}
