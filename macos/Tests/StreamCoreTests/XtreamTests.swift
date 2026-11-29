import Foundation
import Testing
@testable import StreamCore

@Suite struct XtreamTests {
    let creds = XtreamCredentials(server: URL(string: "http://panel.example.com:8080")!, username: "user", password: "p@ss")

    func json(_ s: String) -> Data { Data(s.utf8) }

    var catalog: XtreamCatalog {
        XtreamCatalog(responses: [
            "account": json(#"{"user_info":{"auth":1,"status":"Active","exp_date":"1893456000","max_connections":"2","active_cons":0,"is_trial":"0","allowed_output_formats":["m3u8","ts"]},"server_info":{}}"#),
            "get_live_categories": json(#"[{"category_id":"2","category_name":"Spor"},{"category_id":"1","category_name":"Ulusal"}]"#),
            // stream_id as number and as string; one stream in an unknown category.
            "get_live_streams": json(#"[{"stream_id":101,"name":"TRT 1","stream_icon":"http://logo/trt1.png","epg_channel_id":"trt1.tr","category_id":"1"},{"stream_id":"102","name":"beIN 1","stream_icon":"","category_id":2},{"stream_id":103,"name":"Gizli","category_id":"99"}]"#),
            "get_vod_categories": json(#"[{"category_id":"10","category_name":"Aksiyon"}]"#),
            "get_vod_streams": json(#"[{"stream_id":201,"name":"Film A","stream_icon":"http://img/a.jpg","category_id":"10","container_extension":"mkv"}]"#),
            "get_series_categories": json(#"[{"category_id":"20","category_name":"Yerli Dizi"}]"#),
            "get_series": json(#"[{"series_id":"301","name":"Dizi X","cover":"http://img/x.jpg","category_id":"20","rating":"8.1","plot":"Konu"}]"#),
        ])
    }

    @Test func parsesCredentialsFromPanelLink() throws {
        let c = try #require(XtreamCredentials.parse(server: "http://host.tv:8000/get.php?username=ali&password=123&type=m3u_plus&output=ts"))
        #expect(c.server.absoluteString == "http://host.tv:8000")
        #expect(c.username == "ali")
        #expect(c.password == "123")

        let bare = try #require(XtreamCredentials.parse(server: "host.tv:8000/", username: "a", password: "b"))
        #expect(bare.server.absoluteString == "http://host.tv:8000")
        #expect(XtreamCredentials.parse(server: "host.tv") == nil)
    }

    @Test func accountAndAuthFailure() throws {
        let account = try XtreamClient.parseAccount(catalog.responses["account"]!)
        #expect(account.maxConnections == 2)
        #expect(account.expiresAt == Date(timeIntervalSince1970: 1893456000))
        #expect(throws: XtreamError.self) { try XtreamClient.parseAccount(json(#"{"user_info":{"auth":0}}"#)) }
        #expect(throws: XtreamError.self) { try XtreamClient.parseAccount(json("[]")) }
    }

    @Test func buildsLibraryInPanelCategoryOrder() throws {
        let lib = try XtreamClient(credentials: creds).makeLibrary(from: catalog)
        #expect(lib.live.map(\.name) == ["Spor", "Ulusal", MediaLibrary.uncategorized])
        let trt = try #require(lib.allLive.first { $0.name == "TRT 1" })
        #expect(trt.url.absoluteString == "http://panel.example.com:8080/live/user/p@ss/101.ts")
        #expect(trt.group == "Ulusal")
        #expect(trt.tvgID == "trt1.tr")
        #expect(lib.allLive.first { $0.name == "beIN 1" }?.logo == nil)

        let film = try #require(lib.allMovies.first)
        #expect(film.url.absoluteString == "http://panel.example.com:8080/movie/user/p@ss/201.mkv")
        #expect(film.type == .movie)

        let show = try #require(lib.allSeries.first)
        #expect(show.xtreamID == 301)
        #expect(show.needsEpisodes)
        #expect(show.group == "Yerli Dizi")
        #expect(lib.epgURL?.absoluteString.contains("xmltv.php") == true)
    }

    @Test func parsesSeriesInfoBothShapes() throws {
        let show = Series(name: "Dizi X", group: "Yerli Dizi", seasons: [], xtreamID: 301)
        let client = XtreamClient(credentials: creds)
        let dict = json(#"{"info":{"plot":"Uzun konu"},"episodes":{"2":[{"id":"9","episode_num":1,"title":"S2 B1","container_extension":"mp4","season":2}],"1":[{"id":"8","episode_num":"2","title":"S1 B2","container_extension":"mkv","season":"1","info":{"duration_secs":2700}},{"id":"7","episode_num":1,"title":"S1 B1","container_extension":"mkv","season":1}]}}"#)
        let loaded = try client.parseSeriesInfo(dict, series: show)
        #expect(loaded.seasons.map(\.number) == [1, 2])
        #expect(loaded.seasons[0].episodes.map(\.episode) == [1, 2])
        #expect(loaded.seasons[0].episodes[1].duration == 2700)
        #expect(loaded.seasons[0].episodes[0].url.absoluteString == "http://panel.example.com:8080/series/user/p@ss/7.mkv")
        #expect(loaded.plot == "Uzun konu")
        #expect(!loaded.needsEpisodes)

        let array = json(#"{"episodes":[[{"id":"7","episode_num":1,"title":"A","season":1}]]}"#)
        #expect(try client.parseSeriesInfo(array, series: show).episodeCount == 1)
    }
}

@Suite struct XtreamLargeTests {
    /// Large enough to take the parallel item-building path; order and category grouping must be preserved.
    @Test func largeCatalogKeepsOrder() throws {
        let n = 30_000
        let vod: [[String: Any]] = (0..<n).map { ["stream_id": $0, "name": "Film \($0)", "category_id": "\($0 % 3)", "container_extension": "mp4"] }
        let catalog = XtreamCatalog(responses: [
            "get_vod_categories": try JSONSerialization.data(withJSONObject: [["category_id": "0", "category_name": "A"], ["category_id": "1", "category_name": "B"], ["category_id": "2", "category_name": "C"]]),
            "get_vod_streams": try JSONSerialization.data(withJSONObject: vod),
        ])
        let client = XtreamClient(credentials: XtreamCredentials(server: URL(string: "http://h:1")!, username: "u", password: "p"))
        let lib = try client.makeLibrary(from: catalog)
        #expect(lib.allMovies.count == n)
        #expect(lib.movies.map(\.name) == ["A", "B", "C"])
        #expect(lib.movies[1].items.prefix(3).map(\.name) == ["Film 1", "Film 4", "Film 7"])
        #expect(Set(lib.allMovies.map(\.id)).count == n)
    }
}

@Suite struct EPGTests {
    @Test func parsesShortEPG() {
        let json = """
        {"epg_listings":[
          {"title":"\(Data("Akşam Haberleri".utf8).base64EncodedString())","description":"\(Data("Gündem".utf8).base64EncodedString())","start_timestamp":"1000","stop_timestamp":"2000"},
          {"title":"\(Data("Film".utf8).base64EncodedString())","start_timestamp":"2000","stop_timestamp":"3000"}
        ]}
        """
        let list = XtreamClient.parseShortEPG(Data(json.utf8))
        #expect(list.map(\.title) == ["Akşam Haberleri", "Film"])
        #expect(list.first?.summary == "Gündem")
        let nn = XtreamClient.nowNext(list, at: Date(timeIntervalSince1970: 1500))
        #expect(nn.now?.title == "Akşam Haberleri")
        #expect(nn.next?.title == "Film")
        #expect(abs((nn.now?.progress(at: Date(timeIntervalSince1970: 1500)) ?? 0) - 0.5) < 0.001)
    }

    @Test func readsStreamID() {
        #expect(XtreamClient.streamID(from: URL(string: "http://h:80/live/u/p/12345.ts")!) == "12345")
        #expect(XtreamClient.streamID(from: URL(string: "http://h:80/u/p/777")!) == "777")
        #expect(XtreamClient.streamID(from: URL(string: "http://h/hls/stream.m3u8")!) == nil)
    }
}
