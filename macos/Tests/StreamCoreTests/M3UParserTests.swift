import Foundation
import Testing
@testable import StreamCore

@Suite struct M3UParserTests {
    let sample = """
    #EXTM3U url-tvg="http://epg.example.com/guide.xml.gz"
    #EXTINF:-1 tvg-id="trt1.tr" tvg-name="TRT 1" tvg-logo="http://logo/trt1.png" group-title="Ulusal",TRT 1 HD
    http://example.com:8080/user/pass/1001.ts
    #EXTINF:-1 tvg-id="" tvg-name="Show, The" group-title="Haber",Name, With Comma
    #EXTVLCOPT:http-user-agent=MyAgent/1.0
    #EXTVLCOPT:http-referrer=http://ref.example.com
    http://example.com/live/news.m3u8
    #EXTINF:-1 tvg-name="Inception (2010)" tvg-logo="http://logo/inception.jpg" group-title="Filmler | Bilim Kurgu",Inception (2010)
    http://example.com:8080/movie/user/pass/2001.mkv
    #EXTINF:-1 tvg-name="Breaking Bad S01 E02" group-title="Diziler | Dram",Breaking Bad S01 E02
    http://example.com:8080/series/user/pass/3002.mp4
    #EXTINF:-1 group-title="Diziler | Dram",Breaking Bad S01 E01
    http://example.com:8080/series/user/pass/3001.mp4
    #EXTINF:-1 group-title="Diziler | Dram",Breaking Bad S02E01
    http://example.com:8080/series/user/pass/3010.mp4
    #EXTINF:-1 group-title="Yerli Diziler",Kurtlar Vadisi 2. Sezon 5. Bölüm
    http://cdn.example.com/kv/s2e5.mp4
    #EXTINF:3600,Local Movie
    #EXTGRP:Arşiv
    movies/local.mp4
    #EXTINF:-1 group-title="Spor",Kodi Channel
    http://example.com/sport.m3u8|User-Agent=Kodi%2F20&Referer=http://kodi.ref
    """

    @Test func parsesHeaderAndAttributes() throws {
        let playlist = try M3UParser.parse(sample, baseURL: URL(string: "http://example.com/lists/")!)
        #expect(playlist.epgURL?.absoluteString == "http://epg.example.com/guide.xml.gz")
        #expect(playlist.items.count == 9)

        let trt = playlist.items[0]
        #expect(trt.name == "TRT 1 HD")
        #expect(trt.tvgID == "trt1.tr")
        #expect(trt.logo?.absoluteString == "http://logo/trt1.png")
        #expect(trt.group == "Ulusal")
        #expect(trt.type == .live)
    }

    @Test func commaInsideQuotesAndVlcOptions() throws {
        let item = try M3UParser.parse(sample).items[1]
        #expect(item.name == "Name, With Comma")
        #expect(item.tvgName == "Show, The")
        #expect(item.userAgent == "MyAgent/1.0")
        #expect(item.referrer == "http://ref.example.com")
        #expect(item.type == .live)
    }

    @Test func classifiesMoviesAndSeries() throws {
        let items = try M3UParser.parse(sample, baseURL: URL(string: "http://example.com/lists/")!).items
        #expect(items[2].type == .movie)
        #expect(items[3].type == .series)
        #expect(items[3].seriesName == "Breaking Bad")
        #expect(items[3].season == 1)
        #expect(items[3].episode == 2)
        #expect(items[6].type == .series)
        #expect(items[6].seriesName == "Kurtlar Vadisi")
        #expect(items[6].season == 2)
        #expect(items[6].episode == 5)
    }

    @Test func extGroupAndRelativeURL() throws {
        let item = try M3UParser.parse(sample, baseURL: URL(string: "http://example.com/lists/")!).items[7]
        #expect(item.group == "Arşiv")
        #expect(item.url.absoluteString == "http://example.com/lists/movies/local.mp4")
        #expect(item.duration == 3600)
        #expect(item.type == .movie)
    }

    @Test func kodiHeaderSuffix() throws {
        let item = try M3UParser.parse(sample).items.last!
        #expect(item.url.absoluteString == "http://example.com/sport.m3u8")
        #expect(item.userAgent == "Kodi/20")
        #expect(item.referrer == "http://kodi.ref")
    }

