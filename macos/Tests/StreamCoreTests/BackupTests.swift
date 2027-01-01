import Foundation
import Testing
@testable import StreamCore

@Suite struct BackupTests {
    let channel = PlaylistItem(id: "http://h/1.ts", name: "TRT 1", url: URL(string: "http://h/1.ts")!)
    let movie = PlaylistItem(id: "http://h/2.mkv", name: "Film", url: URL(string: "http://h/2.mkv")!, type: .movie)

    func entry(_ name: String, _ location: PlaylistSource.Location, favorite: PlaylistItem? = nil) -> SyncPayload.Entry {
        var state = UserState()
        if let favorite { state.toggleFavorite(favorite) }
        return .init(source: PlaylistSource(name: name, location: location, userAgent: "VLC", lastUpdated: Date()), state: state)
    }

    @Test func restoresEverythingOnAnEmptyMac() throws {
        let credentials = XtreamCredentials(server: URL(string: "http://panel:8080")!, username: "u", password: "p")
        var xtream = entry("Ev", .xtream(credentials), favorite: channel)
        xtream.state.recordWatched(movie)
        xtream.state.setResumePosition(600, duration: 5400, for: movie)
        let data = try Backup(entries: [xtream, entry("Liste", .remote(URL(string: "http://h/list.m3u")!))]).encoded()

        let (entries, missing) = try Backup.decode(data).merged(into: [], fileExists: { _ in false })
        #expect(entries.map(\.source.name) == ["Ev", "Liste"])
        #expect(entries[0].source.location == .xtream(credentials))
        #expect(entries[0].source.userAgent == "VLC")
        #expect(entries[0].source.lastUpdated == nil)  // downloaded again on first use
        #expect(entries[0].state.isFavorite(channel))
        #expect(entries[0].state.resumePositions[movie.stateKey] == 600)
        #expect(missing.isEmpty)
    }

    @Test func addsToWhatIsThere() throws {
        let url = URL(string: "http://h/list.m3u")!
        let local = entry("Benim Adım", .remote(url), favorite: movie)
        let backup = Backup(entries: [entry("Eski Ad", .remote(url), favorite: channel)])
        let (entries, _) = backup.merged(into: [local], fileExists: { _ in false })
        #expect(entries.count == 1)
        #expect(entries[0].source.id == local.source.id)
        #expect(entries[0].source.name == "Benim Adım")
        #expect(entries[0].state.isFavorite(channel) && entries[0].state.isFavorite(movie))
    }

    @Test func localFiles() {
        let here = URL(fileURLWithPath: "/tmp/here.m3u"), gone = URL(fileURLWithPath: "/tmp/gone.m3u")
        let backup = Backup(entries: [entry("Burada", .file(here), favorite: channel), entry("Yok", .file(gone))])
        let (entries, missing) = backup.merged(into: [], fileExists: { $0 == here })
        #expect(entries.map(\.source.name) == ["Burada"])
        #expect(missing == ["Yok"])
        // Restoring twice does not add it twice.
        #expect(backup.merged(into: entries, fileExists: { $0 == here }).entries.count == 1)
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: Backup.ReadError.notABackup) { try Backup.decode(Data("{}".utf8)) }
        #expect(throws: Backup.ReadError.notABackup) { try Backup.decode(Data("#EXTM3U".utf8)) }
        #expect(throws: Backup.ReadError.tooNew) { try Backup.decode(Data(#"{"kind":"hls-stream-player-backup","version":99}"#.utf8)) }
    }
}
