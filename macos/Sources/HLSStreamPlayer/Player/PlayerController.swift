#if os(macOS)
import AppKit
typealias PlatformView = NSView
#else
import UIKit
typealias PlatformView = UIView
#endif
import AVFoundation
import CoreImage
import ImageIO
import StreamCore
import Observation
import VLCKit

/// Plays streams with libVLC (every container/codec live streams use) and falls back to AVFoundation when
/// VLC cannot open an HTTP(S) stream — e.g. hosts where VLCKit's TLS handshake fails.
/// Exposes observable playback state to SwiftUI.
@MainActor
@Observable
final class PlayerController: NSObject {
    enum State: Equatable {
        case idle, opening, buffering, playing, paused, ended
        case error(String)
    }

    enum Engine { case vlc, avFoundation }

    /// Moments the rest of the app surfaces to the user (notch island toasts, notifications).
    enum Event {
        case reconnecting
        case failed(String)
        case sleepTimerFired
    }

    enum SleepTimer: Equatable {
        case at(Date)
        case endOfItem
    }

    struct Track: Identifiable, Hashable {
        let id: Int        // index in the engine's track list
        let name: String
        let isSelected: Bool
    }

    enum AspectMode: String, CaseIterable, Identifiable {
        case fit = "Sığdır", fill = "Doldur", ratio16x9 = "16:9", ratio4x3 = "4:3"
        var id: String { rawValue }
    }

    private(set) var current: PlaylistItem?
    private(set) var queue: [PlaylistItem] = []
    private(set) var state: State = .idle {
        didSet { if state != oldValue { notifyObservers() } }
    }
    private(set) var engine: Engine = .vlc
    private(set) var time: Double = 0        // seconds
    private(set) var duration: Double = 0    // seconds, 0 for live
    private(set) var isSeekable = false
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    var aspectMode: AspectMode = .fit { didSet { applyAspect() } }
    var volume: Int = 100 {
        didSet {
            applyVolume()
            UserDefaults.standard.set(volume, forKey: "volume")
        }
    }
    /// Stops playback at a time or when the current movie/episode ends; the volume fades out over the last 30 s.
    var sleepTimer: SleepTimer? {
        didSet { if sleepTimer == nil { fadeFactor = 1 } }
    }
    var sleepRemaining: TimeInterval? {
        if case .at(let date) = sleepTimer { return max(0, date.timeIntervalSinceNow) }
        return nil
    }
    /// The player prefers AVFoundation for HDR titles so macOS can render them in HDR (EDR).
    var isHDR: Bool { current.map { Self.looksHDR($0.name) } ?? false }
    var isMuted = false {
        didSet {
            vlc.audio?.isMuted = isMuted
            av.isMuted = isMuted
        }
    }

    /// Hosts whichever engine's video view is active.
    /// Hosts whichever engine's video view is active (shared by the macOS and iOS apps).
    @ObservationIgnored let videoView = PlatformView()
    #if os(macOS)
    @ObservationIgnored private let vlcView = VLCVideoView()
    #else
    @ObservationIgnored private let vlcView = UIView()
    #endif
    @ObservationIgnored private let avView = AVLayerView()
    #if os(macOS)
    /// VLC's default macOS output (an NSOpenGLView) aborts the app when the first picture arrives before the view
    /// has its surface, e.g. when one episode follows another. The layer output has the same renderer without that race.
    @ObservationIgnored private let vlc = VLCMediaPlayer(options: ["--vout=caopengllayer"])
    #else
    @ObservationIgnored private let vlc = VLCMediaPlayer()
    #endif
    @ObservationIgnored private let av = AVPlayer()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var retryCount = 0
    /// Advanced Playback settings, read when an item is opened (changes apply from the next stream on).
    @ObservationIgnored private var settings = PlaybackSettings.load()
    @ObservationIgnored private var freeze = FreezeDetector(timeout: 0)
    @ObservationIgnored private var retryPending = false
    /// Shown under the spinner while reconnecting ("Reconnecting… 2/5").
    private(set) var reconnectNote: String?
    @ObservationIgnored private var didStartPlaying = false
    @ObservationIgnored private var userPaused = false
    /// Where VLC still has to seek to after opening (see `applyPendingStart`).
    @ObservationIgnored private var pendingStart: Double?
    @ObservationIgnored private var triedFallback = false
    @ObservationIgnored private var lastSavedTime: Double = 0
    @ObservationIgnored weak var appModel: AppModel?
    @ObservationIgnored private var fadeFactor: Double = 1 { didSet { if fadeFactor != oldValue { applyVolume() } } }
    @ObservationIgnored private var pausedBySystem = false
    /// Called after every tick and state change (system Now Playing, Handoff, notch island…).
    @ObservationIgnored var observers: [@MainActor () -> Void] = []
    @ObservationIgnored var onEvent: (@MainActor (Event) -> Void)?
    @ObservationIgnored private(set) lazy var nowPlaying = NowPlayingCenter(player: self)

