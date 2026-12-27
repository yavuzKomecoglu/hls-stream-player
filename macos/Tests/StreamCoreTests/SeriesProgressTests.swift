import Foundation
import Testing
@testable import StreamCore

@Suite struct SeriesProgressTests {
    func episode(_ season: Int, _ number: Int?, series: String = "Show", group: String = "Drama", duration: Int = -1) -> PlaylistItem {
        let url = URL(string: "http://h/\(series)/\(season)/\(number ?? 0)")!
        return PlaylistItem(id: url.absoluteString, name: "\(series) \(season)x\(number ?? 0)", url: url, group: group,
                            duration: duration, type: .series, seriesName: series, season: season, episode: number)
    }

    func show(_ episodes: [PlaylistItem], name: String = "Show", group: String = "Drama") -> Series {
        Series(name: name, group: group, seasons: Dictionary(grouping: episodes) { $0.season ?? 1 }
            .sorted { $0.key < $1.key }.map { Season(number: $0.key, episodes: $0.value) })
    }

    @Test func episodeCode() {
        #expect(episode(2, 4).episodeCode == "S02E04")
        #expect(episode(12, 105).episodeCode == "S12E105")
        #expect(episode(3, nil).episodeCode == "S03")
    }

    @Test func neverStartedHasNoProgress() {
        let e = episode(1, 1)
        #expect(UserState().seriesProgress(for: show([e])) == nil)
    }

    @Test func inProgressEpisodeShowsHowFarIn() {
        // The issue's example: stopped 18 minutes into a 45-minute episode.
        let e = episode(2, 4)
        var state = UserState()
        state.recordWatched(e)
        state.setResumePosition(18 * 60, duration: 45 * 60, for: e)
        let progress = state.seriesProgress(for: show([episode(2, 3), e, episode(2, 5)]))
        #expect(progress?.episode.episodeCode == "S02E04")
        #expect(abs((progress?.fraction ?? 0) - 0.4) < 0.001)
    }

    @Test func unknownDurationLeavesFractionNil() {
        let e = episode(1, 2)
        var state = UserState()
        state.recordWatched(e)
        state.setResumePosition(600, duration: 0, for: e)
        let progress = state.seriesProgress(for: show([e]))
        #expect(progress?.episode == e)
        #expect(progress?.fraction == nil)
    }

    @Test func playlistDurationIsUsedWhenThePlayerDidNotReportOne() {
        let e = episode(1, 2, duration: 1200)
        var state = UserState()
        state.recordWatched(e)
        state.setResumePosition(300, duration: 0, for: e)
        #expect(state.seriesProgress(for: show([e]))?.fraction == 0.25)
    }

    @Test func mostRecentEpisodeWins() {
        let (a, b) = (episode(1, 1), episode(1, 2))
        var state = UserState()
        state.recordWatched(a, at: Date(timeIntervalSince1970: 100))
        state.setResumePosition(300, duration: 1000, for: a)
        state.recordWatched(b, at: Date(timeIntervalSince1970: 200))
        state.setResumePosition(500, duration: 1000, for: b)
        let progress = state.seriesProgress(for: show([a, b]))
        #expect(progress?.episode == b)
        #expect(progress?.fraction == 0.5)
    }

    @Test func finishedEpisodeMovesToTheNextOne() {
        let (a, b) = (episode(1, 9), episode(2, 1))
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(2700, duration: 2700, for: a)
        #expect(state.history[0].finished == true)
        let progress = state.seriesProgress(for: show([a, b]))
        #expect(progress?.episode == b)
        #expect(progress?.fraction == 0)
    }

    @Test func finishedFinalEpisodeHidesTheLabel() {
        let a = episode(1, 1)
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(2700, duration: 2700, for: a)
        #expect(state.seriesProgress(for: show([a])) == nil)
    }

    @Test func finishedWithUnknownEpisodeListShowsAFullBar() {
        // Xtream series list their episodes only once opened.
        let a = episode(1, 3)
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(2700, duration: 2700, for: a)
        let unopened = Series(name: "Show", group: "Drama", seasons: [], xtreamID: 42)
        #expect(state.seriesProgress(for: unopened) == SeriesProgress(episode: a, fraction: 1))
    }

    @Test func seekingBackClearsFinished() {
        let a = episode(1, 1)
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(2700, duration: 2700, for: a)
        state.setResumePosition(600, duration: 2700, for: a)
        #expect(state.history[0].finished == nil)
        #expect(state.seriesProgress(for: show([a]))?.episode == a)
    }

