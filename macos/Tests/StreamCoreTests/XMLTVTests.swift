import Compression
import Foundation
import Testing
@testable import StreamCore

/// Mirrors `webos/test/xmltv.test.ts`.
@Suite struct XMLTVTests {
    static let now = Date(timeIntervalSince1970: 1_798_826_400)  // 2027-01-01 18:00 UTC
    let window = now.addingTimeInterval(-3 * 3600)..<now.addingTimeInterval(36 * 3600)
    let channels = [
        PlaylistItem(id: "1", name: "TRT 1", url: URL(string: "http://h/1")!, tvgID: "TRT1.tr", type: .live),
        PlaylistItem(id: "2", name: "TR: Kanal Bir FHD", url: URL(string: "http://h/2")!, type: .live),
        PlaylistItem(id: "3", name: "Haber", url: URL(string: "http://h/3")!, tvgID: "yok", type: .live),
    ]
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE tv SYSTEM "xmltv.dtd"><tv>
    <channel id="trt1.tr"><display-name lang="tr">TRT 1</display-name></channel>
    <channel id="k1"><display-name>Başka</display-name><display-name>Kanal Bir HD</display-name></channel>
    <channel id="haber"><icon src="x"/></channel>
    <channel id="other"><display-name>Other</display-name></channel>
    <programme start="20270101200000 +0300" stop="20270101213000 +0300" channel="trt1.tr"><title lang="tr">Ana Haber &amp; Hava</title><desc>…</desc></programme>
    <programme start="20270101213000 +0300" stop="20270101230000 +0300" channel="trt1.tr"><title><![CDATA[Dizi <1>]]></title></programme>
    <programme start="20261225200000 +0300" stop="20261225213000 +0300" channel="trt1.tr"><title>Geçen hafta</title></programme>
    <programme channel='k1' start='202701011700'><title>Sonu yok</title></programme>
    <programme channel='k1' start='202701011900'><title>Son</title></programme>
    <programme start="20270101170000" stop="20270101190000" channel="haber"><title>Kimlikten</title></programme>
    <programme start="20270101170000" stop="20270101190000" channel="other"><title>İstenmeyen</title></programme>
    </tv>
    """

    func at(_ hours: Double) -> Date { Self.now.addingTimeInterval(hours * 3600) }

    func read(_ text: String, size: Int = .max) -> GuideData {
        let reader = XMLTV.Reader(channels: channels, window: window)
        var rest = Array(text.utf8)[...]
        while !rest.isEmpty {
            reader.push(rest.prefix(size))
            rest = rest.dropFirst(size)
        }
        return reader.finish()
    }

    @Test func keepsOwnChannelsNearNow() {
        let guide = read(xml)
        #expect(guide.programmes(for: channels[0]).map(\.title) == ["Ana Haber & Hava", "Dizi <1>"])
        #expect(guide.programmes(for: channels[1]) == [EPGProgramme(title: "Sonu yok", start: at(-1), end: at(1)), EPGProgramme(title: "Son", start: at(1), end: at(2))])
        #expect(guide.programmes(for: channels[2]).map(\.title) == ["Kimlikten"])
        #expect(guide.channels.keys.sorted() == ["haber", "k1", "trt1.tr"])
    }

    @Test(arguments: [1, 7, 64, 500]) func independentOfChunkSize(size: Int) {
        #expect(read(xml, size: size).channels == read(xml).channels)
    }

    @Test func repeatsAndOverlaps() {
        func p(_ start: String, _ stop: String, _ title: String) -> String {
            "<programme start=\"\(start)\" stop=\"\(stop)\" channel=\"TRT1.tr\"><title>\(title)</title></programme>"
        }
        let guide = read(p("20270101180000", "20270101200000", "A") + p("20270101190000", "20270101210000", "B") + p("20270101190000", "20270101210000", "B2"))
        #expect(guide.programmes(for: channels[0]) == [EPGProgramme(title: "A", start: at(0), end: at(1)), EPGProgramme(title: "B2", start: at(1), end: at(3))])
    }

    @Test func datesEntitiesNames() {
        #expect(XMLTV.parseDate("20270101210000 +0300") == Self.now)
        #expect(XMLTV.parseDate("20270101133000 -0430") == Self.now)
        #expect(XMLTV.parseDate("202701011800") == Self.now)
        #expect(XMLTV.parseDate("20240229120000") == Date(timeIntervalSince1970: 1_709_208_000))
        #expect(XMLTV.parseDate("dün") == nil)
        #expect(XMLTV.decode("A &#252;&#x15F; &quot;B&quot; &bilinmez;") == "A üş \"B\" &bilinmez;")
        #expect(XMLTV.channelKey("TR: Kanal-D [Yedek] HD") == "kanald")
        #expect(XMLTV.channelKey("KANAL D") == "kanald")
        #expect(XMLTV.channelKey("TRT 1") != XMLTV.channelKey("TRT 2"))
        #expect(XMLTV.channelKey("Canal+") != XMLTV.channelKey("Canal"))
        #expect(XMLTV.channelKey("Матч ТВ HD") == XMLTV.channelKey("матч тв"))
    }

    @Test func gzipAndEncodings() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func load(_ data: Data) throws -> GuideData {
            try data.write(to: file)
            return try XMLTV.read(file, into: XMLTV.Reader(channels: channels, window: window))
        }
        let expected = read(xml).channels
        #expect(try load(Data(xml.utf8)).channels == expected)

        var deflated = Data()
        let filter = try OutputFilter(.compress, using: .zlib) { if let data = $0 { deflated.append(data) } }
        try filter.write(Data(xml.utf8))
        try filter.finalize()
        // Header with a file name, then the data and a checksum that is not looked at.
        let gzip = Data([0x1F, 0x8B, 8, 8, 0, 0, 0, 0, 0, 3]) + Data("guide.xml\0".utf8) + deflated + Data(count: 8)
        #expect(try load(gzip).channels == expected)

        let turkish = xml.replacingOccurrences(of: "UTF-8", with: "ISO-8859-9").replacingOccurrences(of: "Ana Haber", with: "Şimdi").replacingOccurrences(of: "…", with: "")
        let guide = try load(try #require(turkish.data(using: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.isoLatin5.rawValue))))))
        #expect(guide.programmes(for: channels[0]).first?.title == "Şimdi & Hava")
    }

    @Test func largeGuide() {
        let one = (0..<100_000).map { "<programme start=\"2027010\(1 + $0 % 3)100000\" stop=\"2027010\(1 + $0 % 3)110000\" channel=\"c\($0)\"><title>Program</title><desc>Uzun bir metin</desc></programme>\n" }.joined()
        let clock = ContinuousClock()
        #expect(clock.measure { _ = read(one, size: 1 << 20) } < .seconds(20))
    }
}
