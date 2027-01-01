import Foundation
import Testing
@testable import StreamCore

/// Mirrors `webos/test/search.test.ts`.
@Suite struct FuzzySearchTests {
    let list = ["TRT 1", "TRT 2", "TRT Haber", "Habertürk", "Galatasaray TV", "Fenerbahçe TV", "Yüzüklerin Efendisi: İki Kule", "Breaking Bad", "Матч ТВ"]

    func names(_ query: String) -> [String] { SearchText.search(list, query, key: SearchText.fold) }

    @Test func exactFirst() {
        #expect(names("haber").prefix(2) == ["TRT Haber", "Habertürk"])
        #expect(names("") == list)
    }

    @Test func typingErrors() {
        #expect(names("galatasray") == ["Galatasaray TV"])
        #expect(names("fenerbahcee") == ["Fenerbahçe TV"])
        #expect(names("braeking") == ["Breaking Bad"])
        #expect(names("yuzuklerin efendsi") == ["Yüzüklerin Efendisi: İki Kule"])
        #expect(names("матш") == ["Матч ТВ"])
    }

    @Test func wordOrderAndPrefixes() {
        #expect(names("haber trt") == ["TRT Haber"])
        #expect(names("galatsar") == ["Galatasaray TV"])
    }

    @Test func numbersAndShortWordsAreNotGuessed() {
        #expect(names("trt 1") == ["TRT 1"])
        #expect(names("trt 3").isEmpty)
        #expect(names("tgt").isEmpty)
        #expect(names("xyzxyz").isEmpty)
    }

    @Test func enoughExactResults() {
        let many = ["Haber 1", "Haber 2", "Haber 3", "Haber 4", "Haber 5", "Habre"]
        #expect(SearchText.search(many, "haber", key: SearchText.fold).count == 5)
    }
}
