import Foundation

public enum M3UParserError: Error, LocalizedError {
    case unreadable
    case empty

    public var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "Playlist dosyası okunamadı (desteklenmeyen karakter kodlaması).")
        case .empty: String(localized: "Playlist içinde oynatılabilir bir kayıt bulunamadı.")
        }
    }
}

/// Parses extended M3U playlists (`#EXTM3U` / `#EXTINF`) as served by stream providers.
///
/// Supported tags: `#EXTINF` attributes (tvg-id, tvg-name, tvg-logo, group-title, …),
/// `#EXTGRP`, `#EXTVLCOPT` (http-user-agent / http-referrer), header `url-tvg` / `x-tvg-url`,
/// and Kodi-style `url|User-Agent=…&Referer=…` header suffixes.
///
/// Works directly on UTF-8 bytes: provider playlists routinely have several hundred thousand
/// entries, and Character-based string scanning was ~6x slower.
public enum M3UParser {
    public static func parse(data: Data, baseURL: URL? = nil) throws -> Playlist {
        var data = data
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
        if String(data: data, encoding: .utf8) == nil {
            // Legacy (mostly Turkish / Western) encodings: transcode once, then parse as UTF-8.
            guard let text = String(data: data, encoding: .windowsCP1254) ?? String(data: data, encoding: .isoLatin1) else {
                throw M3UParserError.unreadable
            }
            data = Data(text.utf8)
        }
        return try data.withUnsafeBytes { raw in
            try parse(bytes: raw.bindMemory(to: UInt8.self), baseURL: baseURL)
        }
    }

    public static func parse(_ text: String, baseURL: URL? = nil) throws -> Playlist {
        try parse(data: Data(text.utf8), baseURL: baseURL)
    }

    // MARK: - Internals

    private typealias Bytes = Slice<UnsafeBufferPointer<UInt8>>

    private struct Pending {
        var duration = -1
        var attributes: [String: String] = [:]
        var title: String?
        var extGroup: String?
        var userAgent: String?
        var referrer: String?
    }

    private static let hash = UInt8(ascii: "#"), quote = UInt8(ascii: "\""), comma = UInt8(ascii: ",")
    private static let equals = UInt8(ascii: "="), pipe = UInt8(ascii: "|"), amp = UInt8(ascii: "&")

