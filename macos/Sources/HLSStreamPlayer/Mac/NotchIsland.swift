import AppKit
import StreamCore
import Observation
import SwiftUI

/// A short notice that drops out of the notch for a few seconds.
struct ToastMessage: Equatable, Identifiable {
    let id = UUID()
    var icon: String
    var title: String
    var subtitle: String?
    var tint: Color = .white
}

/// "Live island" around the MacBook notch: a black shape that blends into the camera housing, shows what is
/// playing in two small wings, drops toasts, and expands on hover into a mini control centre.
@MainActor
final class NotchIslandController {
    @MainActor
    @Observable
    final class State {
        enum Mode { case hidden, collapsed, expanded }
        var mode: Mode = .hidden
        var toast: ToastMessage?
        var preview: CGImage?
        var epg: EPGNowNext?
        var notch = CGSize(width: 200, height: 32)
    }

    private unowned let services: MacServices
    let state = State()
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var hoverTask: Task<Void, Never>?
    private var leaveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var epgItemID: String?
    private var pendingToasts: [ToastMessage] = []

    static let wing: CGFloat = 64
    static let expandedSize = CGSize(width: 540, height: 196)
    static let toastWidth: CGFloat = 380
    static let toastHeight: CGFloat = 46

    init(services: MacServices) {
        self.services = services
    }

    func start() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        let handler: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.mouseMoved() } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { handler($0); return $0 }) { monitors.append(local) }
        services.player.observers.append { [weak self] in self?.playerChanged() }
        layout()
    }

    // MARK: Layout

    /// The built-in display with a camera housing, if any.
    private var notchScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil }
    }

    private func layout() {
        guard services.settings.notchIsland, let screen = notchScreen,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        let notchWidth = screen.frame.width - left.width - right.width
        state.notch = CGSize(width: max(notchWidth, 120), height: screen.safeAreaInsets.top)
        let size = CGSize(width: Self.expandedSize.width + 40, height: state.notch.height + Self.expandedSize.height + 30)
        // Centre on the notch itself (it is not always exactly centred on the screen).
        let notchMidX = screen.frame.minX + left.width + notchWidth / 2
        let frame = NSRect(x: notchMidX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)

        let panel = self.panel ?? makePanel()
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        refreshVisibility()
    }

    private func makePanel() -> NSPanel {
        let panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        let host = FirstMouseHostingView(rootView: IslandView(state: state, services: services, controller: self))
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    func refreshVisibility() {
        guard services.settings.notchIsland else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        if panel == nil {
            if notchScreen != nil { layout() }
            return
        }
        if state.mode != .expanded {
            state.mode = services.player.current != nil || state.toast != nil ? .collapsed : .hidden
        }
    }

    /// Size of the black shape for the current mode (also the mouse hot zone).
    var shapeSize: CGSize {
        let notch = state.notch
        switch state.mode {
        case .expanded: return CGSize(width: Self.expandedSize.width, height: notch.height + Self.expandedSize.height)
        case .collapsed where state.toast != nil:
            return CGSize(width: max(Self.toastWidth, notch.width + 2 * Self.wing), height: notch.height + Self.toastHeight)
        case .collapsed: return CGSize(width: notch.width + 2 * Self.wing, height: notch.height)
        case .hidden where state.toast != nil:
            return CGSize(width: max(Self.toastWidth, notch.width + 2 * Self.wing), height: notch.height + Self.toastHeight)
        case .hidden: return notch
        }
    }

    // MARK: Hover

    private func mouseMoved() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let size = shapeSize
        let margin: CGFloat = state.mode == .expanded ? 14 : 2
        let zone = NSRect(x: panel.frame.midX - size.width / 2 - margin, y: panel.frame.maxY - size.height - margin,
                          width: size.width + 2 * margin, height: size.height + margin + 1)
        let inside = zone.contains(mouse)
        panel.ignoresMouseEvents = !(inside && state.mode == .expanded)

        if inside {
            leaveTask?.cancel()
            leaveTask = nil
            guard state.mode != .expanded, hoverTask == nil else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                self?.expand()
            }
        } else {
            hoverTask?.cancel()
            hoverTask = nil
            guard state.mode == .expanded, leaveTask == nil else { return }
            leaveTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.collapse()
            }
        }
    }

    private func expand() {
        hoverTask = nil
        withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { state.mode = .expanded }
        panel?.ignoresMouseEvents = false
        startPreview()
        loadEPG(force: true)
    }

    #if DEBUG
    func debugExpand() { expand() }
    #endif

    func collapse() {
        leaveTask = nil
        previewTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            state.mode = services.player.current != nil || state.toast != nil ? .collapsed : .hidden
        }
        panel?.ignoresMouseEvents = true
    }

    // MARK: Content

    private func playerChanged() {
        if state.mode != .expanded {
            let mode: State.Mode = services.player.current != nil || state.toast != nil ? .collapsed : .hidden
            if mode != state.mode { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { state.mode = mode } }
        }
        if services.player.current?.id != epgItemID { loadEPG(force: false) }
    }

    private func loadEPG(force: Bool) {
        guard let item = services.player.current else {
            state.epg = nil
            epgItemID = nil
            return
        }
        if !force && item.id == epgItemID { return }
        epgItemID = item.id
        if !force { state.epg = nil }
        Task {
            let epg = await services.model.nowNext(for: item)
            if services.player.current?.id == item.id { state.epg = epg }
        }
    }

    private func startPreview() {
        previewTask?.cancel()
        state.preview = nil
        previewTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let image = await self.services.player.snapshot(maxWidth: 360) { self.state.preview = image }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: Toasts

    func toast(_ message: ToastMessage) {
        guard services.settings.islandToasts, !services.settings.focusMutesToasts, panel != nil else { return }
        if state.toast != nil {
            pendingToasts.append(message)
            return
        }
        show(message)
    }

    private func show(_ message: ToastMessage) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            state.toast = message
            if state.mode == .hidden { state.mode = .collapsed }
        }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.6))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                self.state.toast = nil
                if self.state.mode == .collapsed && self.services.player.current == nil { self.state.mode = .hidden }
            }
            if !self.pendingToasts.isEmpty {
                try? await Task.sleep(for: .milliseconds(400))
                self.show(self.pendingToasts.removeFirst())
            }
        }
    }
}

