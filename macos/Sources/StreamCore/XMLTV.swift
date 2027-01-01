import Compression
import Foundation

/// Programmes of a playlist's channels, as kept from an XMLTV file.
public struct GuideData: Codable, Sendable {
    /// Programmes by lower-case channel id, sorted by start.
    public var channels: [String: [EPGProgramme]] = [:]
    /// Channel id by normalised display name, for playlists without (matching) tvg-ids.
    public var names: [String: String] = [:]

    public init() {}

    public func programmes(for item: PlaylistItem) -> [EPGProgramme] {
        if let id = item.tvgID?.lowercased(), let own = channels[id], !own.isEmpty { return own }
        return names[XMLTV.channelKey(item.name)].flatMap { channels[$0] } ?? []
    }
}

/// XMLTV programme guides (`url-tvg` of an M3U list, or an address entered by hand), plain or gzipped. Guides can be
/// hundreds of MB, so they are read in pieces: only programmes of the playlist's own channels, close to now, are kept.
/// Same rules as the TV apps (`src/core/xmltv.ts`).
public enum XMLTV {
    /// "TR: Kanal Bir FHD" and "Kanal Bir" are the same channel: no country prefix, quality tag, bracket or punctuation.
    public static func channelKey(_ name: String) -> String {
        var text: [Character] = []
        var closing: Character?
        let folded = Array(SearchText.fold(name))
        for (i, c) in folded.enumerated() {
            if let end = closing {
                if c == end { closing = nil }
            } else if c == "[" || c == "(", folded[i...].contains(c == "[" ? "]" : ")") {
                closing = c == "[" ? "]" : ")"
                text.append(" ")
            } else {
                text.append(c)
            }
        }
        var rest = text.drop(while: \.isWhitespace)
        let prefix = rest.prefix { $0.isASCII && $0.isLetter }
        let after = rest.dropFirst(prefix.count).drop(while: \.isWhitespace)
        if (2...3).contains(prefix.count), after.first == ":" || after.first == "|" { rest = after.dropFirst() }
        let words = rest.split { $0.isWhitespace || ($0.isASCII && !$0.isLetter && !$0.isNumber && $0 != "+") }.map { String($0) }
        return words.filter { !quality.contains($0) }.joined()
    }

    private static let quality: Set<String> = ["sd", "hd", "fhd", "uhd", "4k", "8k", "hevc", "h265", "h264", "raw", "1080", "1080p", "720", "720p"]