    @Test func briefPlayShowsTheEpisodeWithAnEmptyBar() {
        let a = episode(1, 5)
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(10, duration: 2700, for: a)
        #expect(state.seriesProgress(for: show([a, episode(1, 6)])) == SeriesProgress(episode: a, fraction: 0))
    }

    @Test func matchesBySeriesNameAndGroup() {
        let other = episode(1, 1, series: "Show", group: "Comedy")
        var state = UserState()
        state.recordWatched(other)
        state.setResumePosition(300, duration: 1000, for: other)
        #expect(state.seriesProgress(for: show([episode(1, 1)])) == nil)
        #expect(state.seriesProgress(for: show([other], group: "Comedy"))?.episode == other)
    }

    @Test func ungroupedEpisodesMatchTheUncategorizedSeries() {
        let e = episode(1, 1, group: "")
        var state = UserState()
        state.recordWatched(e)
        state.setResumePosition(300, duration: 1000, for: e)
        #expect(state.seriesProgress(for: show([e], group: MediaLibrary.uncategorized))?.episode == e)
    }

    @Test func finishedFlagSurvivesCodingAndOldFilesDecode() throws {
        let a = episode(1, 1)
        var state = UserState()
        state.recordWatched(a)
        state.setResumePosition(2700, duration: 2700, for: a)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(UserState.self, from: encoder.encode(state))
        #expect(decoded.history[0].finished == true)

        let old = #"{"favorites":{},"history":[{"item":{"id":"x","name":"x","url":"http://h/x","group":"","duration":-1,"type":"series"},"watchedAt":"2026-01-01T00:00:00Z"}],"resumePositions":{}}"#
        let legacy = try decoder.decode(UserState.self, from: Data(old.utf8))
        #expect(legacy.history[0].finished == nil)
    }

    @Test func syncKeepsTheLatestDevicesFinishedFlag() {
        let a = episode(1, 1)
        var phone = UserState(), mac = UserState()
        mac.recordWatched(a, at: Date(timeIntervalSince1970: 100))
        mac.setResumePosition(600, duration: 2700, for: a)
        phone.recordWatched(a, at: Date(timeIntervalSince1970: 200))
        phone.setResumePosition(2700, duration: 2700, for: a)
        let merged = SyncMerge.merge(mac, phone)
        #expect(merged.history[0].finished == true)
        #expect(merged.resumePositions.isEmpty)
    }

    @Test func watchedEpisodesKeepAFullBar() {
        let (a, b) = (episode(1, 1), episode(1, 2))
        var state = UserState()
        #expect(state.progressBar(for: a) == nil)
        state.recordWatched(a)
        state.setResumePosition(600, duration: 2400, for: a)
        #expect(state.progressBar(for: a) == 0.25)
        state.setResumePosition(2400, duration: 2400, for: a)
        #expect(state.progressBar(for: a) == 1)
        #expect(state.progressBar(for: b) == nil)
        // Opened again: a short look keeps the full bar, watching on shows the new position.
        state.recordWatched(a)
        state.setResumePosition(10, duration: 2400, for: a)
        #expect(state.progressBar(for: a) == 1)
        state.setResumePosition(1200, duration: 2400, for: a)
        #expect(state.progressBar(for: a) == 0.5)
        // The bar outlives the history.
        state.setResumePosition(2400, duration: 2400, for: a)
        state.history = []
        #expect(state.progressBar(for: a) == 1)
    }

    @Test func watchedMarksMigrateMergeAndStayLimited() {
        let (a, b) = (episode(1, 1), episode(1, 2))
        var old = UserState(), new = UserState()
        old.recordWatched(a)
        old.setResumePosition(2400, duration: 2400, for: a)
        old.watched = nil  // saved by an older version
        new.recordWatched(b)
        new.setResumePosition(2400, duration: 2400, for: b)
        let merged = SyncMerge.merge(old, new)
        #expect(merged.progressBar(for: a) == 1)
        #expect(merged.progressBar(for: b) == 1)
        old.migrateWatched()
        #expect(old.progressBar(for: a) == 1)
        var state = UserState()
        for (i, key) in ["a", "b", "c"].enumerated() { state.markWatched(key, at: Date(timeIntervalSince1970: Double(i)), limit: 2) }
        #expect(state.watched?.keys.sorted() == ["b", "c"])
    }
}
