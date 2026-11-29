import AppKit
import StreamCore
import Observation
import SwiftUI
import VLCKit

/// A lightweight VLC player for one multiview tile (no fallback engine / tracks: just picture and sound).
@MainActor
@Observable
final class TilePlayer: NSObject, VLCMediaPlayerDelegate {
    enum State: Equatable { case idle, opening, playing, failed }

    private(set) var item: PlaylistItem?
    private(set) var state: State = .idle
    var isMuted = true { didSet { player.audio?.isMuted = isMuted } }
    private(set) var failure: String?
    @ObservationIgnored private static var lastStart = Date.distantPast
    @ObservationIgnored private static weak var lastStarter: TilePlayer?

    @ObservationIgnored let view = VLCVideoView()
    @ObservationIgnored private let player = VLCMediaPlayer()
    @ObservationIgnored private var retries = 0
    @ObservationIgnored private var pausedBySystem = false

    override init() {
        super.init()
        view.backColor = .black
        view.fillScreen = false
        player.drawable = view
        player.delegate = self
    }

    func play(_ item: PlaylistItem) {
        self.item = item
        retries = 0
        start()
    }

    private func start() {
        guard let item, let media = VLCMedia(url: item.url) else { return }
        failure = nil
        Self.lastStart = Date()
        Self.lastStarter = self
        media.addOption(":network-caching=2500")
        media.addOption(":http-reconnect")
        if let ua = item.userAgent { media.addOption(":http-user-agent=\(ua)") }
        if let ref = item.referrer { media.addOption(":http-referrer=\(ref)") }
        state = .opening
        player.media = media
        player.play()
        player.audio?.isMuted = isMuted
    }

    func stop() {
        if player.media != nil { player.stop() }
        item = nil
        state = .idle
    }

    func pauseForSystem() {
        guard item != nil, state == .playing else { return }
        pausedBySystem = true
        player.stop()
    }

    func resumeAfterSystem() {
        guard pausedBySystem else { return }
        pausedBySystem = false
        start()
    }

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.handle(newState) } }
    }

    private func handle(_ newState: VLCMediaPlayerState) {
        guard item != nil else { return }
        switch newState {
        case .playing:
            state = .playing
            retries = 0
            player.audio?.isMuted = isMuted
        case .error, .stopped:
            guard player.state == newState, !pausedBySystem else { return }
            // Dropped just as another tile connected: the server is enforcing a connection limit.
            // Reconnecting would only knock the other tile out in turn.
            if state == .playing, Date().timeIntervalSince(Self.lastStart) < 10, Self.lastStarter !== self {
                state = .failed
                failure = String(localized: "Sunucu bu yayını kapattı — muhtemelen hesabın aynı anda bağlantı sınırı doldu.")
                return
            }
            if retries < 3 {
                retries += 1
                state = .opening
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(retries) * 1.5) { [weak self] in
                    MainActor.assumeIsolated { if self?.item != nil { self?.start() } }
                }
            } else {
                state = .failed
            }
        default:
            break
        }
    }
}

/// 2 or 4 live channels side by side; only the selected tile has sound.
@MainActor
@Observable
final class MultiviewModel {
    enum Layout: Int, CaseIterable, Identifiable {
        case two = 2, four = 4
        var id: Int { rawValue }
        var title: String { self == .two ? "1×2" : "2×2" }
    }

    var layout: Layout = .four
    /// Created on first use: each tile is a full libVLC player.
    private(set) var tiles: [TilePlayer] = []
    private(set) var audioIndex = 0

    func prepare() {
        if tiles.isEmpty { tiles = (0..<4).map { _ in TilePlayer() } }
    }
    var activeCount: Int { tiles.filter { $0.item != nil }.count }

    /// Puts a channel into the first free tile (or the selected one when all are used).
    func add(_ item: PlaylistItem) {
        prepare()
        if tiles.contains(where: { $0.item?.id == item.id }) { return }
        // At the account's connection limit the new channel replaces the playing tile in place.
        if let limit = connectionLimit?(), limit > 0, activeCount >= limit,
           let target = tiles[audioIndex].item != nil ? audioIndex : tiles.firstIndex(where: { $0.item != nil }) {
            set(item, at: target)
            return
        }
        if let free = tiles.prefix(layout.rawValue).firstIndex(where: { $0.item == nil }) {
            set(item, at: free)
        } else if layout == .two {
            layout = .four
            set(item, at: 2)
        } else {
            set(item, at: audioIndex)
        }
    }

