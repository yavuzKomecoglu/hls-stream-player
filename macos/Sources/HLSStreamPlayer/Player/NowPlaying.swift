import Foundation
import StreamCore
import MediaPlayer

/// Publishes the current item to the system "Now Playing" UI (Control Center, lock screen, the menu bar
/// Now Playing module) and routes media keys / AirPods / Control Center buttons back to the player.
/// Shared by the macOS and iOS apps.
@MainActor
final class NowPlayingCenter {
    private weak var player: PlayerController?
    private var lastItemID: String?
    private var lastState: PlayerController.State?
    private var lastElapsed: Double = 0
    private var lastUpdate = Date.distantPast
    private var artworkTask: Task<Void, Never>?

    init(player: PlayerController) {
        self.player = player
        registerCommands()
    }

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerController) -> Void) {
            command.isEnabled = true
            command.addTarget { [weak self] _ in
                guard let player = MainActor.assumeIsolated({ self?.player }), player.current != nil else { return .noActionableNowPlayingItem }
                MainActor.assumeIsolated { action(player) }
                return .success
            }
        }
        on(center.playCommand) { if !$0.isPlaying { $0.togglePause() } }
        on(center.pauseCommand) { if $0.isPlaying { $0.togglePause() } }
        on(center.togglePlayPauseCommand) { $0.togglePause() }
        on(center.stopCommand) { $0.stop() }
        on(center.nextTrackCommand) { $0.playNext() }
        on(center.previousTrackCommand) { $0.playPrevious() }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.preferredIntervals = [30]
        on(center.skipBackwardCommand) { $0.seek(by: -10) }
        on(center.skipForwardCommand) { $0.seek(by: 30) }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.player?.seek(to: event.positionTime) }
            return .success
        }
    }

    /// Called from the player's tick and on every state change; only touches the system when something changed.
    func update() {
        guard let player else { return }
        guard let item = player.current else {
            if lastItemID != nil {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                #if os(macOS)
                MPNowPlayingInfoCenter.default().playbackState = .stopped
                #endif
                lastItemID = nil
                lastState = nil
                artworkTask?.cancel()
            }
            return
        }
        let itemChanged = item.id != lastItemID
        let stateChanged = player.state != lastState
        // Elapsed time is extrapolated by the system from the rate; resync only when it drifts (seek, buffering).
        let expected = lastElapsed + (lastState == .playing ? Date().timeIntervalSince(lastUpdate) : 0)
        let drifted = abs(player.time - expected) > 2
        guard itemChanged || stateChanged || drifted else { return }

        let center = MPNowPlayingInfoCenter.default()
        var info = itemChanged ? [String: Any]() : (center.nowPlayingInfo ?? [:])
        if itemChanged {
            info[MPMediaItemPropertyTitle] = item.type == .series ? (item.seriesName ?? item.name) : item.name
            info[MPMediaItemPropertyArtist] = item.type == .series ? Self.episodeText(item) : item.group
            info[MPMediaItemPropertyAlbumTitle] = "HLS Stream Player"
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.video.rawValue
            loadArtwork(for: item)
        }
        info[MPNowPlayingInfoPropertyIsLiveStream] = player.isLive
        if player.isLive {
            info.removeValue(forKey: MPMediaItemPropertyPlaybackDuration)
            info.removeValue(forKey: MPNowPlayingInfoPropertyElapsedPlaybackTime)
        } else {
            info[MPMediaItemPropertyPlaybackDuration] = player.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.time
        }
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.state == .playing ? 1.0 : 0.0
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = switch player.state {
        case .playing, .buffering, .opening: .playing
        case .paused: .paused
        case .idle, .ended, .error: .stopped
        }
        #endif

        let commands = MPRemoteCommandCenter.shared()
        commands.changePlaybackPositionCommand.isEnabled = player.isSeekable
        commands.skipForwardCommand.isEnabled = player.isSeekable
        commands.skipBackwardCommand.isEnabled = player.isSeekable
        commands.nextTrackCommand.isEnabled = player.hasNext
        commands.previousTrackCommand.isEnabled = player.hasPrevious

        lastItemID = item.id
        lastState = player.state
        lastElapsed = player.time
        lastUpdate = Date()
    }

    private func loadArtwork(for item: PlaylistItem) {
        artworkTask?.cancel()
        guard let url = item.logo else { return }
        artworkTask = Task {
            guard let image = await ImageCache.shared.load(url), !Task.isCancelled,
                  MPNowPlayingInfoCenter.default().nowPlayingInfo != nil, lastItemID == item.id else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
        }
    }

    static func episodeText(_ item: PlaylistItem) -> String {
        var parts: [String] = []
        if let s = item.season { parts.append("S\(s)") }
        if let e = item.episode { parts.append(String(localized: "B\(e)")) }
        return parts.isEmpty ? item.name : parts.joined(separator: " ") + " · " + item.name
    }
}