    @Test func duplicateURLsGetUniqueIDs() throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="A",One
        http://x/1.ts
        #EXTINF:-1 group-title="B",One
        http://x/1.ts
        """
        let items = try M3UParser.parse(text).items
        #expect(Set(items.map(\.id)).count == 2)
    }

    @Test func emptyPlaylistThrows() {
        #expect(throws: M3UParserError.self) { try M3UParser.parse("#EXTM3U\n") }
    }

    @Test func libraryGroupsSeriesIntoSeasons() throws {
        let library = MediaLibrary(playlist: try M3UParser.parse(sample, baseURL: URL(string: "http://example.com/lists/")!))
        #expect(library.live.map(\.name) == ["Ulusal", "Haber", "Spor"])
        #expect(library.movies.map(\.name) == ["Filmler | Bilim Kurgu", "Arşiv"])

        let drama = try #require(library.series.first { $0.name == "Diziler | Dram" })
        let bb = try #require(drama.series.first)
        #expect(bb.name == "Breaking Bad")
        #expect(bb.seasons.map(\.number) == [1, 2])
        #expect(bb.seasons[0].episodes.map(\.episode) == [1, 2])
    }

    @Test func groupKeywordsRespectWordBoundaries() {
        let ts = URL(string: "http://x/1.m3u8")!
        #expect(ContentClassifier.detectType(name: "Filmbox", group: "Filmbox", url: ts, duration: -1) == .live)
        #expect(ContentClassifier.detectType(name: "X", group: "Yabancı Filmler", url: ts, duration: -1) == .movie)
        #expect(ContentClassifier.detectType(name: "X", group: "Sinema", url: URL(string: "http://x/1.ts")!, duration: -1) == .live)
    }

    @Test func userStateResumeAndHistory() {
        var state = UserState()
        let item = PlaylistItem(id: "a", name: "A", url: URL(string: "http://x/a.mp4")!)
        state.setResumePosition(600, duration: 6000, for: item)
        #expect(state.resumePositions[item.stateKey] == 600)
        state.setResumePosition(5900, duration: 6000, for: item)
        #expect(state.resumePositions[item.stateKey] == nil)

        state.recordWatched(item)
        state.recordWatched(item)
        #expect(state.history.count == 1)
        state.toggleFavorite(item)
        #expect(state.isFavorite(item))
    }
}

@Suite struct LargePlaylistTests {
    /// > 1 MB so the parser splits it into parallel chunks; checks order, duplicates and per-entry options survive.
    @Test func chunkedParseMatchesInput() throws {
        var s = "#EXTM3U url-tvg=\"http://epg/x.xml\"\n"
        let n = 30_000
        for i in 0..<n {
            s += "#EXTINF:-1 tvg-logo=\"http://logo/\(i).png\" group-title=\"G\(i % 50)\",Kanal \(i)\n"
            if i % 1000 == 0 { s += "#EXTVLCOPT:http-user-agent=UA\(i)\n" }
            // Every 100th entry repeats an earlier URL.
            s += "http://host/live/u/p/\(i % 100 == 99 ? i - 1 : i).ts\n"
        }
        #expect(s.utf8.count > 2 << 20)
        let playlist = try M3UParser.parse(s)
        #expect(playlist.items.count == n)
        #expect(playlist.epgURL?.absoluteString == "http://epg/x.xml")
        #expect(playlist.items.map(\.name) == (0..<n).map { "Kanal \($0)" })
        #expect(Set(playlist.items.map(\.id)).count == n)
        #expect(playlist.items[5000].userAgent == "UA5000")
        #expect(playlist.items[5001].userAgent == nil)
        #expect(playlist.items[199].id.hasSuffix("#2"))
    }

    @Test func fastEpisodeMatcherAgreesWithPatterns() {
        let cases: [(String, EpisodeInfo?)] = [
            ("Breaking Bad S01E02", EpisodeInfo(seriesName: "Breaking Bad", season: 1, episode: 2)),
            ("Show.s2.e10.720p", EpisodeInfo(seriesName: "Show", season: 2, episode: 10)),
            ("Dark - S03 E08", EpisodeInfo(seriesName: "Dark", season: 3, episode: 8)),
            ("Lost 1x05", EpisodeInfo(seriesName: "Lost", season: 1, episode: 5)),
            ("Ezel 2. Sezon 14. Bölüm", EpisodeInfo(seriesName: "Ezel", season: 2, episode: 14)),
            ("Sky Sports 1 HD", nil),
            ("BBC S1", nil),
            ("Class S1Extra", nil),
            ("TRT 1", nil),
        ]
        for (title, expected) in cases {
            #expect(EpisodeInfo.parse(title) == expected, "\(title)")
        }
    }
}

@Suite struct SearchTextTests {
    @Test func foldsCaseAccentsAndTurkishI() {
        let key = SearchText.fold("İSTANBUL Şehir Işıkları – Çağ")
        #expect(SearchText.matches(key, SearchText.fold("istanbul")))
        #expect(SearchText.matches(key, SearchText.fold("sehir isik")))
        #expect(SearchText.matches(key, SearchText.fold("ÇAĞ")))
        #expect(!SearchText.matches(key, SearchText.fold("ankara")))
        #expect(SearchText.matches(SearchText.fold("Breaking Bad"), SearchText.fold("BAD")))
        #expect(SearchText.matches("abc", ""))
        #expect(SearchText.matches(SearchText.fold("TRT Spor ʰᵈ"), SearchText.fold("spor hd")))
    }
}