    func set(_ item: PlaylistItem, at index: Int) {
        prepare()
        notice = nil
        // The main player holds a connection too.
        onWillStream?()
        enforceConnectionLimit(keeping: index)
        tiles[index].play(item)
        if activeCount == 1 { selectAudio(index) } else { tiles[index].isMuted = index != audioIndex }
    }

    /// Simultaneous streams the account allows (Xtream `max_connections`); nil when unknown.
    @ObservationIgnored var connectionLimit: (() -> Int?)?
    /// Stops the main player before a tile opens a stream.
    @ObservationIgnored var onWillStream: (() -> Void)?
    /// Shown above the grid, e.g. when a tile had to give way because of the connection limit.
    var notice: String?

    /// Providers drop the oldest stream when the limit is exceeded, and two tiles then knock each other out
    /// in a reconnect loop. Instead, stop tiles here so the new one replaces them, and say why.
    private func enforceConnectionLimit(keeping index: Int) {
        guard let limit = connectionLimit?(), limit > 0 else { return }
        var others = tiles.indices.filter { $0 != index && tiles[$0].item != nil }
        guard others.count >= limit else { return }
        // Give way with muted tiles first; the one with sound goes last.
        others.sort { ($0 == audioIndex ? 1 : 0) < ($1 == audioIndex ? 1 : 0) }
        for i in others.prefix(others.count - (limit - 1)) { tiles[i].stop() }
        audioIndex = index
        notice = limit == 1
            ? String(localized: "Hesabınız aynı anda yalnızca 1 yayına izin veriyor; yeni kanal öncekinin yerine açıldı. Birden fazla kanalı aynı anda izlemek için sağlayıcınızdan ek bağlantı (çoklu bağlantılı paket) almanız gerekir.")
            : String(localized: "Hesabınız aynı anda en fazla \(limit) yayına izin veriyor; sınırı aşmamak için bir kutu kapatıldı.")
    }

    func remove(at index: Int) {
        guard tiles.indices.contains(index) else { return }
        tiles[index].stop()
        if index == audioIndex, let other = tiles.firstIndex(where: { $0.item != nil }) { selectAudio(other) }
    }

    func selectAudio(_ index: Int) {
        audioIndex = index
        for (i, tile) in tiles.enumerated() { tile.isMuted = i != index }
    }

    func stopAll() { tiles.forEach { $0.stop() } }
    func pauseAll() { tiles.forEach { $0.pauseForSystem() } }
    func resumeAll() { tiles.forEach { $0.resumeAfterSystem() } }

    /// When going from 2×2 back to 1×2, tiles 3–4 stop so they do not use connections invisibly.
    func applyLayout() {
        guard !tiles.isEmpty else { return }
        for index in layout.rawValue..<tiles.count { tiles[index].stop() }
        if audioIndex >= layout.rawValue { selectAudio(0) }
    }
}

// MARK: - Views

private struct TileVideo: NSViewRepresentable {
    let tile: TilePlayer

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        attach(container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if tile.view.superview !== nsView { attach(nsView) }
    }

    private func attach(_ container: NSView) {
        tile.view.removeFromSuperview()
        tile.view.frame = container.bounds
        tile.view.autoresizingMask = [.width, .height]
        container.addSubview(tile.view)
    }
}

