import AppKit
import Carbon.HIToolbox
import StreamCore
import Observation
import SwiftUI

/// ⌘K / ⌃⌥Space quick search: a Spotlight-style panel over everything (also over the full-screen player)
/// that finds channels, movies and series across the whole library and plays them with Enter.
@MainActor
final class CommandPaletteController {
    private unowned let services: MacServices
    private var panel: NSPanel?

    init(services: MacServices) {
        self.services = services
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - visible.height * 0.16))
        }
        NotificationCenter.default.post(name: .paletteWillShow, object: nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = PalettePanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 470),
                                 styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = true
        panel.onResign = { [weak self] in self?.hide() }
        let host = NSHostingView(rootView: PaletteView(services: services, close: { [weak self] in self?.hide() }))
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }
}

private final class PalettePanel: NSPanel {
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

extension Notification.Name {
    static let paletteWillShow = Notification.Name("paletteWillShow")
    static let openSeriesDetail = Notification.Name("openSeriesDetail")
    static let openMovieDetail = Notification.Name("openMovieDetail")
}

// MARK: - Results

private struct PaletteResult: Identifiable {
    enum Kind {
        case item(PlaylistItem)
        case series(Series)
        case category(CategoryTarget)
        case action(() -> Void)
    }

    let id: String
    let section: String
    let title: String
    let subtitle: String
    let image: URL?
    let icon: String
    let kind: Kind
}

@MainActor
@Observable
private final class PaletteSearch {
    var query = "" { didSet { schedule() } }
    private(set) var results: [PaletteResult] = []
    var selection = 0
    private var task: Task<Void, Never>?
    let services: MacServices

    init(services: MacServices) {
        self.services = services
    }

    func reset() {
        query = ""
        selection = 0
        schedule()
    }

    private func schedule() {
        task?.cancel()
        let query = self.query
        let services = self.services
        task = Task {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(90)) }
            guard !Task.isCancelled else { return }
            let found = query.isEmpty ? Self.suggestions(services) : await Self.search(query, services: services)
            guard !Task.isCancelled else { return }
            results = found
            selection = 0
        }
    }

    private static func suggestions(_ services: MacServices) -> [PaletteResult] {
        let model = services.model
        var out: [PaletteResult] = []
        for item in model.continueWatching.prefix(3) { out.append(result(item, section: String(localized: "İzlemeye Devam Et"))) }
        for item in model.favorites(of: .live).prefix(5) { out.append(result(item, section: String(localized: "Favori Kanallar"))) }
        for item in model.recentChannels.filter({ !model.isFavorite($0) }).prefix(4) { out.append(result(item, section: String(localized: "Son Kanallar"))) }
        out += actions(services)
        return out
    }

    private static func actions(_ services: MacServices) -> [PaletteResult] {
        var list: [PaletteResult] = [
            PaletteResult(id: "a.multi", section: String(localized: "Komutlar"), title: String(localized: "Çoklu İzleme"), subtitle: String(localized: "2 veya 4 kanalı aynı anda izleyin · ⇧⌘M"),
                          image: nil, icon: "square.grid.2x2", kind: .action { services.showMultiview() }),
            PaletteResult(id: "a.refresh", section: String(localized: "Komutlar"), title: String(localized: "Playlist'i Yenile"), subtitle: services.model.selectedSource?.name ?? "",
                          image: nil, icon: "arrow.clockwise", kind: .action { Task { await services.model.refresh() } }),
        ]
        if services.player.current != nil {
            list.insert(PaletteResult(id: "a.mini", section: String(localized: "Komutlar"), title: String(localized: "Mini Oynatıcı"), subtitle: String(localized: "Her zaman üstte küçük pencere · I"),
                                      image: nil, icon: "pip.enter", kind: .action {
                services.showPlayer()
                NotificationCenter.default.post(name: .toggleMiniPlayer, object: nil)
            }), at: 0)
        }
        return list
    }

    private static func result(_ item: PlaylistItem, section: String) -> PaletteResult {
        let subtitle = switch item.type {
        case .live: String(localized: "Canlı · \(item.group)")
        case .movie: String(localized: "Film · \(item.group)")
        case .series: "\(item.seriesName ?? String(localized: "Dizi")) · \(NowPlayingCenter.episodeText(item))"
        }
        return PaletteResult(id: section + item.id, section: section, title: item.name, subtitle: subtitle, image: item.logo,
                             icon: item.type == .live ? "tv" : "film", kind: .item(item))
    }

    private static func search(_ query: String, services: MacServices) async -> [PaletteResult] {
        guard let library = services.model.library else { return [] }
        let folded = SearchText.fold(query)
        // Up to a few hundred thousand entries: filter off the main thread, best (prefix) matches first.
        let (live, movies, series) = await Task.detached(priority: .userInitiated) { () -> ([PlaylistItem], [PlaylistItem], [Series]) in
            func top<T>(_ list: [T], _ key: (T) -> String, limit: Int) -> [T] {
                var prefix: [T] = [], other: [T] = []
                for element in list {
                    let k = key(element)
                    guard SearchText.matches(k, folded) else { continue }
                    if k.hasPrefix(folded) { prefix.append(element) } else if other.count < limit { other.append(element) }
                    if prefix.count >= limit { break }
                }
                let exact = Array((prefix + other).prefix(limit))
                // Few hits: close spellings after them (the search returns the exact ones first again).
                return exact.count >= limit ? exact : exact + SearchText.search(list, query, key: key).dropFirst(exact.count).prefix(limit - exact.count)
            }
            return (top(library.allLive, \.searchKey, limit: 7), top(library.allMovies, \.searchKey, limit: 6), top(library.allSeries, \.searchKey, limit: 6))
        }.value
        var out = live.map { result($0, section: String(localized: "Canlı TV")) } + movies.map { result($0, section: String(localized: "Filmler")) }
        out += series.map { s in
            PaletteResult(id: "s." + s.group + s.name, section: String(localized: "Diziler"), title: s.name, subtitle: String(localized: "Dizi · \(s.group)"), image: s.logo,
                          icon: "tv", kind: .series(s))
        }
        out += categories(query, services: services)
        out += actions(services).filter { SearchText.matches(SearchText.fold($0.title), folded) }
        return out
    }

    /// Matching category names, so "korku" + Enter opens the horror category.
    private static func categories(_ query: String, services: MacServices) -> [PaletteResult] {
        let sections: [(LibrarySection, (Int) -> String)] = [
            (.movies, { String(localized: "Film kategorisi · \($0) film") }),
            (.series, { String(localized: "Dizi kategorisi · \($0) dizi") }),
            (.live, { String(localized: "Canlı TV kategorisi · \($0) kanal") }),
        ]
        return sections.flatMap { section, subtitle in
            CategoryGrouping.filter(services.model.categoryIndex(section).groups, query: query).prefix(3).map { entry in
                PaletteResult(id: "c.\(section.rawValue).\(entry.name)", section: String(localized: "Kategoriler"), title: entry.name,
                              subtitle: subtitle(entry.count), image: nil, icon: "folder",
                              kind: .category(CategoryTarget(section: section, name: entry.name)))
            }
        }
    }
}

