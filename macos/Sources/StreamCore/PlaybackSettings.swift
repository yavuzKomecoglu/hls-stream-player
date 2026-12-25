import Foundation

/// "Advanced Playback" settings: next episode, automatic reconnection, live-stream freeze detection and the playback engine.
/// Same options and defaults as the TV apps (`src/core/playback.ts`); the defaults keep the player behaving as
/// before these settings existed.
public struct PlaybackSettings: Codable, Equatable, Sendable {
    public enum Engine: String, Codable, CaseIterable, Sendable {
        /// VLC, or AVFoundation for HDR titles it can play (the app's long-standing choice).
        case automatic
        case vlc
        /// AVFoundation for the formats it plays (HLS, MP4 family); VLC for everything else.
        case avFoundation
    }

    /// Background of the "Next Episode" button. All but white are dark shades that do not dazzle in a dark room.
    public enum NextColor: String, Codable, CaseIterable, Sendable {
        case white, dark, blue, green, purple, red
    }

    /// Retry after a stream error or freeze.
    public var reconnect = true
    /// Attempts before giving up; 0 = unlimited.
    public var retries = 3
    /// Seconds between attempts.
    public var delay = 2
    /// Seconds a live stream may stand still (no error) before reconnecting; 0 = off.
    public var freeze = 0
    public var engine = Engine.automatic
    /// Play the next episode when a series episode ends.
    public var autoNext = true
    /// Offer a "Next Episode" button near the end of an episode.
    public var showNext = true
    /// Seconds before the end at which the button (and its countdown) appears.
    public var nextSeconds = 60
    public var nextColor = NextColor.white

    public static let retryChoices = [1, 3, 5, 10, 0]
    public static let delayChoices = [1, 2, 3, 5, 10]
    public static let freezeChoices = [0, 10, 20, 30]
    public static let nextChoices = [15, 30, 60, 90, 120, 180, 300]

    public init() {}

    public init(from decoder: Decoder) throws {
        // Anything missing or out of range falls back to the default, so old or hand-edited values never break playback.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PlaybackSettings()
        reconnect = (try? c.decodeIfPresent(Bool.self, forKey: .reconnect)) ?? d.reconnect
        retries = Self.pick(try? c.decodeIfPresent(Int.self, forKey: .retries), Self.retryChoices, d.retries)
        delay = Self.pick(try? c.decodeIfPresent(Int.self, forKey: .delay), Self.delayChoices, d.delay)
        freeze = Self.pick(try? c.decodeIfPresent(Int.self, forKey: .freeze), Self.freezeChoices, d.freeze)
        engine = (try? c.decodeIfPresent(Engine.self, forKey: .engine)) ?? d.engine
        autoNext = (try? c.decodeIfPresent(Bool.self, forKey: .autoNext)) ?? d.autoNext
        showNext = (try? c.decodeIfPresent(Bool.self, forKey: .showNext)) ?? d.showNext
        nextSeconds = Self.pick(try? c.decodeIfPresent(Int.self, forKey: .nextSeconds), Self.nextChoices, d.nextSeconds)
        nextColor = (try? c.decodeIfPresent(NextColor.self, forKey: .nextColor)) ?? d.nextColor
    }

    private static func pick(_ value: Int??, _ allowed: [Int], _ fallback: Int) -> Int {
        guard let value = value ?? nil, allowed.contains(value) else { return fallback }
        return value
    }

    /// Seconds to wait before reconnect `attempt` (1-based), or nil to give up and show the error.
    public func retryDelay(attempt: Int) -> Double? {
        guard reconnect, retries == 0 || attempt <= retries else { return nil }
        return Double(delay)
    }

    // MARK: Storage

    public static let defaultsKey = "playback.advanced"

    public static func load(from defaults: UserDefaults = .standard) -> PlaybackSettings {
        guard let data = defaults.data(forKey: defaultsKey) else { return PlaybackSettings() }
        return (try? JSONDecoder().decode(PlaybackSettings.self, from: data)) ?? PlaybackSettings()
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}

/// Notices a live stream that stands still without an error (the picture freezes or the spinner never ends):
/// call `check` regularly while playback should be moving; it returns true once the position has not changed
/// for `timeout` seconds.
public struct FreezeDetector: Sendable {
    public let timeout: TimeInterval
    private var position: Double?
    private var since: TimeInterval = 0

    public init(timeout: TimeInterval) { self.timeout = timeout }

    public mutating func reset(now: TimeInterval) {
        position = nil
        since = now
    }

    public mutating func check(position newPosition: Double, now: TimeInterval) -> Bool {
        guard timeout > 0 else { return false }
        if newPosition != position {
            position = newPosition
            since = now
            return false
        }
        return now - since >= timeout
    }
}
