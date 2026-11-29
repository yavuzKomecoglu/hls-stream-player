import Foundation
import Testing
@testable import StreamCore

@Suite struct SortingTests {
    func item(_ name: String, added: Int? = nil, rating: Double? = nil) -> PlaylistItem {
        PlaylistItem(id: name, name: name, url: URL(string: "http://x/\(name.hashValue).mp4")!, type: .movie, added: added, rating: rating)
    }

    @Test func releaseYearFromTitles() {
        #expect(releaseYear(in: "Inception (2010)") == 2010)
        #expect(releaseYear(in: "Dune - 2021") == 2021)
        #expect(releaseYear(in: "2012 (2009)") == 2009)
        #expect(releaseYear(in: "Blade Runner 2049") == 2049)
        #expect(releaseYear(in: "Ocean's Eleven") == nil)
        #expect(releaseYear(in: "Room 1408") == nil)  // not a plausible year? 1408 < 1900
    }

    @Test func sortsByEachOrderStably() {
        let items = [
            item("Şahin (2019)", added: 300, rating: 6.1),
            item("Zorro (2005)", added: 100, rating: 7.5),
            item("Avatar (2009)", rating: 7.9),
            item("Sahil (2019)", added: 200),
        ]
        #expect(items.sorted(by: .provider).map(\.name) == items.map(\.name))
        #expect(items.sorted(by: .nameAscending).map(\.name) == ["Avatar (2009)", "Sahil (2019)", "Şahin (2019)", "Zorro (2005)"])
        #expect(items.sorted(by: .nameDescending).first?.name == "Zorro (2005)")
        // Newest first; entries without a date go last in provider order.
        #expect(items.sorted(by: .added).map(\.name) == ["Şahin (2019)", "Sahil (2019)", "Zorro (2005)", "Avatar (2009)"])
        // Same year keeps provider order.
        #expect(items.sorted(by: .year).map(\.name) == ["Şahin (2019)", "Sahil (2019)", "Avatar (2009)", "Zorro (2005)"])
        #expect(items.sorted(by: .rating).map(\.name) == ["Avatar (2009)", "Zorro (2005)", "Şahin (2019)", "Sahil (2019)"])
    }

    @Test func nameSortIgnoresTagsAndPrefixes() {
        #expect(titleSortKey(SearchText.fold("[4K] Çelik Adam (2013)")) == "celik adam (2013)")
        #expect(titleSortKey(SearchText.fold("4K Bıçaklar Çekildi")) == "bicaklar cekildi")
        #expect(titleSortKey(SearchText.fold("TR: Kurtlar Vadisi")) == "kurtlar vadisi")
        #expect(titleSortKey(SearchText.fold("2012 (2009)")) == "2012 (2009)")
        #expect(titleSortKey(SearchText.fold("Hdtv Show")) == "hdtv show")
        let items = ["[4K] Çelik Adam", "Avatar", "4K Bıçaklar"].map { item($0) }
        #expect(items.sorted(by: .nameAscending).map(\.name) == ["Avatar", "4K Bıçaklar", "[4K] Çelik Adam"])
    }
}