// MARK: - View

private struct PaletteView: View {
    let services: MacServices
    let close: () -> Void
    @State private var search: PaletteSearch
    @FocusState private var fieldFocused: Bool

    init(services: MacServices, close: @escaping () -> Void) {
        self.services = services
        self.close = close
        _search = State(initialValue: PaletteSearch(services: services))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .medium)).foregroundStyle(.secondary)
                TextField("Kanal, film veya dizi ara…", text: $search.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .regular))
                    .focused($fieldFocused)
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                    .onSubmit { activate(search.selection) }
                Text("esc").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.tertiary))
            }
            .padding(.horizontal, 20)
            .frame(height: 64)

            Divider().opacity(0.5)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if search.results.isEmpty {
                            Text(services.model.library == nil ? "Playlist yükleniyor…" : search.query.isEmpty ? "Yazmaya başlayın" : "Sonuç bulunamadı")
                                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 40)
                        }
                        ForEach(Array(search.results.enumerated()), id: \.element.id) { index, result in
                            if index == 0 || search.results[index - 1].section != result.section {
                                Text(result.section.uppercased()).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.tertiary)
                                    .padding(.horizontal, 14).padding(.top, index == 0 ? 6 : 12).padding(.bottom, 3)
                            }
                            PaletteRow(result: result, selected: index == search.selection)
                                .id(result.id)
                                .onTapGesture { activate(index) }
                                .onHover { if $0 { search.selection = index } }
                        }
                    }
                    .padding(8)
                }
                .onChange(of: search.selection) {
                    if search.results.indices.contains(search.selection) { proxy.scrollTo(search.results[search.selection].id) }
                }
            }

            HStack(spacing: 16) {
                hint("↑↓", "Seç")
                hint("↩", "Oynat")
                hint("⌃⌥Space", "Her yerden aç")
                Spacer()
                Text(services.model.selectedSource?.name ?? "").lineLimit(1)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .frame(height: 34)
            .background(.black.opacity(0.15))
        }
        .frame(width: 680, height: 470)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
        .onReceive(NotificationCenter.default.publisher(for: .paletteWillShow)) { _ in
            search.reset()
            fieldFocused = true
        }
        .onAppear {
            search.reset()
            fieldFocused = true
        }
    }

    private func hint(_ key: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Text(key).fontWeight(.semibold)
            Text(text)
        }
    }

    private func move(_ delta: Int) {
        guard !search.results.isEmpty else { return }
        search.selection = (search.selection + delta + search.results.count) % search.results.count
    }

    private func activate(_ index: Int) {
        guard search.results.indices.contains(index) else { return }
        let result = search.results[index]
        close()
        switch result.kind {
        case .item(let item):
            services.play(item)
        case .series(let series):
            services.showMain()
            NotificationCenter.default.post(name: .openSeriesDetail, object: series)
        case .category(let target):
            services.showMain()
            NotificationCenter.default.post(name: .openCategory, object: target)
        case .action(let action):
            action()
        }
    }
}

private struct PaletteRow: View {
    let result: PaletteResult
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if result.image != nil {
                    CachedImage(url: result.image, maxPixelSize: 160) { EmptyArtwork(title: result.title, showsTitle: false) }
                } else {
                    Image(systemName: result.icon).font(.system(size: 16, weight: .semibold))
                }
            }
            .frame(width: 44, height: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.07)))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(result.subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if selected { Image(systemName: "return").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.white.opacity(0.14) : .clear))
        .contentShape(Rectangle())
    }
}

// MARK: - Global hot key

/// System-wide ⌃⌥Space through the Carbon hot key API (no Accessibility permission needed).
@MainActor
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    nonisolated(unsafe) private static var current: GlobalHotKey?

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func register() {
        guard ref == nil else { return }
        Self.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKey.current?.action() } }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x4853_5031), id: 1)  // "HSP1"
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        ref = nil
        handler = nil
    }
}