    /// "20270101183000 +0300"; seconds may be missing, and without an offset the time is UTC.
    public static func parseDate(_ text: String) -> Date? {
        let bytes = Array(text.utf8).drop { $0 == 0x20 }
        let digits = bytes.prefix { (48...57).contains($0) }.map { Int($0) - 48 }
        guard digits.count >= 12 else { return nil }
        func number(_ range: Range<Int>) -> Int { digits[range].reduce(0) { $0 * 10 + $1 } }
        // Days since 1970 of a Gregorian date (March-based years, so that leap days come last).
        let month = number(4..<6), day = number(6..<8)
        let y = number(0..<4) - (month <= 2 ? 1 : 0)
        let era = y / 400, yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
        var seconds = days * 86_400 + number(8..<10) * 3600 + number(10..<12) * 60 + (digits.count >= 14 ? number(12..<14) : 0)
        let zone = bytes.dropFirst(digits.count).filter { $0 != 0x20 && $0 != 0x3A }
        if let sign = zone.first, sign == 0x2B || sign == 0x2D, zone.count >= 5 {
            let d = zone.dropFirst().prefix(4).map { Int($0) - 48 }
            if d.allSatisfy({ (0...9).contains($0) }) { seconds -= (sign == 0x2D ? -1 : 1) * ((d[0] * 10 + d[1]) * 3600 + (d[2] * 10 + d[3]) * 60) }
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    static func decode(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<![CDATA["), text.hasSuffix("]]>") {
            return text.dropFirst(9).dropLast(3).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard text.contains("&") else { return text }
        var out = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[amp...]
            guard let end = rest.prefix(12).firstIndex(of: ";"), let character = entity(rest[rest.index(after: amp)..<end]) else {
                out += "&"
                rest = rest.dropFirst()
                continue
            }
            out.append(character)
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }

    private static func entity(_ name: Substring) -> Character? {
        switch name.lowercased() {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        default:
            guard name.first == "#" else { return nil }
            let digits = name.dropFirst()
            let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return code.flatMap { $0 > 0 ? Unicode.Scalar($0) : nil }.map(Character.init)
        }
    }

    /// Reads `<channel>` and `<programme>` elements from data that arrives in pieces of any size. Tolerates broken XML.
    public final class Reader {
        private let window: Range<Date>
        private var keep: Set<String> = []
        private var wantedNames: Set<String> = []
        private var data = GuideData()
        private var rest: [UInt8] = []
        private var encoding: String.Encoding?

        public init(channels: [PlaylistItem], window: Range<Date>) {
            self.window = window
            for item in channels {
                if let id = item.tvgID, !id.isEmpty { keep.insert(id.lowercased()) }
                wantedNames.insert(XMLTV.channelKey(item.name))
            }
        }

        public func push(_ chunk: some Sequence<UInt8>) {
            rest.append(contentsOf: chunk)
            if encoding == nil {
                guard rest.count >= 200 || rest.contains(0x3E) else { return }
                encoding = Self.declaredEncoding(rest.prefix(200))
            }
            let consumed = rest.withUnsafeBufferPointer(scan)
            // An element that never ends would otherwise collect the whole file.
            if rest.count - consumed > 1_000_000 { rest = [] } else { rest.removeFirst(consumed) }
        }

        private static func declaredEncoding(_ head: ArraySlice<UInt8>) -> String.Encoding {
            let text = String(decoding: head, as: UTF8.self)
            guard let match = text.firstMatch(of: #/<\?xml[^>]*encoding\s*=\s*["']([\w-]+)["']/#) else { return .utf8 }
            let id = CFStringConvertIANACharSetNameToEncoding(String(match.1) as CFString)
            return id == kCFStringEncodingInvalidId ? .utf8 : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(id))
        }

        /// Handles every complete element and returns how many bytes are done.
        private func scan(_ xml: UnsafeBufferPointer<UInt8>) -> Int {
            var at = 0
            // Searched again only once passed: looking for the next channel each time would scan all programmes each time.
            var channel: Int? = -1, programme: Int? = -1
            while true {
                if let c = channel, c < at { channel = find("<channel", in: xml, from: at) }
                if let p = programme, p < at { programme = find("<programme", in: xml, from: at) }
                guard let start = [channel, programme].compactMap({ $0 }).min() else {
                    return max(at, xml.count - 10)  // a tag may be cut in the middle of its name
                }
                let isChannel = start == channel
                let close: StaticString = isChannel ? "</channel>" : "</programme>"
                guard let end = find(close, in: xml, from: start) else { return start }
                let element = UnsafeBufferPointer(rebasing: xml[start..<end])
                if isChannel { readChannel(element) } else { readProgramme(element) }
                at = end + close.utf8CodeUnitCount
            }
        }

        private func find(_ text: StaticString, in xml: UnsafeBufferPointer<UInt8>, from: Int) -> Int? {
            guard from < xml.count, let base = xml.baseAddress,
                  let hit = memmem(base + from, xml.count - from, text.utf8Start, text.utf8CodeUnitCount) else { return nil }
            return base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
        }

        private func string(_ bytes: some Collection<UInt8>) -> String {
            String(bytes: bytes, encoding: encoding ?? .utf8) ?? String(decoding: bytes, as: UTF8.self)
        }

        private func attribute(_ name: String, in tag: String) -> String? {
            var from = tag.startIndex
            while let range = tag.range(of: name, range: from..<tag.endIndex) {
                from = range.upperBound
                guard range.lowerBound > tag.startIndex, tag[tag.index(before: range.lowerBound)].isWhitespace else { continue }
                let value = tag[range.upperBound...].drop(while: \.isWhitespace)
                guard value.first == "=" else { continue }
                let quoted = value.dropFirst().drop(while: \.isWhitespace)
                guard let quote = quoted.first, quote == "\"" || quote == "'", let end = quoted.dropFirst().firstIndex(of: quote) else { return nil }
                return XMLTV.decode(String(quoted[quoted.index(after: quoted.startIndex)..<end]))
            }
            return nil
        }

        private func readChannel(_ xml: UnsafeBufferPointer<UInt8>) {
            let text = string(xml)
            guard let tagEnd = text.firstIndex(of: ">"), let id = attribute("id", in: String(text[...tagEnd]))?.lowercased(), !id.isEmpty else { return }
            let names = text.components(separatedBy: "<display-name").dropFirst().compactMap { part -> String? in
                guard let open = part.firstIndex(of: ">"), let close = part.range(of: "</", range: open..<part.endIndex) else { return nil }
                return XMLTV.decode(String(part[part.index(after: open)..<close.lowerBound]))
            }
            for key in (names + [id]).map(XMLTV.channelKey) where !key.isEmpty && wantedNames.contains(key) && data.names[key] == nil {
                data.names[key] = id
                keep.insert(id)
            }
        }

        private func readProgramme(_ xml: UnsafeBufferPointer<UInt8>) {
            guard let tagEnd = xml.firstIndex(of: 0x3E) else { return }
            let tag = string(xml[...tagEnd])
            guard let id = attribute("channel", in: tag)?.lowercased(), keep.contains(id),
                  let start = attribute("start", in: tag).flatMap(XMLTV.parseDate), start < window.upperBound else { return }
            let end = attribute("stop", in: tag).flatMap(XMLTV.parseDate)
            if let end { if end <= window.lowerBound { return } } else if start < window.lowerBound.addingTimeInterval(-6 * 3600) { return }
            let body = string(xml[(tagEnd + 1)...])
            guard let title = child("title", in: body) else { return }
            // No end yet: `finish` fills it in.
            data.channels[id, default: []].append(EPGProgramme(title: title, start: start, end: end ?? start, summary: child("desc", in: body)))
        }

        /// Text of the first `<name>` child; guides with several languages list the main one first.
        private func child(_ name: String, in xml: String) -> String? {
            guard let open = xml.range(of: "<\(name)"), let start = xml.range(of: ">", range: open.upperBound..<xml.endIndex),
                  let end = xml.range(of: "</\(name)>", range: start.upperBound..<xml.endIndex) else { return nil }
            let text = XMLTV.decode(String(xml[start.upperBound..<end.lowerBound]))
            return text.isEmpty ? nil : text
        }

        public func finish() -> GuideData {
            data.channels = data.channels.mapValues(Self.tidy)
            return data
        }

        /// Sorted, without repeats or overlaps; a missing end is the start of the next programme (an hour for the last one).
        private static func tidy(_ list: [EPGProgramme]) -> [EPGProgramme] {
            let list = list.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
            return list.indices.compactMap { i in
                var programme = list[i]
                let next = i + 1 < list.count ? list[i + 1].start : nil
                if next == programme.start { return nil }  // listed twice: the later entry counts
                if programme.end <= programme.start { programme.end = next ?? programme.start.addingTimeInterval(3600) }
                if let next, programme.end > next { programme.end = next }
                return programme
            }
        }
    }

    /// Downloads and reads a guide, plain or gzipped (whatever its name or headers say).
    public static func fetch(_ url: URL, userAgent: String?, channels: [PlaylistItem], window: Range<Date>) async throws -> GuideData {
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.setValue(userAgent ?? PlaylistLoader.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        return try read(file, into: Reader(channels: channels, window: window))
    }

    static func read(_ file: URL, into reader: Reader) throws -> GuideData {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var gunzip: OutputFilter?
        var first = true
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            try autoreleasepool {
                var chunk = chunk
                if first {
                    first = false
                    if let header = gzipHeaderLength(chunk) {
                        gunzip = try OutputFilter(.decompress, using: .zlib) { if let data = $0 { reader.push(data) } }
                        chunk = Data(chunk.dropFirst(header))
                    }
                }
                if let gunzip { try gunzip.write(chunk) } else { reader.push(chunk) }
            }
        }
        // A download cut short still gives the programmes it holds.
        try? gunzip?.finalize()
        return reader.finish()
    }

    /// Length of the gzip header in front of the raw deflate data; nil when the data is not gzipped.
    private static func gzipHeaderLength(_ data: Data) -> Int? {
        let bytes = [UInt8](data.prefix(4096))
        guard bytes.count > 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var at = 10
        if flags & 4 != 0 { at += 2 + Int(bytes[10]) + Int(bytes[11]) << 8 }
        for flag in [UInt8(8), 16] where flags & flag != 0 {  // file name, comment
            while at < bytes.count, bytes[at] != 0 { at += 1 }
            at += 1
        }
        if flags & 2 != 0 { at += 2 }
        return at < bytes.count ? at : nil
    }
}