    /// For the AirPlay route picker (video routes need the AVPlayer).
    var avPlayer: AVPlayer { av }

    var isLive: Bool { current?.type == .live || (duration <= 0 && !isSeekable) }
    var isPlaying: Bool { state == .playing }
    var currentIndex: Int? { current.flatMap { cur in queue.firstIndex { $0.id == cur.id } } }
    var hasNext: Bool { upcoming != nil }
    /// The first episode of the next season, once `current` is the last one of its season.
    private var nextSeason: (episode: PlaylistItem, queue: [PlaylistItem])?
    /// What "next" plays: the following entry of the queue or, after a season's last episode, the next season.
    private var upcoming: (item: PlaylistItem, queue: [PlaylistItem])? {
        if let index = currentIndex, index + 1 < queue.count { return (queue[index + 1], queue) }
        return nextSeason.map { ($0.episode, $0.queue) }
    }

    /// The "Next Episode" button near the end of a series episode.
    struct NextPrompt: Equatable {
        var episode: PlaylistItem
        /// Seconds until it starts by itself; nil when it only starts on a click.
        var countdown: Double?
    }
    /// The viewer closed the button: this episode plays to its end and nothing follows automatically.
    private(set) var nextDismissed = false
    var nextPrompt: NextPrompt? {
        guard settings.showNext, current?.type == .series, sleepTimer != .endOfItem else { return nil }
        if state == .ended { return upcoming.map { NextPrompt(episode: $0.item) } }
        guard !nextDismissed, let left = closingSeconds, let next = upcoming else { return nil }
        return NextPrompt(episode: next.item, countdown: settings.autoNext ? left : nil)
    }
    var nextColor: PlaybackSettings.NextColor { settings.nextColor }
    /// Seconds left once a series episode is about to end.
    private var closingSeconds: Double? {
        guard current?.type == .series, state == .playing || state == .paused || state == .buffering else { return nil }
        return NextEpisode.closingSeconds(position: time, duration: duration, countdown: settings.nextSeconds)
    }
    var hasPrevious: Bool { currentIndex.map { $0 > 0 } ?? false }

    override init() {
        super.init()
        #if os(macOS)
        videoView.wantsLayer = true
        videoView.layer?.backgroundColor = NSColor.black.cgColor
        vlcView.backColor = .black
        #else
        videoView.backgroundColor = .black
        vlcView.backgroundColor = .black
        #endif
        vlc.drawable = vlcView
        vlc.delegate = self
        avView.playerLayer.player = av
        av.allowsExternalPlayback = true
        let saved = UserDefaults.standard.object(forKey: "volume") as? Int
        volume = saved ?? 100
        show(vlcView)
        observers.append { [weak self] in self?.nowPlaying.update() }
    }

    private func notifyObservers() {
        for observer in observers { observer() }
    }

    private func applyVolume() {
        let effective = Double(volume) * fadeFactor
        vlc.audio?.volume = Int32(effective)
        av.volume = Float(min(effective, 100)) / 100
    }

    // MARK: Playback

