import AppKit
import StreamCore
import Observation
import SwiftUI

/// Owns the Mac-only integrations (notch island, quick search, menu bar, widgets, Spotlight, Siri, Handoff,
/// local sync, …) and gives code outside SwiftUI views — App Intents, the island panel, global hot keys —
/// one place to start playback or open windows.
@MainActor
@Observable
final class MacServices {
    static let shared = MacServices()

    let model: AppModel
    let player: PlayerController
    let settings = MacSettings.shared
    let multiview = MultiviewModel()

    @ObservationIgnored private(set) lazy var island = NotchIslandController(services: self)
    @ObservationIgnored private(set) lazy var palette = CommandPaletteController(services: self)
    @ObservationIgnored private(set) lazy var hotKey = GlobalHotKey { [weak self] in self?.palette.toggle() }
    @ObservationIgnored private(set) lazy var systemEvents = SystemEvents(services: self)
    @ObservationIgnored private(set) lazy var spotlight = SpotlightIndexer(services: self)
    @ObservationIgnored private(set) lazy var widgets = WidgetPublisher(services: self)
    @ObservationIgnored private(set) lazy var handoff = HandoffPublisher(player: player)
    @ObservationIgnored private(set) lazy var tvTransfer = TVTransferController(services: self)
    @ObservationIgnored private(set) lazy var syncServer = LocalSyncServer(services: self)
    @ObservationIgnored private(set) lazy var remoteServer = RemoteServer(services: self)
    @ObservationIgnored private(set) lazy var seriesWatcher = SeriesWatcher(services: self)

    /// A playlist file or link dropped on the window or opened from Finder; the "Add Playlist" sheet picks it up.
    var offeredPlaylist: URL?
    @ObservationIgnored private(set) lazy var updates = UpdateChecker(services: self)

    /// Captured from the first SwiftUI view that appears (windows can only be opened through it).
    @ObservationIgnored var openWindowAction: OpenWindowAction?
    @ObservationIgnored private var started = false

    private init() {
        model = AppModel()
        player = PlayerController()
        player.appModel = model
    }

    /// Called once the app has finished launching.
    func start() {
        guard !started else { return }
        started = true
        player.onEvent = { [weak self] event in self?.handle(event) }
        multiview.connectionLimit = { [weak self] in self?.model.maxConnections }
        multiview.onWillStream = { [weak self] in
            guard let self, self.player.current != nil else { return }
            self.player.stop()
            MacServices.window(id: "player")?.close()
        }
        island.start()
        systemEvents.start()
        spotlight.start()
        widgets.start()
        handoff.start()
        seriesWatcher.start()
        updates.start()
        applyHotKeySetting()
        applyRemoteSetting()
        observeSettings()
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.globalHotKey
            _ = settings.notchIsland
            _ = settings.remoteControl
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.applyHotKeySetting()
                self?.applyRemoteSetting()
                self?.island.refreshVisibility()
                self?.observeSettings()
            }
        }
    }

    private func applyHotKeySetting() {
        if settings.globalHotKey { hotKey.register() } else { hotKey.unregister() }
    }

    private func applyRemoteSetting() {
        guard !AppInfo.isAppStore else { return }  // its iPhone / Apple Watch apps are not out yet
        switch (settings.remoteControl, remoteServer.status) {
        case (true, .off), (true, .failed): remoteServer.start()
        case (false, .listening), (false, .paused): remoteServer.stop()
        default: break
        }
    }

    // MARK: Playback & windows

    /// Plays an item in the main player window, with its channel list / season as the queue.
    func play(_ item: PlaylistItem, queue: [PlaylistItem]? = nil, startAt: Double? = nil) {
        multiview.stopAll()
        let queue = queue ?? model.queue(for: item)
        player.open(item, queue: queue, startAt: startAt ?? model.resumePosition(for: item))
        showPlayer()
    }

    func showPlayer() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = Self.window(id: "player"), window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(id: "player")
        }
    }

    func showMain() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = Self.window(id: "main") {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(id: "main")
        }
    }

    func showMultiview() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = Self.window(id: "multiview"), window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(id: "multiview")
        }
    }

    /// SwiftUI windows carry their scene id in the identifier ("main-AppWindow-1", "player", …).
    static func window(id: String) -> NSWindow? {
        NSApp.windows.first { ($0.identifier?.rawValue ?? "").hasPrefix(id) && !($0 is NSPanel) }
    }

    /// `hlsplayer://play?item=…` links from widgets, Spotlight and the menu bar; `hlsplayer://search`.
    func handle(url: URL) {
        if url.isFileURL {
            offerPlaylist(url)
            return
        }
        guard url.scheme == ItemLink.scheme else { return }
        switch url.host {
        case "play":
            if let item = ItemLink.item(from: url) { play(item) }
        case "search":
            palette.show()
        case "multiview":
            showMultiview()
        default:
            showMain()
        }
    }

    /// Opens the "Add Playlist" sheet filled in with a playlist file or an http(s) link; false for anything else.
    @discardableResult
    func offerPlaylist(_ url: URL) -> Bool {
        let isPlaylist = url.isFileURL ? ["m3u", "m3u8"].contains(url.pathExtension.lowercased())
            : ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        guard isPlaylist else { return false }
        offeredPlaylist = url
        showMain()
        return true
    }

    func showGuide() {
        showMain()
        NotificationCenter.default.post(name: .openGuide, object: nil)
    }

    /// Continue the most recent unfinished movie / episode (Siri, Shortcuts, menu bar).
    @discardableResult
    func resumeLatest() -> Bool {
        guard let item = model.continueWatching.first ?? model.userState.history.first?.item else { return false }
        play(item)
        return true
    }

    private func handle(_ event: PlayerController.Event) {
        switch event {
        case .reconnecting:
            island.toast(ToastMessage(icon: "arrow.triangle.2.circlepath", title: String(localized: "Yeniden bağlanıyor…"), subtitle: player.current?.name))
        case .failed(let message):
            island.toast(ToastMessage(icon: "exclamationmark.triangle.fill", title: String(localized: "Yayın açılamadı"), subtitle: message, tint: .yellow))
        case .sleepTimerFired:
            island.toast(ToastMessage(icon: "moon.zzz.fill", title: String(localized: "Uyku zamanlayıcısı"), subtitle: String(localized: "Oynatma durduruldu. İyi geceler!")))
        }
    }
}