struct MultiviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    private var multiview: MultiviewModel { MacServices.shared.multiview }
    @State private var pickerIndex: Int?
    @State private var window: NSWindow?
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var multiview = multiview
        VStack(spacing: 0) {
            grid
            if let notice = multiview.notice {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text(notice).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { multiview.notice = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .frame(maxWidth: .infinity)
                .background(Color(white: 0.12))
            }
        }
        .background(.black)
        .background(WindowAccessor { window = $0 })
        .navigationTitle("Çoklu İzleme")
        .toolbar {
            ToolbarItem {
                Picker("Düzen", selection: $multiview.layout) {
                    ForEach(MultiviewModel.Layout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: multiview.layout) { multiview.applyLayout() }
            }
            if let limit = model.maxConnections {
                ToolbarItem {
                    Text("Bağlantı sınırı: \(limit)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .help("Xtream hesabınızın aynı anda açabileceği yayın sayısı")
                }
            }
            ToolbarItem {
                Button { multiview.stopAll() } label: { Label("Tümünü Durdur", systemImage: "stop.fill") }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            multiview.prepare()
            focused = true
        }
        .onKeyPress { press in
            if let digit = press.characters.first?.wholeNumberValue, (1...multiview.layout.rawValue).contains(digit) {
                multiview.selectAudio(digit - 1)
                return .handled
            }
            switch press.characters.lowercased() {
            case "f": window?.toggleFullScreen(nil); return .handled
            default: return .ignored
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let window, (note.object as? NSWindow) === window { multiview.stopAll() }
        }
        .preferredColorScheme(.dark)
    }

    private var grid: some View {
        let columns = 2
        let rows = multiview.layout == .two ? 1 : 2
        return VStack(spacing: 2) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<columns, id: \.self) { column in
                        tile(row * columns + column)
                    }
                }
            }
        }
    }

    @ViewBuilder private func tile(_ index: Int) -> some View {
        if multiview.tiles.indices.contains(index) { tileView(index) } else { Color.black }
    }

    private func tileView(_ index: Int) -> some View {
        let tile = multiview.tiles[index]
        let selected = index == multiview.audioIndex && tile.item != nil
        return ZStack {
            Color.black
            if tile.item != nil {
                TileVideo(tile: tile)
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { openInPlayer(tile) }
                    .onTapGesture { multiview.selectAudio(index) }
                if tile.state == .opening { ProgressView().tint(.white) }
                if tile.state == .failed {
                    VStack(spacing: 8) {
                        Label(tile.failure ?? String(localized: "Yayın açılamadı"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow).multilineTextAlignment(.center)
                        if let item = tile.item { Button("Tekrar Dene") { multiview.set(item, at: index) } }
                    }
                    .padding()
                }
                TileOverlay(tile: tile, index: index, selected: selected,
                            change: { pickerIndex = index }, remove: { multiview.remove(at: index) }, expand: { openInPlayer(tile) })
            } else {
                Button { pickerIndex = index } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 34))
                        Text("Kanal Ekle").font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(selected ? .white : .clear, lineWidth: 2.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .popover(isPresented: Binding(get: { pickerIndex == index }, set: { if !$0 { pickerIndex = nil } })) {
            ChannelPicker { item in
                multiview.set(item, at: index)
                pickerIndex = nil
            }
            .environment(model)
        }
    }

    private func openInPlayer(_ tile: TilePlayer) {
        guard let item = tile.item else { return }
        dismissWindow(id: "multiview")
        multiview.stopAll()
        MacServices.shared.play(item)
    }
}

private struct TileOverlay: View {
    let tile: TilePlayer
    let index: Int
    let selected: Bool
    let change: () -> Void
    let remove: () -> Void
    let expand: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack {
            HStack(spacing: 8) {
                Text("\(index + 1)").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18)
                    .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                Text(tile.item?.name ?? "").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Image(systemName: tile.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 11))
                    .foregroundStyle(tile.isMuted ? .white.opacity(0.5) : .white)
                Spacer()
                if hovering {
                    Button(action: change) { Image(systemName: "arrow.left.arrow.right") }.buttonStyle(PlayerIconButtonStyle(size: 12)).help("Kanalı değiştir")
                    Button(action: expand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.buttonStyle(PlayerIconButtonStyle(size: 12)).help("Oynatıcıda aç")
                    Button(action: remove) { Image(systemName: "xmark") }.buttonStyle(PlayerIconButtonStyle(size: 12)).help("Kaldır")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(LinearGradient(colors: [.black.opacity(hovering || selected ? 0.7 : 0.4), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
        }
        .foregroundStyle(.white)
        .onHover { hovering = $0 }
    }
}

/// Searchable live-channel list: favorites and recent channels first.
struct ChannelPicker: View {
    @Environment(AppModel.self) private var model
    let pick: (PlaylistItem) -> Void
    @State private var query = ""
    @State private var results: [PlaylistItem] = []

    var body: some View {
        VStack(spacing: 0) {
            TextField("Kanal ara", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            List(results) { item in
                Button { pick(item) } label: {
                    HStack(spacing: 10) {
                        CachedImage(url: item.logo, maxPixelSize: 120) { Image(systemName: "tv") }
                            .frame(width: 36, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).lineLimit(1)
                            Text(item.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if model.isFavorite(item) { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .frame(width: 340, height: 420)
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            results = await search(query)
        }
    }

    private func search(_ query: String) async -> [PlaylistItem] {
        if query.isEmpty {
            let favorites = model.favorites(of: .live)
            let recent = model.recentChannels.filter { !model.isFavorite($0) }
            let rest = model.library?.allLive.prefix(60) ?? []
            var seen = Set<String>()
            return (favorites + recent + rest).filter { seen.insert($0.id).inserted }
        }
        guard let all = model.library?.allLive else { return [] }
        let folded = SearchText.fold(query)
        return await Task.detached {
            var out: [PlaylistItem] = []
            for item in all where SearchText.matches(item.searchKey, folded) {
                out.append(item)
                if out.count >= 120 { break }
            }
            return out
        }.value
    }
}
