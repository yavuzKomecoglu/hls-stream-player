import Foundation
import StreamCore

/// Selection ids the category browser uses besides category names (a control character keeps them from clashing).
enum CategorySelection {
    static let featured = "\u{1F}featured"
    static let all = "\u{1F}all"

    static func isCategory(_ id: String) -> Bool { id != featured && id != all }
}

/// A section's categories grouped for the browser, computed once per loaded library.
struct CategoryIndex {
    let groups: [CategoryGroup]
    let byName: [String: CategoryEntry]
}

/// Category to open from outside the main window's pages (⌘K palette).
struct CategoryTarget {
    let section: LibrarySection
    let name: String
}

extension Notification.Name {
    static let openGuide = Notification.Name("openGuide")
    static let openCategory = Notification.Name("openCategory")
    static let focusCategorySearch = Notification.Name("focusCategorySearch")
    static let focusContentSearch = Notification.Name("focusContentSearch")
}

extension LibrarySection {
    var hasCategoryBrowser: Bool { self == .live || self == .movies || self == .series }
    /// Movies and series open on the Apple TV–style shelves; live TV on all channels.
    var hasFeatured: Bool { self == .movies || self == .series }
}

extension AppModel {
    /// Browser state is kept per playlist: category names differ between providers.
    private func categoryKey(_ section: LibrarySection) -> String {
        "\(selectedSourceID?.uuidString ?? "-")|\(section.rawValue)"
    }

    func categoryIndex(_ section: LibrarySection) -> CategoryIndex {
        if let cached = categoryGroupCache[section] { return cached }
        guard let library else { return CategoryIndex(groups: [], byName: [:]) }
        let list: [(name: String, count: Int)] = switch section {
        case .live: library.live.map { ($0.name, $0.items.count) }
        case .movies: library.movies.map { ($0.name, $0.items.count) }
        case .series: library.series.map { ($0.name, $0.series.count) }
        default: []
        }
        let groups = CategoryGrouping.group(list)
        let byName = Dictionary(groups.flatMap(\.entries).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let index = CategoryIndex(groups: groups, byName: byName)
        categoryGroupCache[section] = index
        return index
    }

    func selectedCategory(_ section: LibrarySection) -> String {
        let fallback = section.hasFeatured ? CategorySelection.featured : CategorySelection.all
        guard let id = selectedCategories[categoryKey(section)] else { return fallback }
        switch id {
        case CategorySelection.featured: return section.hasFeatured ? id : fallback
        case CategorySelection.all: return id
        default: return categoryIndex(section).byName[id] != nil ? id : fallback
        }
    }

    func selectCategory(_ id: String, in section: LibrarySection) {
        guard selectedCategories[categoryKey(section)] != id else { return }
        selectedCategories[categoryKey(section)] = id
    }

    func pinnedCategories(_ section: LibrarySection) -> [CategoryEntry] {
        let index = categoryIndex(section)
        return (pinnedCategories[categoryKey(section)] ?? []).compactMap { index.byName[$0] }
    }

    func isPinned(_ name: String, in section: LibrarySection) -> Bool {
        pinnedCategories[categoryKey(section)]?.contains(name) ?? false
    }

    func togglePin(_ name: String, in section: LibrarySection) {
        var list = pinnedCategories[categoryKey(section)] ?? []
        if let index = list.firstIndex(of: name) { list.remove(at: index) } else { list.append(name) }
        pinnedCategories[categoryKey(section)] = list
    }

    /// The last few opened categories, without the pinned ones (those are listed above anyway).
    func recentCategories(_ section: LibrarySection) -> [CategoryEntry] {
        let index = categoryIndex(section)
        return (recentCategories[categoryKey(section)] ?? []).filter { !isPinned($0, in: section) }.compactMap { index.byName[$0] }
    }

    func noteCategoryOpened(_ name: String, in section: LibrarySection) {
        guard CategorySelection.isCategory(name) else { return }
        let old = recentCategories[categoryKey(section)] ?? []
        guard old.first != name else { return }
        recentCategories[categoryKey(section)] = Array(([name] + old.filter { $0 != name }).prefix(5))
    }

    /// Expanded prefix groups; with only a few groups they all start open.
    func expandedGroups(_ section: LibrarySection) -> Set<String> {
        if let stored = expandedCategoryGroups[categoryKey(section)] { return stored }
        let titled = categoryIndex(section).groups.filter { $0.title != nil }
        return titled.count <= 3 ? Set(titled.map(\.id)) : []
    }

    func setGroup(_ id: String, expanded: Bool, in section: LibrarySection) {
        var set = expandedGroups(section)
        if expanded { set.insert(id) } else { set.remove(id) }
        expandedCategoryGroups[categoryKey(section)] = set
    }

    /// Shelves of the "Öne Çıkanlar" view: pinned categories first, then the provider's first ones.
    func featuredCategoryNames(_ section: LibrarySection, limit: Int = 8) -> [String] {
        let pinned = pinnedCategories(section).map(\.name)
        let provider = categoryIndex(section).groups.lazy.flatMap(\.entries).map(\.name).filter { !pinned.contains($0) }
        return pinned + provider.prefix(limit)
    }
}
