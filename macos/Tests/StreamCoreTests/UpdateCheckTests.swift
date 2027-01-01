import Testing
@testable import StreamCore

/// Mirrors the version rules in `webos/test/update.test.ts`.
@Suite struct UpdateCheckTests {
    @Test func versionsCompareByNumber() {
        #expect(UpdateCheck.isNewer("v1.10.0", than: "1.9.3"))
        #expect(UpdateCheck.isNewer("2", than: "1.9.3"))
        for version in ["1.3.2", "1.3", "1.3.1", "", "nightly", "1.4.0-beta"] {
            #expect(!UpdateCheck.isNewer(version, than: "1.3.2"), "\(version)")
        }
    }
}