    /// `finished`: the current episode counts as watched although its credits were skipped.
    func open(_ item: PlaylistItem, queue: [PlaylistItem], startAt: Double? = nil, finished: Bool = false) {
        saveProgress(finished: finished)
        nextDismissed = false
        current = item
        self.queue = queue.isEmpty ? [item] : queue
        retryCount = 0
        triedFallback = false
        reconnectNote = nil
        settings = PlaybackSettings.load()
        freeze = FreezeDetector(timeout: TimeInterval(settings.freeze))
        lastSavedTime = startAt ?? 0
        appModel?.recordWatched(item)
        findNextSeason()
        start(item, startAt: startAt, engine: engine(for: item))
        notifyObservers()
    }

    /// Looks up what follows a season's last episode. The show's episodes may have to be fetched first
    /// (Xtream, started from "Continue Watching"); then the season also becomes the queue.
    private func findNextSeason() {
        nextSeason = nil
        guard let item = current, item.type == .series, let appModel else { return }
        let apply = { [weak self] (seasons: [Season]) in
            guard let self, let next = NextEpisode.following(item, in: seasons) else { return }
            nextSeason = (next.episode, next.season.episodes)
        }
        let known = appModel.seasons(of: item)
        guard known.isEmpty else { return apply(known) }
        Task { [weak self] in
            let seasons = await appModel.loadSeasons(of: item)
            guard let self, current?.id == item.id, !seasons.isEmpty else { return }
            if self.queue.count == 1, let season = appModel.season(containing: item) { self.queue = season.episodes }
            apply(seasons)
        }
    }

    func dismissNext() { nextDismissed = true }

    /// Plays the n-th entry of the queue (number keys in the player).
    func play(at index: Int) {
        guard queue.indices.contains(index) else { return }
        open(queue[index], queue: queue, startAt: appModel?.resumePosition(for: queue[index]))
    }

    static func looksHDR(_ title: String) -> Bool {
        let t = title.uppercased()
        return t.contains("HDR") || t.contains("DOLBY VISION") || t.contains("[DV]") || t.contains(" DV ")
    }

    /// AVFoundation only plays HLS and MP4-family files.
    static func avFoundationPlays(_ item: PlaylistItem) -> Bool {
        ["m3u8", "mp4", "m4v", "mov"].contains(item.url.pathExtension.lowercased())
    }

    /// AVFoundation renders HDR10 / HLG / Dolby Vision in HDR on EDR displays.
    static func preferredEngine(for item: PlaylistItem) -> Engine {
        looksHDR(item.name) && avFoundationPlays(item) ? .avFoundation : .vlc
    }

    /// The engine chosen in Settings › Playback, falling back to VLC for formats AVFoundation cannot play.
    private func engine(for item: PlaylistItem) -> Engine {
        switch settings.engine {
        case .automatic: Self.preferredEngine(for: item)
        case .vlc: .vlc
        case .avFoundation: Self.avFoundationPlays(item) ? .avFoundation : .vlc
        }
    }

    private func start(_ item: PlaylistItem, startAt: Double?, engine: Engine) {
        stopEngines()
        self.engine = engine
        time = startAt ?? 0
        duration = 0
        isSeekable = false
        audioTracks = []
        subtitleTracks = []
        avGroups = [:]
        didStartPlaying = false
        userPaused = false
        retryPending = false
        freeze.reset(now: Date.timeIntervalSinceReferenceDate)
        state = .opening

        switch engine {
        case .vlc: startVLC(item, startAt: startAt)
        case .avFoundation: startAV(item, startAt: startAt)
        }
        applyAspect()
        startTimer()
    }

    private func startVLC(_ item: PlaylistItem, startAt: Double?) {
        show(vlcView)
        guard let media = VLCMedia(url: item.url) else {
            state = .error(String(localized: "Geçersiz yayın adresi."))
            return
        }
        // Live streams favour low latency, VOD favours smooth playback.
        media.addOption(":network-caching=\(item.type == .live ? 2000 : 4000)")
        media.addOption(":http-reconnect")
        if let ua = item.userAgent { media.addOption(":http-user-agent=\(ua)") }
        if let ref = item.referrer { media.addOption(":http-referrer=\(ref)") }
        // Not ":start-time": VLC 4 then counts time and seeks from that point, so the position shown and saved,
        // the remaining time and every seek would be off by it.
        pendingStart = startAt.flatMap { $0 > 0 ? $0 : nil }
        vlc.media = media
        vlc.play()
        applyVolume()
        vlc.audio?.isMuted = isMuted
    }

