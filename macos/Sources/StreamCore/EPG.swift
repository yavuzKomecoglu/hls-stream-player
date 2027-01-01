import Foundation

/// One programme of a channel's guide.
public struct EPGProgramme: Hashable, Codable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var summary: String?

    public init(title: String, start: Date, end: Date, summary: String? = nil) {
        self.title = title
        self.start = start
        self.end = end
        self.summary = summary
    }

    public func progress(at date: Date = Date()) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(max(date.timeIntervalSince(start) / total, 0), 1) : 0
    }
}

/// "Now" and "next" for a channel.
public struct EPGNowNext: Hashable, Sendable {
    public var now: EPGProgramme?
    public var next: EPGProgramme?

    public init(now: EPGProgramme?, next: EPGProgramme?) {
        self.now = now
        self.next = next
    }

    public var isEmpty: Bool { now == nil && next == nil }
}

extension XtreamClient {
    /// The panel's stream id, read from a live URL (`/live/user/pass/123.ts` or the short `/user/pass/123`).
    public static func streamID(from url: URL) -> String? {
        let last = url.deletingPathExtension().lastPathComponent
        return !last.isEmpty && last.allSatisfy(\.isNumber) ? last : nil
    }

    /// Current and upcoming programmes via `get_short_epg` (titles and descriptions are base64 encoded).
    public func fetchShortEPG(streamID: String, limit: Int = 4) async throws -> [EPGProgramme] {
        let data = try await get("get_short_epg", extra: [URLQueryItem(name: "stream_id", value: streamID),
                                                          URLQueryItem(name: "limit", value: String(limit))])
        return Self.parseShortEPG(data)
    }

    static func parseShortEPG(_ data: Data) -> [EPGProgramme] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let listings = root["epg_listings"] as? [[String: Any]] else { return [] }
        return listings.compactMap { e in
            guard let start = int(e["start_timestamp"]), let end = int(e["stop_timestamp"] ?? e["end_timestamp"]) else { return nil }
            let title = decodeBase64(string(e["title"])) ?? ""
            guard !title.isEmpty else { return nil }
            return EPGProgramme(title: title, start: Date(timeIntervalSince1970: TimeInterval(start)),
                                end: Date(timeIntervalSince1970: TimeInterval(end)), summary: decodeBase64(string(e["description"])))
        }
        .sorted { $0.start < $1.start }
    }

    static func decodeBase64(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = String(data: data, encoding: .utf8) else { return text }
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func nowNext(_ programmes: [EPGProgramme], at date: Date = Date()) -> EPGNowNext {
        let current = programmes.firstIndex { $0.start <= date && date < $0.end }
        if let current {
            return EPGNowNext(now: programmes[current], next: programmes.indices.contains(current + 1) ? programmes[current + 1] : nil)
        }
        return EPGNowNext(now: nil, next: programmes.first { $0.start > date })
    }
}
