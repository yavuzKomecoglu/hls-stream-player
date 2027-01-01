import AppKit
import StreamCore
import SwiftUI
import UniformTypeIdentifiers

struct VideoSurface: NSViewRepresentable {
    let player: PlayerController

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        attach(to: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if player.videoView.superview !== nsView { attach(to: nsView) }
    }

    private func attach(to container: NSView) {
        let video = player.videoView
        video.removeFromSuperview()
        video.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(video)
        NSLayoutConstraint.activate([
            video.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            video.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            video.topAnchor.constraint(equalTo: container.topAnchor),
            video.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}

/// Hands the hosting NSWindow to SwiftUI. Full screen used `NSApp.keyWindow`, which is nil or the
/// wrong window at the moment a control is clicked; the player now always targets its own window.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { onWindow(window) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { if let window = nsView.window { onWindow(window) } }
    }
}

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow

    @State private var window: NSWindow?
    @State private var isFullScreen = false
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showQueue = false
    @State private var scrubTime: Double?
    @State private var hoveringControls = false
    @FocusState private var focused: Bool
    // Mini player (floating, always on top).
    @State private var isMini = false
    @State private var savedFrame: NSRect?
    @State private var savedBehavior: NSWindow.CollectionBehavior?
    @State private var enterMiniAfterFullScreen = false
    // Number keys / trackpad / channel info card.
    @State private var digits = ""
    @State private var digitTask: Task<Void, Never>?
    @State private var gesture = ScrollGestureState()
    @State private var infoCard: InfoCard?
    @State private var infoTask: Task<Void, Never>?
    @State private var osd: String?
    @State private var osdTask: Task<Void, Never>?

    struct InfoCard: Equatable {
        var item: PlaylistItem
        var number: Int?
        var epg: EPGNowNext?
    }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(player: player)
                .overlay {
                    PlayerInputCatcher(
                        onClick: {
                            if showQueue { showQueue = false } else { player.togglePause() }
                            showControls()
                        },
                        onDoubleClick: { isMini ? setMini(false) : toggleFullScreen() },
                        onMouseMove: { showControls() },
                        onScroll: handleScroll,
                        onMagnify: handleMagnify,
                        dragsWindow: isMini,
                        onWindowDragEnded: snapMiniToCorner
                    )
                }

            statusOverlay

