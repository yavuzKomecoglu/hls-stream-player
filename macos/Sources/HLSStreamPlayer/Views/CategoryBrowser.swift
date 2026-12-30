import StreamCore
import SwiftUI

/// The layout Live TV, Movies and Series share: a searchable category column beside the selected category's content.
struct CategoryBrowser<Content: View>: View {
    @Environment(AppModel.self) private var model
    @AppStorage("categoryRail.visible") private var railVisible = true
    let section: LibrarySection
    let total: Int
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        let selection = model.selectedCategory(section)
        HStack(spacing: 0) {
            if railVisible {
                CategoryRail(section: section, total: total, selection: selection)
                    .frame(width: 264)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Rectangle().fill(Theme.stroke).frame(width: 1).ignoresSafeArea(edges: .top)
            }
            content(selection)
                .fadeOnChange(of: selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Grids start below the field; the featured hero still runs up under it and the toolbar.
                .safeAreaInset(edge: .top, spacing: 0) { ContentSearchField(section: section, selection: selection) }
                .clipped()
        }
        .animation(.easeInOut(duration: 0.2), value: railVisible)
        // Counted as "opened" once the user stays on it — arrowing through the list does not fill the recents.
        .task(id: selection) {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { model.noteCategoryOpened(selection, in: section) }
        }
    }
}

struct CategoryRail: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    let total: Int
    let selection: String

    @State private var query = ""
    @FocusState private var focus: Field?

    private enum Field { case search, list }

    var body: some View {
        let index = model.categoryIndex(section)
        let matches = query.isEmpty ? [] : CategoryGrouping.filter(index.groups, query: query)
        VStack(spacing: 0) {
            searchField(firstMatch: matches.first)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 6)
            ScrollViewReader { proxy in
                List(selection: Binding(get: { selection }, set: { if let id = $0 { model.selectCategory(id, in: section) } })) {
                    if query.isEmpty {
                        fixedRows(index)
                    } else {
                        Section("\(matches.count) kategori") {
                            if matches.isEmpty {
                                Text("Eşleşen kategori yok").foregroundStyle(Theme.tertiaryText)
                            }
                            ForEach(matches) { row($0.name, title: $0.name, count: $0.count, id: "m." + $0.name) }
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .focused($focus, equals: .list)
                .onAppear { reveal(selection, proxy) }
                .onChange(of: selection) { reveal(selection, proxy) }
            }
        }
        .background(Color.black.opacity(0.16))
        .onReceive(NotificationCenter.default.publisher(for: .focusCategorySearch)) { _ in focus = .search }
    }

    @ViewBuilder private func fixedRows(_ index: CategoryIndex) -> some View {
        Section {
            if section.hasFeatured {
                row(CategorySelection.featured, title: String(localized: "Öne Çıkanlar"), count: nil, id: "featured", icon: "sparkles")
            }
            row(CategorySelection.all, title: String(localized: "Tümü"), count: total, id: "all", icon: "square.grid.2x2")
        }
        let pinned = model.pinnedCategories(section)
        if !pinned.isEmpty {
            Section("Sabitlenenler") {
                ForEach(pinned) { row($0.name, title: $0.name, count: $0.count, id: "p." + $0.name, icon: "pin.fill") }
            }
        }
        let recent = model.recentCategories(section)
        if !recent.isEmpty {
            Section("Son Açılanlar") {
                ForEach(recent) { row($0.name, title: $0.name, count: $0.count, id: "r." + $0.name, icon: "clock") }
            }
        }
        Section("Kategoriler · \(index.byName.count)") {
            let expanded = model.expandedGroups(section)
            ForEach(index.groups) { group in
                if let title = group.title {
                    DisclosureGroup(isExpanded: Binding(get: { expanded.contains(group.id) },
                                                        set: { model.setGroup(group.id, expanded: $0, in: section) })) {
                        ForEach(group.entries) { row($0.name, title: $0.title, count: $0.count, id: "e." + $0.name) }
                    } label: {
                        HStack {
                            Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(group.count.formatted()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiaryText).monospacedDigit()
                        }
                        .help("\(group.entries.count) kategori")
                        .id(group.id)
                    }
                } else if let entry = group.entries.first {
                    row(entry.name, title: entry.title, count: entry.count, id: "e." + entry.name)
                }
            }
        }
    }

    private func row(_ tag: String, title: String, count: Int?, id: String, icon: String? = nil) -> some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondaryText).frame(width: 16)
            }
            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).help(tag == title ? "" : tag)
            Spacer(minLength: 6)
            if let count {
                Text(count.formatted()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiaryText).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .tag(tag)
        .id(id)
        .contextMenu {
            if CategorySelection.isCategory(tag) {
                Button(model.isPinned(tag, in: section) ? "Sabitlemeyi Kaldır" : "Kategoriyi Sabitle") { model.togglePin(tag, in: section) }
            }
        }
    }

    private func searchField(firstMatch: CategoryEntry?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.tertiaryText)
            TextField("Kategori ara  ⌘L", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focus, equals: .search)
                .onSubmit { if let firstMatch { model.selectCategory(firstMatch.name, in: section) } }
                .onKeyPress(.downArrow) {
                    if let firstMatch { model.selectCategory(firstMatch.name, in: section) }
                    focus = .list
                    return .handled
                }
                .onKeyPress(.escape) {
                    if query.isEmpty { return .ignored }
                    query = ""
                    return .handled
                }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focus == .search ? Theme.secondaryText : Theme.stroke))
    }

    /// Opens the selected category's group and scrolls it into view (e.g. after picking it in ⌘K).
    private func reveal(_ selection: String, _ proxy: ScrollViewProxy) {
        guard CategorySelection.isCategory(selection), query.isEmpty else { return }
        let index = model.categoryIndex(section)
        if let group = index.groups.first(where: { $0.title != nil && $0.entries.contains { $0.name == selection } }),
           !model.expandedGroups(section).contains(group.id) {
            model.setGroup(group.id, expanded: true, in: section)
        }
        DispatchQueue.main.async { proxy.scrollTo("e." + selection) }
    }
}

