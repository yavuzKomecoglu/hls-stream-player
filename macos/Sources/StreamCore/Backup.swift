import Foundation

/// A backup file: every playlist with its favorites, history and resume positions, as readable JSON.
public struct Backup: Codable, Sendable {
    public static let currentVersion = 1
    private static let kind = "hls-stream-player-backup"

    public enum ReadError: Error, Equatable {
        /// Not one of our backups.
        case notABackup
        /// Written by a newer app version.
        case tooNew
    }

    private var kind = Backup.kind
    public var version = Backup.currentVersion
    public var exportedAt: Date
    public var entries: [SyncPayload.Entry]

    public init(entries: [SyncPayload.Entry], exportedAt: Date = Date()) {
        self.entries = entries
        self.exportedAt = exportedAt
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Backup {
        struct Header: Decodable { var kind: String, version: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data), header.kind == kind else { throw ReadError.notABackup }
        guard header.version <= currentVersion else { throw ReadError.tooNew }
        do { return try decoder.decode(Backup.self, from: data) } catch { throw ReadError.notABackup }
    }

    /// Adds the backup to what is there; nothing is removed. Playlists made from a local file come back only
    /// when that file still exists; the names of the others are returned in `missing`.
    public func merged(into local: [SyncPayload.Entry], fileExists: (URL) -> Bool) -> (entries: [SyncPayload.Entry], missing: [String]) {
        var result = SyncMerge.merge(local: local, remote: entries)
        var missing: [String] = []
        for entry in entries {
            guard case .file(let url) = entry.source.location else { continue }
            if let index = result.firstIndex(where: { $0.source.location == entry.source.location }) {
                result[index].state = SyncMerge.merge(result[index].state, entry.state)
            } else if fileExists(url) {
                var source = entry.source
                source.lastUpdated = nil
                result.append(SyncPayload.Entry(source: source, state: entry.state))
            } else {
                missing.append(entry.source.name)
            }
        }
        return (result, missing)
    }
}