    private static func parse(bytes: UnsafeBufferPointer<UInt8>, baseURL: URL?) throws -> Playlist {
        // Entries are independent, so large playlists are split at "#EXTINF" lines and parsed in parallel.
        let chunks = chunkBounds(bytes)
        var results = [(items: [PlaylistItem], epg: URL?)](repeating: ([], nil), count: chunks.count)
        results.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: chunks.count) { index in
                out[index] = parseChunk(bytes[chunks[index]], baseURL: baseURL)
            }
        }

        var items: [PlaylistItem] = []
        items.reserveCapacity(results.reduce(0) { $0 + $1.items.count })
        for result in results { items.append(contentsOf: result.items) }
        if items.isEmpty { throw M3UParserError.empty }

        // Same stream listed more than once (e.g. in several groups) — keep each entry distinct.
        var seenIDs = Set<String>(minimumCapacity: items.count)
        for index in items.indices where !seenIDs.insert(items[index].id).inserted {
            var n = 2
            while seenIDs.contains("\(items[index].id)#\(n)") { n += 1 }
            items[index].id = "\(items[index].id)#\(n)"
            seenIDs.insert(items[index].id)
        }
        return Playlist(items: items, epgURL: results.first?.epg)
    }

    private static func chunkBounds(_ bytes: UnsafeBufferPointer<UInt8>) -> [Range<Int>] {
        let minChunk = 1 << 20
        let count = min(ProcessInfo.processInfo.activeProcessorCount * 2, max(1, bytes.count / minChunk))
        guard count > 1 else { return [bytes.startIndex..<bytes.endIndex] }

        var bounds = [bytes.startIndex]
        for k in 1..<count {
            var i = max(bytes.count * k / count, bounds.last! + 1)
            // Advance to the start of the next "#EXTINF" line.
            while i < bytes.endIndex {
                if bytes[i] == hash, bytes[i - 1] == 0x0A, hasPrefix(bytes[i...], "#EXTINF:") { break }
                i += 1
            }
            if i >= bytes.endIndex { break }
            bounds.append(i)
        }
        bounds.append(bytes.endIndex)
        return zip(bounds, bounds.dropFirst()).map { $0..<$1 }
    }

    private static func parseChunk(_ bytes: Bytes, baseURL: URL?) -> (items: [PlaylistItem], epg: URL?) {
        var items: [PlaylistItem] = []
        var epgURL: URL?
        var classifier = ContentClassifier.Context()
        var pending = Pending()

        var lineStart = bytes.startIndex
        while lineStart < bytes.endIndex {
            var lineEnd = lineStart
            while lineEnd < bytes.endIndex, bytes[lineEnd] != 0x0A, bytes[lineEnd] != 0x0D { lineEnd += 1 }
            let line = trim(bytes[lineStart..<lineEnd])
            lineStart = lineEnd + 1

            if line.isEmpty { continue }
            if line.first == hash {
                if hasPrefix(line, "#EXTINF:") {
                    pending = Pending()
                    parseExtInf(line.dropFirst(8), into: &pending)
                } else if hasPrefix(line, "#EXTM3U") {
                    let attrs = parseAttributes(line.dropFirst(7))
                    if let epg = attrs["url-tvg"] ?? attrs["x-tvg-url"] {
                        // Some providers list several comma-separated EPG URLs; take the first.
                        let first = epg.split(separator: ",").first.map(String.init) ?? epg
                        epgURL = URL(string: first.trimmingCharacters(in: .whitespaces))
                    }
                } else if hasPrefix(line, "#EXTGRP:") {
                    pending.extGroup = string(trim(line.dropFirst(8)))
                } else if hasPrefix(line, "#EXTVLCOPT:") {
                    if let (key, value) = splitOption(line.dropFirst(11)) {
                        switch key.lowercased() {
                        case "http-user-agent": pending.userAgent = value
                        case "http-referrer", "http-referer": pending.referrer = value
                        default: break
                        }
                    }
                }
                continue
            }

            // A URI line closes the current entry.
            if let item = makeItem(uriLine: line, pending: pending, baseURL: baseURL, classifier: &classifier) {
                items.append(item)
            }
            pending = Pending()
        }
        return (items, epgURL)
    }

    @inline(__always) private static func string(_ bytes: Bytes) -> String {
        String(decoding: UnsafeBufferPointer(rebasing: bytes), as: UTF8.self)
    }

    @inline(__always) private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0D }

    private static func trim(_ bytes: Bytes) -> Bytes {
        var lower = bytes.startIndex, upper = bytes.endIndex
        while lower < upper, isSpace(bytes[lower]) { lower += 1 }
        while upper > lower, isSpace(bytes[upper - 1]) { upper -= 1 }
        return bytes[lower..<upper]
    }

    private static func hasPrefix(_ bytes: Slice<UnsafeBufferPointer<UInt8>>, _ prefix: StaticString) -> Bool {
        let count = prefix.utf8CodeUnitCount
        guard bytes.count >= count else { return false }
        let p = prefix.utf8Start
        for i in 0..<count where bytes[bytes.startIndex + i] != p[i] { return false }
        return true
    }

    private static func parseExtInf(_ body: Bytes, into pending: inout Pending) {
        // Title starts after the first comma that is not inside quotes.
        var inQuotes = false
        var commaIndex: Int?
        for i in body.indices {
            let b = body[i]
            if b == quote { inQuotes.toggle() } else if b == comma, !inQuotes {
                commaIndex = i
                break
            }
        }
        let head = commaIndex.map { body[body.startIndex..<$0] } ?? body
        if let commaIndex { pending.title = string(trim(body[(commaIndex + 1)...])) }

        var i = head.startIndex
        while i < head.endIndex, !isSpace(head[i]) { i += 1 }
        pending.duration = Int(Double(string(head[head.startIndex..<i])) ?? -1)
        pending.attributes = parseAttributes(head[i...])
    }

    /// Parses `key="value" key2=value2` pairs. Keys are lower-cased.
    private static func parseAttributes(_ text: Bytes) -> [String: String] {
        var result: [String: String] = [:]
        var i = text.startIndex
        let end = text.endIndex

        while i < end {
            while i < end, isSpace(text[i]) { i += 1 }
            let keyStart = i
            while i < end, text[i] != equals, !isSpace(text[i]) { i += 1 }
            guard i < end, text[i] == equals else { continue }
            let keyEnd = i
            i += 1

            let valueStart: Int, valueEnd: Int
            if i < end, text[i] == quote {
                i += 1
                valueStart = i
                while i < end, text[i] != quote { i += 1 }
                valueEnd = i
                if i < end { i += 1 }
            } else {
                valueStart = i
                while i < end, !isSpace(text[i]) { i += 1 }
                valueEnd = i
            }
            if keyEnd > keyStart {
                result[string(text[keyStart..<keyEnd]).lowercased()] = string(text[valueStart..<valueEnd])
            }
        }
        return result
    }

    private static func splitOption(_ option: Bytes) -> (String, String)? {
        guard let eq = option.firstIndex(of: equals) else { return nil }
        let key = string(trim(option[option.startIndex..<eq]))
        let value = string(trim(option[(eq + 1)...]))
        return value.isEmpty ? nil : (key, value)
    }

    private static func makeItem(uriLine: Bytes, pending: Pending, baseURL: URL?,
                                 classifier: inout ContentClassifier.Context) -> PlaylistItem? {
        var uriBytes = uriLine
        var userAgent = pending.userAgent ?? pending.attributes["user-agent"] ?? pending.attributes["tvg-user-agent"]
        var referrer = pending.referrer ?? pending.attributes["referrer"] ?? pending.attributes["referer"]

        // Kodi style: http://host/stream.ts|User-Agent=Foo&Referer=http://bar
        if let p = uriLine.firstIndex(of: pipe) {
            uriBytes = uriLine[uriLine.startIndex..<p]
            for pair in uriLine[(p + 1)...].split(separator: amp) {
                guard let (key, value) = splitOption(pair) else { continue }
                switch key.lowercased() {
                case "user-agent": userAgent = value.removingPercentEncoding ?? value
                case "referer", "referrer": referrer = value.removingPercentEncoding ?? value
                default: break
                }
            }
        }

        guard let url = resolveURL(string(uriBytes), baseURL: baseURL) else { return nil }

        let attrs = pending.attributes
        let tvgName = attrs["tvg-name"].flatMap { $0.isEmpty ? nil : $0 }
        let title = pending.title.flatMap { $0.isEmpty ? nil : $0 } ?? tvgName ?? url.deletingPathExtension().lastPathComponent
        var group = (attrs["group-title"] ?? pending.extGroup ?? "").trimmingCharacters(in: .whitespaces)
        // Group names repeat for thousands of entries; share one string instance per group.
        if let interned = classifier.internedGroups[group] { group = interned } else { classifier.internedGroups[group] = group }
        let logo = (attrs["tvg-logo"] ?? attrs["logo"]).flatMap { $0.isEmpty ? nil : URL(string: $0) }

        var item = PlaylistItem(
            id: url.absoluteString,
            name: title,
            url: url,
            logo: logo,
            group: group,
            tvgID: attrs["tvg-id"].flatMap { $0.isEmpty ? nil : $0 },
            tvgName: tvgName,
            duration: pending.duration,
            userAgent: userAgent,
            referrer: referrer
        )
        ContentClassifier.classify(&item, url: url, context: &classifier)
        return item
    }

    private static func resolveURL(_ string: String, baseURL: URL?) -> URL? {
        if let url = URL(string: string), url.scheme != nil { return url }
        if let encoded = string.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let url = URL(string: encoded), url.scheme != nil {
            return url
        }
        if let baseURL {
            if string.hasPrefix("/"), baseURL.isFileURL { return URL(fileURLWithPath: string) }
            return URL(string: string, relativeTo: baseURL)?.absoluteURL
        }
        return nil
    }
}