/// Searches the titles of the selected category (or the whole section), next to the category column's own search.
struct ContentSearchField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.searchQuery) private var query
    let section: LibrarySection
    let selection: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.tertiaryText)
            TextField(prompt, text: query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onKeyPress(.escape) {
                    if query.wrappedValue.isEmpty { return .ignored }
                    query.wrappedValue = ""
                    return .handled
                }
            if !query.wrappedValue.isEmpty {
                Button { query.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Theme.secondaryText : Theme.stroke))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .onReceive(NotificationCenter.default.publisher(for: .focusContentSearch)) { _ in focused = true }
    }

    private var prompt: String {
        if CategorySelection.isCategory(selection) && !model.searchAllCategories { return String(localized: "“\(selection)” içinde ara  ⌘F") }
        return switch section {
        case .live: String(localized: "Kanallarda ara  ⌘F")
        case .series: String(localized: "Dizilerde ara  ⌘F")
        default: String(localized: "Filmlerde ara  ⌘F")
        }
    }
}

/// Above search results: where the search runs, and categories whose name matches (one click opens them).
struct CategorySearchAccessory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.clearSearch) private var clearSearch
    let section: LibrarySection
    let search: String
    let selection: String

    var body: some View {
        @Bindable var model = model
        let matches = CategoryGrouping.filter(model.categoryIndex(section).groups, query: search)
        VStack(alignment: .leading, spacing: 12) {
            if CategorySelection.isCategory(selection) {
                Picker("Arama kapsamı", selection: $model.searchAllCategories) {
                    Text("“\(selection)” içinde").tag(false)
                    Text("Tüm kategorilerde").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("KATEGORİLER").font(.system(size: 11, weight: .heavy)).tracking(1).foregroundStyle(Theme.tertiaryText)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(matches.prefix(20)) { entry in
                                Button {
                                    model.selectCategory(entry.name, in: section)
                                    clearSearch()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "folder").font(.system(size: 11, weight: .semibold))
                                        Text(entry.name).lineLimit(1)
                                        Text(entry.count.formatted()).foregroundStyle(Theme.tertiaryText).monospacedDigit()
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(.white.opacity(0.1)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
        }
        .padding(.horizontal, Theme.pagePadding)
    }
}

/// Toolbar button showing/hiding the category column (also ⌥⌘S in the View menu).
struct CategoryRailToggle: View {
    @AppStorage("categoryRail.visible") private var railVisible = true

    var body: some View {
        Button { railVisible.toggle() } label: {
            Label(railVisible ? "Kategorileri Gizle" : "Kategorileri Göster", systemImage: "list.bullet.indent")
        }
        .help(railVisible ? "Kategori sütununu gizle (⌥⌘S)" : "Kategori sütununu göster (⌥⌘S)")
    }
}

struct ClearSearchAction {
    var handler: @MainActor () -> Void
    @MainActor func callAsFunction() { handler() }
}

extension EnvironmentValues {
    @Entry var clearSearch = ClearSearchAction {}
    /// The live (not yet debounced) search text, for fields outside the toolbar.
    @Entry var searchQuery: Binding<String> = .constant("")
}
