import XCTest
@testable import StreamCore

final class CategoryGroupingTests: XCTestCase {
    func testSplitsCommonPrefixForms() {
        XCTAssertEqual(CategoryGrouping.split("TR | Aksiyon")?.prefix, "TR")
        XCTAssertEqual(CategoryGrouping.split("TR | Aksiyon")?.rest, "Aksiyon")
        XCTAssertEqual(CategoryGrouping.split("[EN] Drama")?.prefix, "EN")
        XCTAssertEqual(CategoryGrouping.split("|DE| Komödie")?.rest, "Komödie")
        XCTAssertEqual(CategoryGrouping.split("TR: Film: Korku")?.prefix, "TR")
        XCTAssertEqual(CategoryGrouping.split("VOD - Yerli")?.rest, "Yerli")
        XCTAssertNil(CategoryGrouping.split("Aksiyon"))
        XCTAssertNil(CategoryGrouping.split("TR |"))
    }

    func testGroupsKeepProviderOrderAndLeaveSmallPrefixesLoose() {
        let groups = CategoryGrouping.group([
            ("Yeni Eklenenler", 5), ("TR | Aksiyon", 10), ("EN | Drama", 3), ("TR | Komedi", 4),
            ("tr | Korku", 2), ("EN | Horror", 1),
        ])
        XCTAssertEqual(groups.map(\.title), [nil, "TR", nil, nil])
        XCTAssertEqual(groups[1].entries.map(\.title), ["Aksiyon", "Komedi", "Korku"])
        XCTAssertEqual(groups[1].entries.map(\.name), ["TR | Aksiyon", "TR | Komedi", "tr | Korku"])
        XCTAssertEqual(groups[1].count, 16)
        XCTAssertEqual(groups[2].entries.first?.title, "EN | Drama")
    }

    func testSinglePrefixSharedByAllIsFlattened() {
        let groups = CategoryGrouping.group([("Filmler | A", 1), ("Filmler | B", 1), ("Filmler | C", 1)])
        XCTAssertEqual(groups.count, 3)
        XCTAssertTrue(groups.allSatisfy { $0.title == nil })
        XCTAssertEqual(groups.map { $0.entries[0].title }, ["A", "B", "C"])
    }

    func testFilterMatchesFullNameAccentInsensitive() {
        let groups = CategoryGrouping.group([("TR | Aksiyon", 1), ("TR | Bilim Kurgu", 1), ("TR | Çocuk", 1), ("EN | Kids", 1)])
        XCTAssertEqual(CategoryGrouping.filter(groups, query: "cocuk").map(\.name), ["TR | Çocuk"])
        XCTAssertEqual(CategoryGrouping.filter(groups, query: "tr").count, 3)
        XCTAssertEqual(CategoryGrouping.filter(groups, query: "  ").count, 4)
    }
}