    /// Continues where the viewer left off, as soon as VLC can seek.
    private func applyPendingStart() {
        guard let start = pendingStart, vlc.isSeekable else { return }
        pendingStart = nil
        vlc.time = VLCTime(number: NSNumber(value: Int64(start * 1000)))
        time = start
    }

    private func startAV(_ item: PlaylistItem, startAt: Double?) {
        pendingStart = nil
        show(avView)
        var headers: [String: String] = [:]
        if let ua = item.userAgent { headers["User-Agent"] = ua }
        if let ref = item.referrer { headers["Referer"] = ref }
        let asset = AVURLAsset(url: item.url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.add(avVideoOutput)
        av.replaceCurrentItem(with: playerItem)
        if let startAt, startAt > 0 {
            av.seek(to: CMTime(seconds: startAt, preferredTimescale: 600))
        }
        applyVolume()
        av.isMuted = isMuted
        av.play()
    }

    @ObservationIgnored private let avVideoOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ])

    private func show(_ view: PlatformView) {
        guard view.superview !== videoView else { return }
        videoView.subviews.forEach { $0.removeFromSuperview() }
        view.frame = videoView.bounds
        #if os(macOS)
        view.autoresizingMask = [.width, .height]
        #else
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif
        videoView.addSubview(view)
    }

    private func stopEngines() {
        if vlc.media != nil { vlc.stop() }
        av.pause()
        av.replaceCurrentItem(with: nil)
    }

    func togglePause() {
        switch state {
        case .playing, .buffering:
            userPaused = true
            engine == .vlc ? vlc.pause() : av.pause()
            if engine == .avFoundation { state = .paused }
        case .paused:
            userPaused = false
            engine == .vlc ? vlc.play() : av.play()
        case .ended, .error:
            if let current {
                nextDismissed = false
                retryCount = 0
                start(current, startAt: nil, engine: engine)
            }
        default: break
        }
    }

    func stop() {
        saveProgress()
        timer?.invalidate()
        timer = nil
        stopEngines()
        current = nil
        sleepTimer = nil
        pausedBySystem = false
        state = .idle
        notifyObservers()
    }

    // MARK: System integration

    /// Screen locked / lid closed / system sleep: pause, and remember that it was not the user.
    func pauseForSystem() {
        guard current != nil, state == .playing || state == .buffering else { return }
        pausedBySystem = true
        togglePause()
    }

    /// Back from lock / sleep: VOD continues where it was, live streams reconnect (the old connection is stale).
    func resumeAfterSystem() {
        guard pausedBySystem, let current else { return }
        pausedBySystem = false
        if isLive {
            retryCount = 0
            start(current, startAt: nil, engine: engine)
        } else if state == .paused {
            togglePause()
        }
    }

    /// AirPlay sends video only from AVPlayer: move the stream over before a route is picked. Xtream live
    /// channels are raw MPEG-TS, which AVPlayer cannot read, but the same stream is also served as HLS.
    func prepareForExternalPlayback() {
        guard let current, engine != .avFoundation else { return }
        var item = current
        if item.url.pathExtension.lowercased() == "ts", item.url.path.contains("/live/"),
           let hls = URL(string: item.url.absoluteString.replacingOccurrences(of: ".ts", with: ".m3u8", options: [.backwards, .anchored])) {
            item = PlaylistItem(id: current.id, name: current.name, url: hls, logo: current.logo, group: current.group,
                                tvgID: current.tvgID, duration: current.duration, userAgent: current.userAgent,
                                referrer: current.referrer, type: current.type)
        }
        triedFallback = true
        start(item, startAt: isLive ? nil : time, engine: .avFoundation)
    }

    /// A small still of the current picture (the notch island's preview).
    func snapshot(maxWidth: Int = 480) async -> CGImage? {
        guard current != nil, state == .playing || state == .paused else { return nil }
        switch engine {
        case .avFoundation:
            let now = av.currentTime()
            guard let buffer = avVideoOutput.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) else { return nil }
            let image = CIImage(cvPixelBuffer: buffer)
            let scale = min(1, CGFloat(maxWidth) / image.extent.width)
            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            return Self.ciContext.createCGImage(scaled, from: scaled.extent)
        case .vlc:
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("hlsstreamplayer-snapshot.png").path
            try? FileManager.default.removeItem(atPath: path)
            let size = vlc.videoSize
            let height = size.width > 0 ? Int(CGFloat(maxWidth) * size.height / size.width) : maxWidth * 9 / 16
            vlc.saveVideoSnapshot(at: path, withWidth: Int32(maxWidth), andHeight: Int32(height))
            // libVLC writes the file asynchronously.
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(80))
                if let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                   let image = CGImageSourceCreateImageAtIndex(source, 0, nil) { return image }
            }
            return nil
        }
    }

    @ObservationIgnored private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    func seek(to seconds: Double) {
        guard isSeekable else { return }
        let clamped = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        pendingStart = nil
        switch engine {
        case .vlc: vlc.time = VLCTime(number: NSNumber(value: Int64(clamped * 1000)))
        case .avFoundation: av.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        }
        time = clamped
    }

    func seek(by offset: Double) { seek(to: time + offset) }

    func playNext() {
        guard let next = upcoming else { return }
        let finished = current?.type == .series && (state == .ended && time >= duration - 15 || closingSeconds != nil)
        open(next.item, queue: next.queue, startAt: appModel?.resumePosition(for: next.item), finished: finished)
    }

    func playPrevious() {
        guard let index = currentIndex, index > 0 else { return }
        open(queue[index - 1], queue: queue, startAt: appModel?.resumePosition(for: queue[index - 1]))
    }

    // MARK: Tracks

    func refreshTracks() {
        switch engine {
        case .vlc:
            audioTracks = vlc.audioTracks.enumerated().map { Track(id: $0.offset, name: $0.element.trackName, isSelected: $0.element.isSelected) }
            subtitleTracks = vlc.textTracks.enumerated().map { Track(id: $0.offset, name: $0.element.trackName, isSelected: $0.element.isSelected) }
        case .avFoundation:
            guard let item = av.currentItem else { return }
            Task {
                avGroups[.audible] = try? await item.asset.loadMediaSelectionGroup(for: .audible)
                avGroups[.legible] = try? await item.asset.loadMediaSelectionGroup(for: .legible)
                guard av.currentItem === item else { return }
                audioTracks = avTracks(.audible)
                subtitleTracks = avTracks(.legible)
            }
        }
    }

    func selectAudioTrack(_ track: Track) {
        switch engine {
        case .vlc: vlc.selectTrack(at: track.id, type: .audio)
        case .avFoundation: selectAVOption(track, in: .audible)
        }
        refreshTracks()
    }

    func selectSubtitleTrack(_ track: Track?) {
        switch engine {
        case .vlc:
            if let track { vlc.selectTrack(at: track.id, type: .text) } else { vlc.deselectAllTextTracks() }
        case .avFoundation:
            selectAVOption(track, in: .legible)
        }
        refreshTracks()
    }

    /// Loads an external subtitle file (.srt, .ass, …). Only supported by the VLC engine.
    func addSubtitleFile(_ url: URL) {
        guard engine == .vlc else { return }
        vlc.addPlaybackSlave(url, type: .subtitle, enforce: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refreshTracks() }
    }

    @ObservationIgnored private var avGroups: [AVMediaCharacteristic: AVMediaSelectionGroup] = [:]

    private func avSelectionGroup(_ characteristic: AVMediaCharacteristic) -> AVMediaSelectionGroup? {
        avGroups[characteristic] ?? nil
    }

    private func avTracks(_ characteristic: AVMediaCharacteristic) -> [Track] {
        guard let item = av.currentItem, let group = avSelectionGroup(characteristic) else { return [] }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        return group.options.enumerated().map { Track(id: $0.offset, name: $0.element.displayName, isSelected: $0.element == selected) }
    }

    private func selectAVOption(_ track: Track?, in characteristic: AVMediaCharacteristic) {
        guard let item = av.currentItem, let group = avSelectionGroup(characteristic) else { return }
        item.select(track.flatMap { group.options.indices.contains($0.id) ? group.options[$0.id] : nil }, in: group)
    }

    private func applyAspect() {
        switch aspectMode {
        case .fit:
            setVLCFill(false)
            vlc.videoAspectRatio = nil
            avView.playerLayer.videoGravity = .resizeAspect
        case .fill:
            vlc.videoAspectRatio = nil
            setVLCFill(true)
            avView.playerLayer.videoGravity = .resizeAspectFill
        case .ratio16x9, .ratio4x3:
            setVLCFill(false)
            vlc.videoAspectRatio = aspectMode.rawValue
            avView.playerLayer.videoGravity = .resize
        }
    }

    private func setVLCFill(_ fill: Bool) {
        #if os(macOS)
        vlcView.fillScreen = fill
        #else
        // iOS has no VLCVideoView: crop the picture to the screen's aspect ratio instead.
        let size = videoView.bounds.size
        if fill, size.width > 0, size.height > 0 {
            vlc.setCropRatioWithNumerator(UInt32(size.width), denominator: UInt32(size.height))
        } else {
            vlc.setCropRatioWithNumerator(0, denominator: 0)
        }
        #endif
    }

    // MARK: Progress

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard current != nil else { return }
        switch engine {
        case .vlc:
            if let ms = vlc.time.value?.doubleValue {
                // Until then `time` stays at the saved position; a stream that cannot seek plays from its start.
                if pendingStart != nil, ms > 5000, !vlc.isSeekable { pendingStart = nil }
                if pendingStart == nil { time = ms / 1000 } else { applyPendingStart() }
            }
            if let ms = vlc.media?.length.value?.doubleValue, ms > 0 { duration = ms / 1000 }
            isSeekable = vlc.isSeekable
            // Elementary streams are often announced after the "playing" event.
            if state == .playing, audioTracks.isEmpty, !vlc.audioTracks.isEmpty { refreshTracks() }
        case .avFoundation:
            tickAV()
        }
        if abs(time - lastSavedTime) > 15 { saveProgress() }
        checkFreeze()
        tickSleepTimer()
        notifyObservers()
    }

    /// A live stream that stands still without an error (frozen picture, endless spinner) is reconnected.
    private func checkFreeze() {
        guard settings.freeze > 0, let current else { return }
        let now = Date.timeIntervalSinceReferenceDate
        let moving = switch state { case .opening, .buffering, .playing: true; default: false }
        guard current.type == .live, moving, !userPaused, !retryPending else {
            freeze.reset(now: now)
            return
        }
        if freeze.check(position: time, now: now) {
            handleFailure(String(localized: "Yayın dondu."), openFailed: !didStartPlaying)
        }
    }

    private func tickSleepTimer() {
        guard case .at(let date) = sleepTimer else { return }
        let remaining = date.timeIntervalSinceNow
        if remaining <= 0 {
            sleepTimer = nil
            if isPlaying || state == .buffering { togglePause() }
            onEvent?(.sleepTimerFired)
        } else {
            fadeFactor = min(1, remaining / 30)
        }
    }

    /// AVPlayer state is polled rather than observed via KVO — simpler and the UI refreshes at this rate anyway.
    private func tickAV() {
        guard let item = av.currentItem else { return }
        let t = av.currentTime().seconds
        if t.isFinite { time = t }
        let d = item.duration.seconds
        duration = d.isFinite ? d : 0
        isSeekable = duration > 0

        if item.status == .failed {
            av.replaceCurrentItem(with: nil)  // so the next tick does not report the same failure again
            handleFailure(item.error?.localizedDescription ?? String(localized: "Yayın açılamadı."), openFailed: !didStartPlaying)
            return
        }
        if duration > 0, time >= duration - 0.5, av.timeControlStatus == .paused, state == .playing {
            handleEnded()
            return
        }
        switch av.timeControlStatus {
        case .playing:
            if state != .playing {
                state = .playing
                didStartPlaying = true
                retryCount = 0
                reconnectNote = nil
                refreshTracks()
            }
        case .waitingToPlayAtSpecifiedRate:
            if state != .paused { state = didStartPlaying ? .buffering : .opening }
        case .paused:
            if state == .playing { state = .paused }
        @unknown default: break
        }
    }

    private func saveProgress(finished: Bool = false) {
        guard let current, current.type != .live, time > 0 else { return }
        lastSavedTime = time
        appModel?.saveResumePosition(finished && duration > 0 ? duration : time, duration: duration, for: current)
    }

    fileprivate func handleVLCState(_ newState: VLCMediaPlayerState) {
        guard engine == .vlc else { return }
        // Events are delivered asynchronously; a "stopped" from the previous media can arrive after
        // a new one was started. Trust the player's current state for terminal events.
        if newState == .stopped || newState == .error, vlc.state != newState { return }
        switch newState {
        case .opening: state = .opening
        case .buffering: if state != .playing && state != .paused { state = .buffering }
        case .playing:
            state = .playing
            didStartPlaying = true
            retryCount = 0
            reconnectNote = nil
            applyPendingStart()
            refreshTracks()
        // VLC 4 emits transient "paused" events while re-syncing live HLS; only a user pause is a pause.
        case .paused: state = userPaused ? .paused : .buffering
        case .error: handleFailure(String(localized: "Yayın açılamadı. Bağlantıyı veya playlist adresini kontrol edin."), openFailed: !didStartPlaying)
        case .stopped:
            guard let current, state != .idle else { return }
            if current.type == .live {
                // Live streams that drop are reconnected automatically.
                handleFailure(String(localized: "Yayın bağlantısı kesildi."), openFailed: !didStartPlaying)
            } else if duration > 0, time >= duration - 15 {
                handleEnded()
            } else if !didStartPlaying {
                handleFailure(String(localized: "Yayın açılamadı."), openFailed: true)
            } else {
                state = .ended
            }
        case .stopping: break
        @unknown default: break
        }
    }

    private func handleEnded() {
        guard let current else { return }
        state = .ended
        appModel?.saveResumePosition(duration, duration: duration, for: current)
        if sleepTimer == .endOfItem {
            sleepTimer = nil
            onEvent?(.sleepTimerFired)
            return
        }
        if current.type == .series, settings.autoNext, !nextDismissed { playNext() }
    }

    private func handleFailure(_ message: String, openFailed: Bool) {
        guard let current, state != .idle else { return }
        let scheme = current.url.scheme?.lowercased()
        if openFailed, !triedFallback, scheme == "http" || scheme == "https" {
            triedFallback = true
            start(current, startAt: time > 0 ? time : nil, engine: engine == .vlc ? .avFoundation : .vlc)
            return
        }
        guard let wait = settings.retryDelay(attempt: retryCount + 1) else {
            reconnectNote = nil
            state = .error(message)
            onEvent?(.failed(message))
            return
        }
        retryCount += 1
        state = .buffering
        retryPending = true
        reconnectNote = settings.retries > 0
            ? String(localized: "Yeniden bağlanılıyor… \(retryCount)/\(settings.retries)")
            : String(localized: "Yeniden bağlanılıyor… \(retryCount)")
        onEvent?(.reconnecting)
        let resumeAt = current.type == .live ? nil : time
        let engine = self.engine
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.current?.id == current.id, self.state == .buffering else { return }
            self.start(current, startAt: resumeAt, engine: engine)
        }
    }
}

extension PlayerController: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        DispatchQueue.main.async { self.handleVLCState(newState) }
    }
}

#if os(macOS)
/// Layer-backed view whose backing layer is an AVPlayerLayer.
final class AVLayerView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        playerLayer.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func makeBackingLayer() -> CALayer { playerLayer }
}
#else
/// View whose layer is an AVPlayerLayer.
final class AVLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
#endif
