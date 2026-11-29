import Foundation
import Testing
@testable import StreamCore

@Suite struct SyncTests {
    let server = URL(string: "http://panel.example:8080")!

    func item(_ n: Int, _ type: ContentType = .movie) -> PlaylistItem {
        PlaylistItem(id: "http://h/\(n)", name: "Item \(n)", url: URL(string: "http://h/\(n)")!, type: type)
    }

    func source(_ user: String) -> PlaylistSource {
        PlaylistSource(name: user, location: .xtream(XtreamCredentials(server: server, username: user, password: "p")))
    }

    @Test func matchesSameAccountAndAddsMissing() {
        let mine = SyncPayload.Entry(source: source("A"), state: UserState())
        var theirsA = SyncPayload.Entry(source: source("a"), state: UserState())  // same account, other device
        theirsA.state.toggleFavorite(item(1))
        let theirsB = SyncPayload.Entry(source: source("B"), state: UserState())
        let merged = SyncMerge.merge(local: [mine], remote: [theirsA, theirsB])
        #expect(merged.count == 2)
        #expect(merged[0].source.id == mine.source.id)
        #expect(merged[0].state.isFavorite(item(1)))
        #expect(merged[1].source.lastUpdated == nil)
    }

    @Test func latestDeviceWinsResumePosition() {
        var a = UserState(), b = UserState()
        let film = item(7)
        a.recordWatched(film, at: Date(timeIntervalSince1970: 100))
        a.setResumePosition(600, duration: 6000, for: film)
        b.recordWatched(film, at: Date(timeIntervalSince1970: 200))
        b.setResumePosition(1200, duration: 6000, for: film)
        #expect(SyncMerge.merge(a, b).resumePositions[film.stateKey] == 1200)
        #expect(SyncMerge.merge(b, a).resumePositions[film.stateKey] == 1200)

        // Finished later on b: the position disappears everywhere.
        b.setResumePosition(5990, duration: 6000, for: film)
        #expect(SyncMerge.merge(a, b).resumePositions[film.stateKey] == nil)
    }

    @Test func historyIsUnitedByTime() {
        var a = UserState(), b = UserState()
        a.recordWatched(item(1), at: Date(timeIntervalSince1970: 10))
        b.recordWatched(item(2), at: Date(timeIntervalSince1970: 20))
        b.recordWatched(item(1), at: Date(timeIntervalSince1970: 30))
        let merged = SyncMerge.merge(a, b)
        #expect(merged.history.map(\.item.id) == [item(1).id, item(2).id])
    }
}
