import Foundation
import Testing
@testable import StreamCore

@Suite struct NextEpisodeTests {
    func ep(_ season: Int, _ episode: Int) -> PlaylistItem {
        let url = URL(string: "http://h/\(season)/\(episode)")!
        return PlaylistItem(id: url.absoluteString, name: "Show", url: url, group: "Drama", type: .series,
                            seriesName: "Show", season: season, episode: episode)
    }

    @Test func followsSeasonsInOrder() {
        func season(_ number: Int, _ count: Int) -> Season {
            Season(number: number, episodes: count == 0 ? [] : (1...count).map { ep(number, $0) })
        }
        let seasons = [season(0, 1), season(1, 2), season(2, 0), season(3, 1)]
        func after(_ s: Int, _ e: Int) -> [Int]? {
            NextEpisode.following(ep(s, e), in: seasons).map { [$0.season.number, $0.episode.episode ?? -1] }
        }
        #expect(after(1, 1) == [1, 2])
        #expect(after(1, 2) == [3, 1])  // skips an empty season
        #expect(after(3, 1) == nil)     // final episode
        #expect(after(0, 1) == nil)     // specials do not run on into season 1
        #expect(after(9, 9) == nil)
    }

    @Test func closingSecondsCoverAtMostTheLastQuarter() {
        #expect(NextEpisode.closingSeconds(position: 2639, duration: 2700, countdown: 60) == nil)
        #expect(NextEpisode.closingSeconds(position: 2640, duration: 2700, countdown: 60) == 60)
        #expect(NextEpisode.closingSeconds(position: 2701, duration: 2700, countdown: 60) == 0)
        #expect(NextEpisode.closingSeconds(position: 400, duration: 600, countdown: 300) == nil)
        #expect(NextEpisode.closingSeconds(position: 450, duration: 600, countdown: 300) == 150)
        #expect(NextEpisode.closingSeconds(position: 10, duration: 0, countdown: 60) == nil)
    }
}