private final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Buttons in a non-activating panel must react to the first click.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Views

/// Black notch-coloured shape: square top (it is glued to the screen edge), rounded bottom, with the
/// small concave "ears" the system uses for the camera housing.
private struct IslandShape: Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let ear: CGFloat = 8
        let r = min(radius, rect.height / 2, rect.width / 4)
        p.move(to: CGPoint(x: rect.minX - ear, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + ear), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + ear))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + ear, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

private struct IslandView: View {
    let state: NotchIslandController.State
    let services: MacServices
    let controller: NotchIslandController

    private var player: PlayerController { services.player }

    var body: some View {
        let size = controller.shapeSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                IslandShape(radius: state.mode == .expanded ? 26 : state.toast != nil ? 20 : 11)
                    .fill(.black)
                    .frame(width: size.width, height: size.height)
                    .shadow(color: .black.opacity(state.mode == .expanded ? 0.5 : 0), radius: 18, y: 8)

                content
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipped()
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    @ViewBuilder private var content: some View {
        switch state.mode {
        case .hidden:
            if let toast = state.toast { toastRow(toast).padding(.top, state.notch.height) }
        case .collapsed:
            VStack(spacing: 0) {
                wings.frame(height: state.notch.height)
                if let toast = state.toast { toastRow(toast).transition(.opacity.combined(with: .move(edge: .top))) }
            }
        case .expanded:
            ExpandedIsland(state: state, services: services)
                .padding(.top, state.notch.height + 6)
                .transition(.opacity)
        }
    }

    private var wings: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if let item = player.current {
                    CachedImage(url: item.logo, maxPixelSize: 96) { Image(systemName: item.type == .live ? "tv" : "film").font(.system(size: 11)) }
                        .frame(width: 22, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    if player.isLive { Circle().fill(.red).frame(width: 6, height: 6) }
                }
            }
            .frame(width: NotchIslandController.wing, alignment: .center)
            Spacer(minLength: state.notch.width)
            Group {
                if player.current != nil {
                    if !player.isLive, player.duration > 0 {
                        ProgressRing(value: player.time / player.duration).frame(width: 16, height: 16)
                    } else if let now = state.epg?.now {
                        ProgressRing(value: now.progress()).frame(width: 16, height: 16)
                    } else {
                        EqualizerBars(active: player.isPlaying).frame(width: 18, height: 12)
                    }
                }
            }
            .frame(width: NotchIslandController.wing, alignment: .center)
        }
    }

    private func toastRow(_ toast: ToastMessage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: toast.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(toast.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                if let subtitle = toast.subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: NotchIslandController.toastHeight)
    }
}

private struct ExpandedIsland: View {
    let state: NotchIslandController.State
    let services: MacServices

