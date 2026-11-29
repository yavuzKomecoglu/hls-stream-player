import Foundation

/// Messages of the remote control (Apple Watch / iPhone → Mac). Plain Foundation types only, so the same file
/// compiles into the macOS app, the iOS app and the watch app (which has no StreamCore).
///
/// Path: watch ⇄ iPhone over WatchConnectivity, iPhone ⇄ Mac over the local network (`RemoteServer`), one JSON
/// command per request, answered with the Mac's current `RemoteState`.
enum RemoteProtocol {
    static let serviceType = "_hlsplayer-rc._tcp"
    static let pskLabel = "HLSStreamPlayer-remote-v1"

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }
}

/// A channel / movie / episode as the remote shows it.
struct RemoteItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case live, movie, series }

    var id: String
    var title: String
    var subtitle: String
    var logo: String?
    var kind: Kind
    /// `ItemLink.encode(item)`: lets the Mac play it even when another playlist is selected.
    var link: String
    /// A URL the watch can play itself (HLS / MP4), nil when the format needs VLC.
    var watchURL: String?
    var userAgent: String?
    var referrer: String?
    /// Saved position of a movie / episode (seconds).
    var position: Double?
}

struct RemoteProgramme: Codable, Hashable {
    var title: String
    var start: Date
    var end: Date

    func progress(at date: Date = Date()) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(max(date.timeIntervalSince(start) / total, 0), 1) : 0
    }
}

/// What the Mac player is doing.
struct RemoteState: Codable, Equatable {
    var device: String
    var playing: RemoteItem?
    var isPlaying = false
    var isBuffering = false
    var isLive = false
    var position: Double = 0
    var duration: Double = 0
    var volume = 100
    var muted = false
    var hasPrevious = false
    var hasNext = false
    /// Seconds left on the sleep timer; `sleepAtEnd` when it stops at the end of the movie / episode.
    var sleepRemaining: Double?
    var sleepAtEnd = false
    var now: RemoteProgramme?
    var next: RemoteProgramme?
    var error: String?
    var sentAt = Date()
}

struct RemoteCommand: Codable {
    enum Action: String, Codable {
        case state, togglePause, stop, next, previous, seekBy, seekTo, volume, volumeBy, toggleMute, channel, play, sleep
    }

    var action: Action
    /// seekBy / seekTo (seconds), volume / volumeBy (0–150 like the Mac player / delta), channel (1-based number), sleep (minutes; 0 off, -1 end of item).
    var value: Double?
    /// play: `RemoteItem.link`.
    var link: String?
    var position: Double?

    init(_ action: Action, value: Double? = nil, link: String? = nil, position: Double? = nil) {
        self.action = action
        self.value = value
        self.link = link
        self.position = position
    }
}

/// What the iPhone app keeps on the watch (its own favorites / history, so lists work without the Mac).
struct WatchLibrary: Codable, Equatable {
    var channels: [RemoteItem] = []
    var continueWatching: [RemoteItem] = []
    var maxConnections: Int?
    var updatedAt = Date()
}