            if isMini {
                if controlsVisible { miniControls.transition(.opacity) }
            } else {
                VStack(spacing: 0) {
                    if controlsVisible || showQueue { topBar.transition(.move(edge: .top).combined(with: .opacity)) }
                    Spacer(minLength: 0)
                    if controlsVisible || showQueue { controlPanel.transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
            }

            overlays

            if showQueue && !isMini {
                HStack {
                    Spacer()
                    QueuePanel(close: { showQueue = false })
                        .frame(width: 340)
                        // Sits between the title bar and the control panel so neither is covered.
                        .padding(.top, 86)
                        .padding(.bottom, controlPanelHeight + 36)
                        .padding(.trailing, 24)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: isMini ? 288 : 720, minHeight: isMini ? 162 : 405)
        .background(WindowAccessor { attach($0) })
        .navigationTitle(player.current?.name ?? String(localized: "Oynatıcı"))
        .onContinuousHover { phase in
            if case .active = phase { showControls() }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            showControls()
        }
        .onDisappear {
            player.stop()
            showQueue = false
            if isMini { setMini(false) }
        }
        .onChange(of: player.current?.id) { showInfoCard() }
        .onReceive(NotificationCenter.default.publisher(for: .toggleMiniPlayer)) { _ in toggleMini() }
        .onKeyPress(action: handleKey)
        // SwiftUI keeps a closed `Window` scene's view alive, so onDisappear is not reliable: stop playback
        // when the player window itself closes.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let window, (note.object as? NSWindow) === window {
                player.stop()
                showQueue = false
                if isMini { setMini(false) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            if (note.object as? NSWindow) === window { isFullScreen = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            if (note.object as? NSWindow) === window {
                isFullScreen = false
                if enterMiniAfterFullScreen {
                    enterMiniAfterFullScreen = false
                    setMini(true)
                }
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .debugToggleFullScreen)) { _ in toggleFullScreen() }
        .onReceive(NotificationCenter.default.publisher(for: .debugToggleQueue)) { _ in showQueue.toggle() }
        #endif
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showQueue)
        .preferredColorScheme(.dark)
    }

    private var controlPanelHeight: CGFloat { player.isLive || player.duration <= 0 ? 76 : 112 }

    // MARK: Overlays

    @ViewBuilder private var statusOverlay: some View {
        switch player.state {
        case .opening, .buffering:
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .padding(26)
                    .background(.ultraThinMaterial, in: Circle())
                if let note = player.reconnectNote {
                    Text(note).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).shadow(radius: 3)
                }
            }
            .allowsHitTesting(false)
        case .error(let message):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(.yellow)
                Text(message).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                Button("Tekrar Dene") { player.togglePause() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(30)
            .frame(maxWidth: 420)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        case .paused:
            Image(systemName: "play.fill")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .background(.ultraThinMaterial, in: Circle())
                .allowsHitTesting(false)
        default:
            EmptyView()
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            if let item = player.current {
                if item.type == .live {
                    CachedImage(url: item.logo) { Image(systemName: "tv") }
                        .frame(width: 54, height: 40)
                        .padding(6)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(item.type == .series ? (item.seriesName ?? item.name) : item.name)
                            .font(.system(size: 22, weight: .bold))
                            .lineLimit(1)
                        if player.isLive { LiveBadge() }
                        if player.isHDR { LiveBadge(text: player.engine == .avFoundation ? "HDR" : "HDR · SDR") }
                    }
                    Text(subtitle(item)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
            Spacer()
        }
        .foregroundStyle(.white)
        // Leave room for the traffic lights unless they are hidden in full screen.
        .padding(.leading, isFullScreen ? 36 : 36)
        .padding(.trailing, 36)
        .padding(.top, isFullScreen ? 30 : 44)
        .padding(.bottom, 40)
        .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }

    private func subtitle(_ item: PlaylistItem) -> String {
        if item.type == .series { return "\(episodeLabel(item)) — \(item.name)" }
        return item.group
    }

    private var controlPanel: some View {
        VStack(spacing: 10) {
            if !player.isLive && player.duration > 0 {
                HStack(spacing: 12) {
                    Text(formatTime(scrubTime ?? player.time)).monospacedDigit()
                    Scrubber(value: scrubTime ?? player.time, total: player.duration,
                             onScrub: { scrubTime = $0 },
                             onCommit: { player.seek(to: $0); scrubTime = nil })
                    Text("-" + formatTime(max(0, player.duration - (scrubTime ?? player.time)))).monospacedDigit()
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            }

            ZStack {
                HStack(spacing: 6) {
                    volumeControl
                    Spacer()
                    sleepMenu
                    tracksMenu
                    AirPlayButton(player: player)
                        .frame(width: 36, height: 36)
                        .help("AirPlay ile Apple TV'ye veya TV'ye gönder")
                    Button { toggleMini() } label: { Image(systemName: "pip.enter") }
                        .buttonStyle(PlayerIconButtonStyle())
                        .help("Mini oynatıcı — her zaman üstte (I)")
                    Button { showQueue.toggle() } label: { Image(systemName: showQueue ? "list.bullet.circle.fill" : "list.bullet") }
                        .buttonStyle(PlayerIconButtonStyle())
                        .help(player.isLive ? "Kanal listesi (L)" : "Oynatma listesi (L)")
                    Button { toggleFullScreen() } label: {
                        Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(PlayerIconButtonStyle())
                    .help(isFullScreen ? "Tam ekrandan çık (F)" : "Tam ekran (F)")
                }

                HStack(spacing: 10) {
                    Button { player.playPrevious() } label: { Image(systemName: "backward.end.fill") }
                        .buttonStyle(PlayerIconButtonStyle(size: 17))
                        .disabled(!player.hasPrevious)
                        .help(player.isLive ? "Önceki kanal (↑)" : "Önceki")
                    if !player.isLive {
                        Button { player.seek(by: -10) } label: { Image(systemName: "gobackward.10") }
                            .buttonStyle(PlayerIconButtonStyle(size: 19))
                            .help("10 sn geri (←)")
                    }
                    Button { player.togglePause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(PlayerIconButtonStyle(size: 26))
                    .help("Oynat / Duraklat (Boşluk)")
                    if !player.isLive {
                        Button { player.seek(by: 30) } label: { Image(systemName: "goforward.30") }
                            .buttonStyle(PlayerIconButtonStyle(size: 19))
                            .help("30 sn ileri (→)")
                    }
                    Button { player.playNext() } label: { Image(systemName: "forward.end.fill") }
                        .buttonStyle(PlayerIconButtonStyle(size: 17))
                        .disabled(!player.hasNext)
                        .help(player.isLive ? "Sonraki kanal (↓)" : "Sonraki")
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .frame(maxWidth: 980)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.08)))
                .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
        }
        .environment(\.colorScheme, .dark)
        .onHover { hoveringControls = $0 }
        .padding(.horizontal, 30)
        .padding(.bottom, 26)
    }

    private var volumeControl: some View {
        @Bindable var player = player
        return HStack(spacing: 4) {
            Button { player.isMuted.toggle() } label: {
                Image(systemName: player.isMuted || player.volume == 0 ? "speaker.slash.fill" : player.volume < 60 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
                    .frame(width: 22)
            }
            .buttonStyle(PlayerIconButtonStyle(size: 15))
            .help("Sessiz (M)")
            Scrubber(value: Double(player.isMuted ? 0 : player.volume), total: 150,
                     onScrub: { player.isMuted = false; player.volume = Int($0) }, onCommit: { player.volume = Int($0) })
                .frame(width: 96)
        }
    }

    private var tracksMenu: some View {
        @Bindable var player = player
        return Menu {
            Section("Ses") {
                if player.audioTracks.isEmpty { Text("Ses izi yok") }
                ForEach(player.audioTracks) { track in
                    Toggle(track.name, isOn: Binding(get: { track.isSelected }, set: { _ in player.selectAudioTrack(track) }))
                }
            }
            Section("Altyazı") {
                Toggle("Kapalı", isOn: Binding(get: { !player.subtitleTracks.contains(where: \.isSelected) }, set: { _ in player.selectSubtitleTrack(nil) }))
                ForEach(player.subtitleTracks) { track in
                    Toggle(track.name, isOn: Binding(get: { track.isSelected }, set: { _ in player.selectSubtitleTrack(track) }))
                }
                Button("Altyazı Dosyası Ekle…") { pickSubtitle() }
            }
            Section("Görüntü") {
                Picker("Görüntü Oranı", selection: $player.aspectMode) {
                    ForEach(PlayerController.AspectMode.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
            }
        } label: {
            Image(systemName: "captions.bubble")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .simultaneousGesture(TapGesture().onEnded { player.refreshTracks() })
        .help("Ses, altyazı ve görüntü")
    }

    // MARK: Actions

    private func attach(_ window: NSWindow) {
        guard self.window !== window else { return }
        self.window = window
        makePrimary(window)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        window.backgroundColor = .black
        isFullScreen = window.styleMask.contains(.fullScreen)
    }

    private func toggleFullScreen() {
        guard let window else { return }
        if isMini { setMini(false) }
        makePrimary(window)
        window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil)
    }

    /// SwiftUI marks `Window` scenes as auxiliary (`.auxiliary` + `.fullScreenAuxiliary`). macOS only lets such
    /// windows join another app's full-screen space, so `toggleFullScreen` silently did nothing. Re-flag the
    /// player as a primary window (SwiftUI may reset it, so this runs before every toggle).
    private func makePrimary(_ window: NSWindow) {
        var behavior = window.collectionBehavior
        behavior.remove([.auxiliary, .fullScreenAuxiliary, .fullScreenNone])
        behavior.insert([.primary, .fullScreenPrimary])
        window.collectionBehavior = behavior
    }

    private func showControls() {
        controlsVisible = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, player.isPlaying, scrubTime == nil, !hoveringControls, !showQueue else { return }
            controlsVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        showControls()
        switch press.key {
        case .space: player.togglePause()
        case .leftArrow: player.isLive ? player.playPrevious() : player.seek(by: -10)
        case .rightArrow: player.isLive ? player.playNext() : player.seek(by: 30)
        case .upArrow: player.isLive ? player.playPrevious() : (player.volume = min(150, player.volume + 10))
        case .downArrow: player.isLive ? player.playNext() : (player.volume = max(0, player.volume - 10))
        case .escape:
            if !digits.isEmpty { digits = ""; digitTask?.cancel() }
            else if showQueue { showQueue = false }
            else if player.nextPrompt != nil, player.state != .ended { player.dismissNext() }
            else if isMini { setMini(false) }
            else if isFullScreen { toggleFullScreen() }
            else { dismissWindow(id: "player") }
        default:
            if press.modifiers.isEmpty || press.modifiers == .numericPad, let digit = press.characters.first, digit.isASCII, digit.isNumber {
                typeDigit(digit)
                return .handled
            }
            switch press.characters.lowercased() {
            case "i": toggleMini()
            case "f": isMini ? setMini(false) : toggleFullScreen()
            case "m": player.isMuted.toggle()
            case "l": showQueue.toggle()
            case "g": MacServices.shared.showGuide()
            case "n": player.playNext()
            case "p": player.playPrevious()
            case "+", "=": player.volume = min(150, player.volume + 10)
            case "-": player.volume = max(0, player.volume - 10)
            default: return .ignored
            }
        }
        return .handled
    }

    // MARK: Overlays (number entry, channel info card, short notices)

    @ViewBuilder private var overlays: some View {
        if !digits.isEmpty {
            VStack {
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(digits).font(.system(size: isMini ? 34 : 64, weight: .bold, design: .rounded)).monospacedDigit()
                        if player.isLive, let index = Int(digits), player.queue.indices.contains(index - 1) {
                            Text(player.queue[index - 1].name).font(.system(size: isMini ? 11 : 15, weight: .semibold)).lineLimit(1)
                        } else if !player.isLive, let n = Int(digits), n < 10 {
                            Text((Double(n) / 10).formatted(.percent.locale(.app))).font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                Spacer()
            }
            .padding(.top, isMini ? 10 : 60)
            .padding(.trailing, isMini ? 10 : 36)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
        if let osd {
            Text(osd)
                .font(.system(size: isMini ? 12 : 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, isMini ? 10 : 110)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
        if let prompt = player.nextPrompt, !showQueue || isMini {
            NextEpisodeCard(prompt: prompt, color: player.nextColor, compact: isMini, play: { player.playNext() },
                            close: player.state == .ended ? nil : { player.dismissNext() })
                .onHover { hoveringControls = $0 }
                .onDisappear { hoveringControls = false }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, isMini ? 10 : 36)
                .padding(.bottom, isMini ? (controlsVisible ? 58 : 10) : (controlsVisible ? controlPanelHeight + 50 : 40))
                .transition(.opacity)
        }
        if let card = infoCard, !isMini {
            ChannelInfoCard(card: card)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 36)
                .padding(.bottom, (controlsVisible ? controlPanelHeight + 50 : 40))
                .allowsHitTesting(false)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    private var miniControls: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack {
                HStack(spacing: 2) {
                    Text(player.current?.name ?? "").font(.system(size: 11.5, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                    if player.isLive { Circle().fill(.red).frame(width: 6, height: 6) }
                    Spacer()
                    Button { setMini(false) } label: { Image(systemName: "pip.exit") }
                        .buttonStyle(PlayerIconButtonStyle(size: 12)).help("Büyüt (I)")
                    Button { dismissWindow(id: "player") } label: { Image(systemName: "xmark") }
                        .buttonStyle(PlayerIconButtonStyle(size: 12)).help("Kapat")
                }
                Spacer()
                HStack(spacing: 14) {
                    Button { player.playPrevious() } label: { Image(systemName: "backward.end.fill") }
                        .buttonStyle(PlayerIconButtonStyle(size: 14)).disabled(!player.hasPrevious)
                    Button { player.togglePause() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                        .buttonStyle(PlayerIconButtonStyle(size: 20))
                    Button { player.playNext() } label: { Image(systemName: "forward.end.fill") }
                        .buttonStyle(PlayerIconButtonStyle(size: 14)).disabled(!player.hasNext)
                }
                if !player.isLive, player.duration > 0 {
                    ProgressView(value: min(player.time / player.duration, 1)).tint(.white).controlSize(.mini).padding(.horizontal, 6)
                }
            }
            .padding(8)
        }
        .onHover { hoveringControls = $0 }
    }

    private var sleepMenu: some View {
        Menu {
            Section("Uyku Zamanlayıcısı") {
                Button("Kapalı") { player.sleepTimer = nil }
                ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                    Button("\(minutes) dakika sonra") { setSleep(.at(Date().addingTimeInterval(Double(minutes) * 60))) }
                }
                if !player.isLive {
                    Button(player.current?.type == .series ? "Bu bölüm bitince" : "Film bitince") { setSleep(.endOfItem) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: player.sleepTimer == nil ? "moon" : "moon.zzz.fill")
                    .font(.system(size: 17, weight: .semibold))
                if let remaining = player.sleepRemaining {
                    Text(formatTime(remaining)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                } else if player.sleepTimer == .endOfItem {
                    Text("Bitince").font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Uyku zamanlayıcısı")
    }

    private func setSleep(_ timer: PlayerController.SleepTimer) {
        player.sleepTimer = timer
        switch timer {
        case .at(let date): flash(String(localized: "Uyku zamanlayıcısı: \(Int((date.timeIntervalSinceNow / 60).rounded())) dk"))
        case .endOfItem: flash(player.current?.type == .series ? String(localized: "Uyku zamanlayıcısı: bölüm bitince") : String(localized: "Uyku zamanlayıcısı: film bitince"))
        }
    }

    private func flash(_ text: String) {
        withAnimation(.easeOut(duration: 0.15)) { osd = text }
        osdTask?.cancel()
        osdTask = Task {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { osd = nil }
        }
    }

    private func typeDigit(_ digit: Character) {
        guard player.current != nil else { return }
        if digits.count >= 4 { digits = "" }
        withAnimation(.easeOut(duration: 0.12)) { digits.append(digit) }
        digitTask?.cancel()
        digitTask = Task {
            try? await Task.sleep(for: .seconds(player.isLive ? 1.2 : 0.6))
            guard !Task.isCancelled else { return }
            let value = Int(digits) ?? 0
            withAnimation(.easeIn(duration: 0.2)) { digits = "" }
            if player.isLive {
                if player.queue.indices.contains(value - 1) { player.play(at: value - 1) } else { flash(String(localized: "\(value). kanal yok")) }
            } else if value < 10, player.duration > 0 {
                // Like YouTube: 0–9 jump to 0–90 %.
                player.seek(to: player.duration * Double(value) / 10)
            }
        }
    }

    private func showInfoCard() {
        infoTask?.cancel()
        guard let item = player.current, item.type == .live, !isMini else {
            infoCard = nil
            return
        }
        let number = player.currentIndex.map { $0 + 1 }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { infoCard = InfoCard(item: item, number: number) }
        infoTask = Task {
            if let epg = await model.nowNext(for: item), !Task.isCancelled, infoCard?.item.id == item.id {
                withAnimation(.easeOut(duration: 0.2)) { infoCard?.epg = epg }
            }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { infoCard = nil }
        }
    }

    private func handleScroll(_ event: NSEvent) {
        guard MacSettings.shared.trackpadGestures, player.current != nil else { return }
        for action in gesture.scroll(event, isLive: player.isLive) { perform(action) }
    }

    private func handleMagnify(_ event: NSEvent) {
        guard MacSettings.shared.trackpadGestures, let action = gesture.magnify(event) else { return }
        perform(action)
    }

    private func perform(_ action: ScrollGestureState.Action) {
        switch action {
        case .channel(let next):
            next ? player.playNext() : player.playPrevious()
        case .seek(let seconds):
            guard player.isSeekable else { return }
            player.seek(by: seconds)
            flash(String(localized: "\(seconds > 0 ? "+" : "")\(Int(seconds)) sn · \(formatTime(player.time))"))
        case .volume(let delta):
            player.isMuted = false
            player.volume = min(150, max(0, player.volume + delta))
            flash(String(localized: "Ses \((Double(player.volume) / 100).formatted(.percent.locale(.app)))"))
        case .enterFullScreen:
            if isMini { setMini(false) } else if !isFullScreen { toggleFullScreen() }
        case .exitFullScreen:
            if isFullScreen { toggleFullScreen() } else if !isMini { setMini(true) }
        }
    }

    // MARK: Mini player

    private func toggleMini() { setMini(!isMini) }

    /// Shrinks the player into a floating 16:9 window that stays above other apps (also full-screen ones)
    /// and on every desktop; restores the previous frame on the way back.
    private func setMini(_ mini: Bool) {
        guard let window, mini != isMini else { return }
        if mini && isFullScreen {
            enterMiniAfterFullScreen = true
            window.toggleFullScreen(nil)
            return
        }
        showQueue = false
        if mini {
            savedFrame = window.frame
            savedBehavior = window.collectionBehavior
            isMini = true
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .fullScreenNone]
            [.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = true }
            window.contentAspectRatio = NSSize(width: 16, height: 9)
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            let size = NSSize(width: 480, height: 270)
            window.setFrame(NSRect(x: visible.maxX - size.width - 20, y: visible.minY + 20, width: size.width, height: size.height),
                            display: true, animate: true)
        } else {
            isMini = false
            window.level = .normal
            window.contentResizeIncrements = NSSize(width: 1, height: 1)
            window.contentAspectRatio = .zero
            window.resizeIncrements = NSSize(width: 1, height: 1)
            if let savedBehavior { window.collectionBehavior = savedBehavior }
            makePrimary(window)
            [.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = false }
            if let savedFrame { window.setFrame(savedFrame, display: true, animate: true) }
        }
        showControls()
    }

    /// After a drag the mini player glides into the nearest screen corner.
    private func snapMiniToCorner() {
        guard isMini, let window, let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = window.frame
        let margin: CGFloat = 20
        let x = frame.midX < visible.midX ? visible.minX + margin : visible.maxX - frame.width - margin
        let y = frame.midY < visible.midY ? visible.minY + margin : visible.maxY - frame.height - margin
        window.setFrame(NSRect(x: x, y: y, width: frame.width, height: frame.height), display: true, animate: true)
    }

    private func pickSubtitle() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sub"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { player.addSubtitleFile(url) }
    }
}

/// Thin capsule slider that thickens on hover (Apple TV / QuickTime style).
struct Scrubber: View {
    let value: Double
    let total: Double
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let fraction = total > 0 ? min(max(value / total, 0), 1) : 0
            let active = hovering || dragging
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: max(0, geo.size.width * fraction))
            }
            .frame(height: active ? 8 : 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        onScrub(min(max(g.location.x / geo.size.width, 0), 1) * total)
                    }
                    .onEnded { g in
                        dragging = false
                        onCommit(min(max(g.location.x / geo.size.width, 0), 1) * total)
                    }
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: active)
        }
        .frame(height: 18)
    }
}

/// "Next Episode" near the end of a series episode, with the time left until it starts by itself.
private struct NextEpisodeCard: View {
    let prompt: PlayerController.NextPrompt
    let color: PlaybackSettings.NextColor
    let compact: Bool
    let play: () -> Void
    let close: (() -> Void)?

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            Button(action: play) {
                HStack(spacing: compact ? 7 : 12) {
                    Image(systemName: "forward.end.fill").font(.system(size: compact ? 11 : 17, weight: .semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sonraki Bölüm").font(.system(size: compact ? 11.5 : 15, weight: .semibold))
                        if !compact {
                            Text(verbatim: "\(prompt.episode.episodeCode) · \(prompt.episode.name)")
                                .font(.system(size: 12)).opacity(0.65).lineLimit(1).truncationMode(.tail)
                                .frame(maxWidth: 240, alignment: .leading)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    if let countdown = prompt.countdown {
                        Text(formatTime(countdown)).font(.system(size: compact ? 11.5 : 17, weight: .bold)).monospacedDigit()
                    }
                }
                .foregroundStyle(color == .white ? .black : .white)
                .padding(.horizontal, compact ? 11 : 18)
                .padding(.vertical, compact ? 7 : 11)
                .background {
                    RoundedRectangle(cornerRadius: compact ? 12 : 16).fill(background)
                        .strokeBorder(.white.opacity(color == .white ? 0 : 0.2))
                        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Sonraki bölüme geç (N)")
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: compact ? 10 : 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: compact ? 24 : 34, height: compact ? 24 : 34)
                        .background(.ultraThinMaterial, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Bu bölümü izlemeye devam et (Esc)")
            }
        }
    }

    /// Same colors as the TV apps (`.next-color-*` in styles.css).
    private var background: Color {
        switch color {
        case .white: .white
        case .dark: Color(red: 0x1c / 255, green: 0x1c / 255, blue: 0x22 / 255)
        case .blue: Color(red: 0x1d / 255, green: 0x3a / 255, blue: 0x5f / 255)
        case .green: Color(red: 0x1d / 255, green: 0x46 / 255, blue: 0x36 / 255)
        case .purple: Color(red: 0x42 / 255, green: 0x30 / 255, blue: 0x5f / 255)
        case .red: Color(red: 0x5c / 255, green: 0x26 / 255, blue: 0x30 / 255)
        }
    }
}

/// Channel / episode list shown inside the player for quick zapping.
private struct QueuePanel: View {
    @Environment(PlayerController.self) private var player
    let close: () -> Void
    @State private var filter = ""

    private var items: [PlaylistItem] {
        filter.isEmpty ? player.queue : player.queue.filter { SearchText.matches($0.searchKey, SearchText.fold(filter)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(player.isLive ? "Kanallar" : player.current?.type == .series ? "Bölümler" : "Oynatma Listesi").font(.system(size: 17, weight: .bold))
                Text("\(player.queue.count)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tertiaryText)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(PlayerIconButtonStyle(size: 13))
                    .help("Kapat (Esc)")
            }
            .padding(.leading, 18)
            .padding(.trailing, 10)
            .padding(.top, 12)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.tertiaryText)
                TextField("Ara", text: $filter).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            QueueRow(item: item, isCurrent: item.id == player.current?.id) {
                                player.open(item, queue: player.queue)
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
                }
                .onAppear { if let id = player.current?.id { proxy.scrollTo(id, anchor: .center) } }
            }
        }
        .foregroundStyle(.white)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.08)))
                .shadow(color: .black.opacity(0.45), radius: 30, y: 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .environment(\.colorScheme, .dark)
    }
}

private struct QueueRow: View {
    let item: PlaylistItem
    let isCurrent: Bool
    let action: () -> Void
    @Environment(AppModel.self) private var model
    @State private var hovering = false
    @State private var epg: EPGNowNext?

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CachedImage(url: item.logo) { Image(systemName: item.type == .live ? "tv" : "film").foregroundStyle(Theme.tertiaryText) }
                    .frame(width: 44, height: 30)
                    .padding(4)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.type == .series ? "\(item.episode.map { "\($0). " } ?? "")\(item.name)" : item.name)
                        .font(.system(size: 13, weight: isCurrent ? .bold : .medium))
                    if let now = epg?.now { Text(now.title).font(.system(size: 11)).foregroundStyle(Theme.secondaryText) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(isCurrent ? .white.opacity(0.16) : hovering ? .white.opacity(0.08) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .nowNext(of: item, model: model, $epg)
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "--:--" }
    let s = Int(seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
}

/// "Channel 12 · TRT 1 · Now: … · Next: …" card shown for a few seconds after zapping.
private struct ChannelInfoCard: View {
    let card: PlayerView.InfoCard

    var body: some View {
        HStack(spacing: 14) {
            if let number = card.number {
                Text("\(number)").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    .frame(minWidth: 44)
            }
            CachedImage(url: card.item.logo, maxPixelSize: 200) { Image(systemName: "tv").font(.system(size: 20)) }
                .frame(width: 64, height: 44)
                .padding(6)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(card.item.name).font(.system(size: 18, weight: .bold)).lineLimit(1)
                    LiveBadge()
                }
                if let now = card.epg?.now {
                    HStack(spacing: 8) {
                        Text("Şu an").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.tertiaryText)
                        Text(now.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text("\(now.start.formatted(date: .omitted, time: .shortened))–\(now.end.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                    }
                    ProgressView(value: now.progress()).tint(.white).frame(width: 260)
                }
                if let next = card.epg?.next {
                    HStack(spacing: 8) {
                        Text("Sıradaki").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.tertiaryText)
                        Text("\(next.start.formatted(date: .omitted, time: .shortened)) \(next.title)").font(.system(size: 12)).lineLimit(1)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                if card.epg == nil || card.epg?.isEmpty == true {
                    Text(card.item.group).font(.system(size: 12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: 560, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.08)))
                .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
        }
        .environment(\.colorScheme, .dark)
    }
}
