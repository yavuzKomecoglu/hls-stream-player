import AppKit
import StreamCore
import WidgetKit

/// Keeps the widgets' data fresh: writes "continue watching" and favorite channels (with small JPEG
/// thumbnails — widgets cannot download images) into the shared app-group folder and reloads them.
@MainActor
final class WidgetPublisher {
    private unowned let services: MacServices
    private var pending: Task<Void, Never>?
    private var lastWritten: Data?

    init(services: MacServices) {
        self.services = services
    }

    func start() { observe() }

    private func observe() {
        withObservationTracking {
            _ = services.model.userState.favorites.count
            _ = services.model.userState.history.first?.item.id
            _ = services.model.userState.resumePositions.count
            _ = services.model.selectedSourceID
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.schedule()
                self?.observe()
            }
        }
        schedule()
    }

    private func schedule() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await publish()
        }
    }

    private func publish() async {
        guard let folder = WidgetSnapshot.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = services.model
        var snapshot = WidgetSnapshot()
        var used = Set<String>()

        for item in model.continueWatching.prefix(4) {
            let title = item.type == .series ? (item.seriesName ?? item.name) : item.name
            let subtitle = item.type == .series ? NowPlayingCenter.episodeText(item)
                : model.resumePosition(for: item).map { String(localized: "\(formatTime($0)) noktasından devam") } ?? item.group
            let image = await thumbnail(item.logo, in: folder, size: 360)
            image.map { _ = used.insert($0) }
            snapshot.continueWatching.append(.init(title: title, subtitle: subtitle, image: image,
                                                   progress: model.userState.progress(of: item) ?? 0, link: ItemLink.url(for: item)))
        }
        let channels = model.favorites(of: .live) + model.recentChannels.filter { !model.isFavorite($0) }
        var seen = Set<String>()
        for item in channels where seen.insert(item.id).inserted {
            guard snapshot.favoriteChannels.count < 8 else { break }
            let image = await thumbnail(item.logo, in: folder, size: 160)
            image.map { _ = used.insert($0) }
            snapshot.favoriteChannels.append(.init(title: item.name, subtitle: item.group, image: image, progress: nil,
                                                   link: ItemLink.url(for: item)))
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var comparable = snapshot
        comparable.updatedAt = .distantPast
        let signature = try? encoder.encode(comparable)
        guard signature != lastWritten, let data = try? encoder.encode(snapshot) else { return }
        lastWritten = signature
        try? data.write(to: folder.appendingPathComponent(WidgetSnapshot.fileName), options: .atomic)

        // Drop thumbnails nothing refers to any more.
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasSuffix(".jpg") && !used.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func thumbnail(_ url: URL?, in folder: URL, size: Int) async -> String? {
        guard let url else { return nil }
        let name = "\(Self.stableHash(url.absoluteString))-\(size).jpg"
        let file = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: file.path) { return name }
        guard let image = await ImageCache.shared.load(url, maxPixelSize: size),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return nil }
        try? data.write(to: file, options: .atomic)
        return name
    }

    /// `hashValue` is randomized per launch; file names must be stable.
    private static func stableHash(_ text: String) -> String {
        var h: UInt64 = 1469598103934665603
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 1099511628211 }
        return String(h, radix: 36)
    }
}
