import Foundation
import Observation
import StreamCore

/// Programme guide of the selected playlist. Xtream panels are asked per channel, for the channels on screen only
/// (their full guide is often over 100 MB); M3U lists and guide addresses entered by hand use one XMLTV file.
@MainActor
@Observable
final class GuideStore {
    /// An XMLTV guide is downloaded again after this time; what is kept reaches much further.
    private static let refresh: TimeInterval = 12 * 3600
    private static let retry: TimeInterval = 600

    private unowned let model: AppModel
    /// Changes when other programmes are available than before (another playlist, a new file).
    private(set) var revision = 0
    /// The XMLTV file could not be loaded and there is no older copy.
    private(set) var failed = false

    private struct Key: Equatable { var source: UUID?; var url: URL? }
    @ObservationIgnored private var key = Key()
    @ObservationIgnored private var data: GuideData?
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var failedAt: Date?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var panel: [String: (at: Date, limit: Int, list: [EPGProgramme])] = [:]
    /// Keeps a page of channels from sending dozens of requests to the panel at once.
    @ObservationIgnored private let gate = Gate(limit: 4)

    init(model: AppModel) { self.model = model }

    /// Address of the XMLTV file in use; nil for an Xtream panel's own guide or when there is none.
    private var url: URL? {
        guard let source = model.selectedSource else { return nil }
        if let url = source.epgURL { return url }
        if case .xtream = source.location { return nil }
        return model.library?.epgURL
    }

    var isAvailable: Bool {
        if case .xtream = model.selectedSource?.location { return true }
        return url != nil
    }

    private func sync() {
        let now = Key(source: model.selectedSourceID, url: url)
        guard now != key else { return }
        key = now
        data = nil
        loadedAt = nil
        failedAt = nil
        loading = nil
        panel = [:]
        if failed { failed = false }
        revision += 1
    }

    /// A channel's programmes from now on (Xtream) or around now (XMLTV), at least `limit` if there are that many.
    /// nil when there is no guide or it could not be read.
    func programmes(for item: PlaylistItem, limit: Int) async -> [EPGProgramme]? {
        guard item.type == .live else { return nil }
        sync()
        guard let source = model.selectedSource else { return nil }
        var list: [EPGProgramme]?
        if let url {
            await loadFile(url, source: source)
            list = data?.programmes(for: item)
        } else if case .xtream(let credentials) = source.location, let id = XtreamClient.streamID(from: item.url) {
            list = await panelProgrammes(id, limit: limit, client: XtreamClient(credentials: credentials, userAgent: source.userAgent))
        }
        guard let list, let shift = source.epgShift, shift != 0 else { return list }
        return list.map {
            EPGProgramme(title: $0.title, start: $0.start.addingTimeInterval(shift * 3600), end: $0.end.addingTimeInterval(shift * 3600), summary: $0.summary)
        }
    }

    private func panelProgrammes(_ id: String, limit: Int, client: XtreamClient) async -> [EPGProgramme]? {
        func cached() -> [EPGProgramme]? {
            guard let entry = panel[id], entry.limit >= limit, Date().timeIntervalSince(entry.at) < 1800,
                  entry.list.last.map({ $0.end > Date() }) ?? true else { return nil }
            return entry.list
        }
        if let list = cached() { return list }
        let key = key
        await gate.enter()
        defer { gate.leave() }
        // The channel may have left the screen, or another view may have asked for it meanwhile.
        if Task.isCancelled { return nil }
        if let list = cached() { return list }
        guard let list = try? await client.fetchShortEPG(streamID: id, limit: limit) else { return nil }
        if key == self.key { panel[id] = (Date(), limit, list) }
        return list
    }

    private func loadFile(_ url: URL, source: PlaylistSource) async {
        if let loadedAt, Date().timeIntervalSince(loadedAt) < Self.refresh { return }
        if let failedAt, Date().timeIntervalSince(failedAt) < Self.retry { return }
        if let loading {
            await loading.value
            return
        }
        let key = key, store = model.store, channels = Array(model.library?.allLive ?? [])
        let task = Task {
            if data == nil, let cached = await Task.detached(operation: { store.loadGuide(for: source.id) }).value, cached.url == url, key == self.key {
                data = cached.data
                if Date().timeIntervalSince(cached.at) < Self.refresh {
                    loadedAt = cached.at
                    return
                }
            }
            let now = Date()
            let window = now.addingTimeInterval(-15 * 3600)..<now.addingTimeInterval(48 * 3600)
            let fresh = await Task.detached(priority: .utility) { () -> GuideData? in
                guard let data = try? await XMLTV.fetch(url, userAgent: source.userAgent, channels: channels, window: window) else { return nil }
                store.saveGuide(CachedGuide(url: url, at: now, data: data), for: source.id)
                return data
            }.value
            guard key == self.key else { return }
            if let fresh {
                data = fresh
                loadedAt = now
                failedAt = nil
                failed = false
                revision += 1
            } else {
                failedAt = Date()
                failed = data == nil
            }
        }
        loading = task
        await task.value
        if key == self.key { loading = nil }
    }
}

/// Lets a limited number of callers through at a time, newest first: what came on screen last is being looked at.
@MainActor
private final class Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { free = limit }

    func enter() async {
        if free > 0 {
            free -= 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    func leave() {
        if let next = waiting.popLast() { next.resume() } else { free += 1 }
    }
}
