import Foundation
import Testing
@testable import StreamCore

@Suite struct PlaybackSettingsTests {
    func decode(_ json: String) throws -> PlaybackSettings {
        try JSONDecoder().decode(PlaybackSettings.self, from: Data(json.utf8))
    }

    @Test func defaultsKeepThePreviousBehaviour() {
        let s = PlaybackSettings()
        #expect(s.reconnect && s.retries == 3 && s.delay == 2 && s.freeze == 0 && s.engine == .automatic)
        #expect(s.autoNext && s.showNext && s.nextSeconds == 60 && s.nextColor == .white)
    }

    @Test func invalidOrMissingValuesFallBackToDefaults() throws {
        #expect(try decode("{}") == PlaybackSettings())
        #expect(try decode(#"{"retries":7,"delay":-1,"freeze":"x","engine":"mpv","reconnect":"yes","autoNext":1,"showNext":"no","nextSeconds":7,"nextColor":"pink"}"#) == PlaybackSettings())
        var custom = PlaybackSettings()
        custom.reconnect = false; custom.retries = 0; custom.delay = 5; custom.freeze = 20; custom.engine = .avFoundation
        custom.autoNext = false; custom.showNext = false; custom.nextSeconds = 180; custom.nextColor = .dark
        #expect(try JSONDecoder().decode(PlaybackSettings.self, from: JSONEncoder().encode(custom)) == custom)
    }

    @Test func savesAndLoads() {
        let defaults = UserDefaults(suiteName: "PlaybackSettingsTests-\(UUID())")!
        #expect(PlaybackSettings.load(from: defaults) == PlaybackSettings())
        var s = PlaybackSettings(); s.freeze = 30
        s.save(to: defaults)
        #expect(PlaybackSettings.load(from: defaults).freeze == 30)
    }

    @Test func retryDelay() {
        var s = PlaybackSettings()
        #expect(s.retryDelay(attempt: 1) == 2)
        #expect(s.retryDelay(attempt: 3) == 2)
        #expect(s.retryDelay(attempt: 4) == nil)
        s.retries = 0; s.delay = 10
        #expect(s.retryDelay(attempt: 999) == 10)
        s.reconnect = false
        #expect(s.retryDelay(attempt: 1) == nil)
    }

    @Test func freezeDetector() {
        var d = FreezeDetector(timeout: 10)
        d.reset(now: 0)
        let steps: [(Double, TimeInterval, Bool)] = [(5, 1, false), (6, 2, false), (6, 11, false), (6, 12, true), (7, 13, false)]
        for (position, now, frozen) in steps {
            let result = d.check(position: position, now: now)
            #expect(result == frozen, "position \(position) at \(now)s")
        }
        var off = FreezeDetector(timeout: 0)
        off.reset(now: 0)
        let first = off.check(position: 1, now: 1), later = off.check(position: 1, now: 1e9)
        #expect(!first && !later)
    }
}