    private var player: PlayerController { services.player }
    private var model: AppModel { services.model }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = player.current {
                nowPlaying(item)
                controls
            } else {
                idle
            }
            favoritesStrip
        }
        .padding(.horizontal, 20)
    }

    private func nowPlaying(_ item: PlaylistItem) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                if let preview = state.preview {
                    Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fill)
                } else {
                    CachedImage(url: item.logo, contentMode: .fit) { EmptyArtwork(title: item.name, showsTitle: false) }
                        .padding(item.type == .live ? 14 : 0)
                }
            }
            .frame(width: 136, height: 77)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) { if player.isLive { LiveBadge().scaleEffect(0.75).padding(2) } }
            .onTapGesture { services.showPlayer() }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.type == .series ? (item.seriesName ?? item.name) : item.name)
                    .font(.system(size: 15, weight: .bold)).lineLimit(1)
                if let now = state.epg?.now {
                    Text(now.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    ProgressView(value: now.progress()).tint(.white).controlSize(.mini)
                    if let next = state.epg?.next {
                        Text("Sıradaki \(next.start.formatted(date: .omitted, time: .shortened)) · \(next.title)")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                } else if item.type == .series {
                    Text(NowPlayingCenter.episodeText(item)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                } else {
                    Text(item.group).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                if !player.isLive, player.duration > 0 {
                    HStack(spacing: 6) {
                        ProgressView(value: min(player.time / player.duration, 1)).tint(.white).controlSize(.mini)
                        Text("-" + formatTime(max(0, player.duration - player.time))).font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                if let remaining = player.sleepRemaining {
                    Label("Uyku: \(formatTime(remaining))", systemImage: "moon.zzz.fill").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var controls: some View {
        @Bindable var player = player
        return HStack(spacing: 4) {
            IslandButton(icon: "backward.end.fill", help: "Önceki") { player.playPrevious() }.disabled(!player.hasPrevious)
            IslandButton(icon: player.isPlaying ? "pause.fill" : "play.fill", size: 18, help: "Oynat / Duraklat") { player.togglePause() }
            IslandButton(icon: "forward.end.fill", help: "Sonraki") { player.playNext() }.disabled(!player.hasNext)
            Image(systemName: player.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).frame(width: 22)
                .onTapGesture { player.isMuted.toggle() }
            Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Int($0); player.isMuted = false }), in: 0...150)
                .controlSize(.mini)
                .frame(width: 110)
            Spacer()
            IslandButton(icon: "pip.enter", help: "Mini oynatıcı") { services.showPlayer(); NotificationCenter.default.post(name: .toggleMiniPlayer, object: nil) }
            IslandButton(icon: "macwindow", help: "Oynatıcıyı göster") { services.showPlayer() }
            IslandButton(icon: "xmark", help: "Durdur") { player.stop(); MacServices.window(id: "player")?.close() }
        }
    }

    private var idle: some View {
        HStack(spacing: 12) {
            Image(systemName: "play.tv.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.8))
            VStack(alignment: .leading, spacing: 2) {
                Text("HLS Stream Player").font(.system(size: 14, weight: .bold))
                if let next = model.continueWatching.first {
                    Text("Devam et: \(next.type == .series ? (next.seriesName ?? next.name) : next.name)")
                        .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                } else {
                    Text("Şu an bir şey oynatılmıyor").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65))
                }
            }
            Spacer()
            if !model.continueWatching.isEmpty {
                IslandButton(icon: "play.circle.fill", size: 18, help: "İzlemeye devam et") { services.resumeLatest() }
            }
            IslandButton(icon: "magnifyingglass", help: "Hızlı Arama (⌘K)") { services.palette.show() }
            IslandButton(icon: "macwindow", help: "HLS Stream Player'ı aç") { services.showMain() }
        }
    }

    private var favoritesStrip: some View {
        let channels = Array((model.favorites(of: .live) + model.recentChannels.filter { !model.isFavorite($0) }).prefix(9))
        return HStack(spacing: 8) {
            if channels.isEmpty {
                Text("Favori kanal eklediğinizde burada görünür.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            ForEach(channels) { channel in
                Button { services.play(channel) } label: {
                    CachedImage(url: channel.logo, maxPixelSize: 128) {
                        Text(String(channel.name.prefix(2))).font(.system(size: 11, weight: .bold))
                    }
                    .frame(width: 30, height: 24)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 9).fill(channel.id == player.current?.id ? .white.opacity(0.28) : .white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(channel.name)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct IslandButton: View {
    let icon: String
    var size: CGFloat = 14
    let help: LocalizedStringKey
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 32, height: 30)
                .background(Circle().fill(.white.opacity(hovering && isEnabled ? 0.14 : 0)))
                .contentShape(Circle())
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct ProgressRing: View {
    let value: Double

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: 2.5)
            Circle().trim(from: 0, to: min(max(value, 0), 1)).stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Three bouncing bars (playing) or flat bars (paused).
struct EqualizerBars: View {
    let active: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<3) { i in
                Capsule().fill(.white)
                    .frame(width: 3, height: active ? (phase ? [11, 5, 8][i] : [4, 12, 6][i]) : 3)
                    .animation(active ? .easeInOut(duration: [0.45, 0.35, 0.5][i]).repeatForever(autoreverses: true) : .default, value: phase)
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .onAppear { phase.toggle() }
    }
}

extension Notification.Name {
    static let toggleMiniPlayer = Notification.Name("toggleMiniPlayer")
}
