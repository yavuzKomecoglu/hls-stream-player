import StreamCore
import SwiftUI

enum Route: Hashable {
    case movie(PlaylistItem)
    case series(Series)
    case movieCategory(String)
    case seriesCategory(String)
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    @Environment(\.openWindow) private var openWindow

    @State private var section: LibrarySection? = .home
    @State private var path: [Route] = []
    @State private var search = ""
    /// Search applied to the lists, trailing typing by a moment so huge lists are not filtered per keystroke.
    @State private var appliedSearch = ""
    @State private var showAddPlaylist = false
    @State private var dropTargeted = false
    @State private var resumeRequest: ResumeRequest?

    struct ResumeRequest: Identifiable {
        let item: PlaylistItem
        let queue: [PlaylistItem]
        let position: Double
        var id: String { item.id }
    }

    var body: some View {
        root
            .preferredColorScheme(.dark)
            .tint(.white)
            .sheet(isPresented: $showAddPlaylist) { AddPlaylistSheet() }
            .onReceive(NotificationCenter.default.publisher(for: .showAddPlaylist)) { _ in showAddPlaylist = true }
            .onChange(of: MacServices.shared.offeredPlaylist, initial: true) { _, url in if url != nil { showAddPlaylist = true } }
            .dropDestination(for: URL.self) { urls, _ in
                urls.contains { MacServices.shared.offerPlaylist($0) }
            } isTargeted: { dropTargeted = $0 }
            .overlay { if dropTargeted { DropHint() } }
            .onChange(of: section) {
                path = []
                search = ""
            }
            .onChange(of: model.selectedSourceID) { path = [] }
            .onAppear {
                MacServices.shared.openWindowAction = openWindow
                if let start = MacSettings.shared.focusStartSection { section = start }
            }
            .onChange(of: MacSettings.shared.focusStartSection) { _, start in if let start { section = start } }
            .onReceive(NotificationCenter.default.publisher(for: .openSeriesDetail)) { note in
                guard let series = note.object as? Series else { return }
                section = .series
                // Changing the section clears the path; push after that has happened.
                DispatchQueue.main.async { path = [.series(series)] }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openGuide)) { _ in section = .guide }
            .onReceive(NotificationCenter.default.publisher(for: .openCategory)) { note in
                guard let target = note.object as? CategoryTarget else { return }
                model.selectCategory(target.name, in: target.section)
                section = target.section
                path = []
                search = ""
            }
            .modifier(ResumeDialog(request: $resumeRequest, start: start))
            #if DEBUG
            .task {
                if let name = ProcessInfo.processInfo.environment["HSP_SECTION"] { section = LibrarySection(rawValue: name) }
                if let category = ProcessInfo.processInfo.environment["HSP_CATEGORY"], let current = section {
                    model.selectCategory(category == "all" ? CategorySelection.all : category, in: current)
                }
                if let query = ProcessInfo.processInfo.environment["HSP_SEARCH"] {
                    try? await Task.sleep(for: .milliseconds(300))
                    search = query
                }
                DebugHooks.run(model: model, player: player, openWindow: openWindow, navigate: { path.append($0) })
            }
            #endif
            .environment(\.play, playAction)
            .environment(\.startPlayback, StartPlaybackAction { item, queue, position in start(item, queue, at: position) })
            .environment(\.navigate, NavigateAction { path.append($0) })
            .environment(\.clearSearch, ClearSearchAction {
                search = ""
                appliedSearch = ""
            })
    }

    @ViewBuilder private var root: some View {
        if model.sources.isEmpty {
            WelcomeView { showAddPlaylist = true }
        } else {
            NavigationSplitView {
                SidebarView(selection: $section, showAddPlaylist: $showAddPlaylist)
                    .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
            } detail: {
                NavigationStack(path: $path) {
                    page.navigationDestination(for: Route.self) { destination($0) }
                }
                .toolbarBackground(.hidden, for: .windowToolbar)
                .environment(\.searchQuery, $search)
                .task(id: search) {
                    if !search.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                    if !Task.isCancelled { appliedSearch = search }
                }
            }
        }
    }

    private var playAction: PlayAction {
        PlayAction { item, queue in
            if let position = model.resumePosition(for: item) {
                resumeRequest = ResumeRequest(item: item, queue: queue, position: position)
            } else {
                start(item, queue, at: nil)
            }
        }
    }

    @ViewBuilder private var page: some View {
        ZStack {
            AppBackground()
            if let library = model.library {
                Group {
                    switch section ?? .home {
                    case .home: HomePage(library: library)
                    case .live: LiveTVPage(library: library, search: appliedSearch)
                    case .guide: GuidePage(library: library, search: appliedSearch)
                    case .movies: MoviesPage(library: library, search: appliedSearch)
                    case .series: SeriesPage(library: library, search: appliedSearch)
                    case .favorites: FavoritesPage(search: appliedSearch)
                    case .history: HistoryPage(search: appliedSearch)
                    }
                }
                .pageEntrance()
                .id(section ?? .home)
            } else {
                LoadingState()
            }
        }
        .navigationTitle((section ?? .home).title)
        // Live TV, Movies and Series search from the field above their content instead.
        .modifier(ToolbarSearch(enabled: !(section ?? .home).hasCategoryBrowser, text: $search, prompt: searchPrompt))
        .toolbar {
            if (section ?? .home).hasCategoryBrowser {
                ToolbarItem(placement: .navigation) { CategoryRailToggle() }
            }
            if let version = MacServices.shared.updates.available {
                ToolbarItem {
                    Button { MacServices.shared.updates.openDownloadPage() } label: {
                        Label("Yeni sürüm: \(version)", systemImage: "arrow.down.circle.fill")
                    }
                    .help("Yeni sürüm: \(version)")
                }
            }
            switch section ?? .home {
            case .live, .guide: ToolbarItem { sortMenu(\.liveSort, ContentSort.liveOptions) }
            case .movies: ToolbarItem { sortMenu(\.movieSort, ContentSort.vodOptions) }
            case .series: ToolbarItem { sortMenu(\.seriesSort, ContentSort.vodOptions) }
            default: ToolbarItem { EmptyView() }
            }
        }
    }

    private func sortMenu(_ keyPath: ReferenceWritableKeyPath<AppModel, ContentSort>, _ options: [ContentSort]) -> some View {
        SortMenu(selection: Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 }), options: options)
    }

    private func destination(_ route: Route) -> some View {
        destinationContent(route)
            .toolbarBackground(.hidden, for: .windowToolbar)
            .modifier(ToolbarSearch(enabled: true, text: $search, prompt: searchPrompt))
            .toolbar {
                switch route {
                case .movieCategory: ToolbarItem { sortMenu(\.movieSort, ContentSort.vodOptions) }
                case .seriesCategory: ToolbarItem { sortMenu(\.seriesSort, ContentSort.vodOptions) }
                default: ToolbarItem { EmptyView() }
                }
            }
    }

    @ViewBuilder private func destinationContent(_ route: Route) -> some View {
        ZStack {
            AppBackground()
            if let library = model.library {
                Group {
                    switch route {
                    case .movie(let item): MovieDetailView(item: item)
                    case .series(let series): SeriesDetailView(series: series)
                    case .movieCategory(let name):
                        PosterGridPage(title: name, items: library.movies.first { $0.name == name }?.items ?? [], search: appliedSearch)
                    case .seriesCategory(let name):
                        SeriesGridPage(title: name, series: library.series.first { $0.name == name }?.series ?? [], search: appliedSearch)
                    }
                }
                .pageEntrance()
            }
        }
    }

    private var searchPrompt: String {
        switch section ?? .home {
        case .live, .guide: String(localized: "Kanal ara")
        case .movies: String(localized: "Film ara")
        case .series: String(localized: "Dizi ara")
        default: String(localized: "Ara")
        }
    }

    private func start(_ item: PlaylistItem, _ queue: [PlaylistItem], at position: Double?) {
        MacServices.shared.multiview.stopAll()
        player.open(item, queue: queue, startAt: position)
        openWindow(id: "player")
    }
}

/// Shown over the window while a file or link is dragged onto it.
private struct DropHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 24)
            .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 24))
            .overlay {
                Label("M3U dosyasını veya adresini buraya bırakın", systemImage: "plus.rectangle.on.folder")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(16)
            .allowsHitTesting(false)
    }
}

private struct ToolbarSearch: ViewModifier {
    let enabled: Bool
    @Binding var text: String
    let prompt: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $text, placement: .toolbar, prompt: prompt)
        } else {
            content
        }
    }
}

struct ResumeDialog: ViewModifier {
    @Binding var request: ContentView.ResumeRequest?
    let start: (PlaylistItem, [PlaylistItem], Double?) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Kaldığınız yerden devam edilsin mi?",
            isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
            presenting: request
        ) { request in
            Button("Devam Et (\(formatTime(request.position)))") { start(request.item, request.queue, request.position) }
            Button("Baştan Başla") { start(request.item, request.queue, nil) }
            Button("Vazgeç", role: .cancel) {}
        }
    }
}

struct LoadingState: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .failed(let message) = model.loadState {
            VStack(spacing: 16) {
                EmptyState(title: String(localized: "Playlist yüklenemedi"), systemImage: "wifi.exclamationmark", message: message)
                Button("Tekrar Dene") { Task { await model.refresh() } }.buttonStyle(PrimaryButtonStyle())
            }
        } else {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Playlist yükleniyor…").foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    let addPlaylist: () -> Void

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 22) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 76))
                    .foregroundStyle(.white)
                Text("HLS Stream Player'a Hoş Geldiniz").font(.system(size: 38, weight: .bold))
                Text("Başlamak için Xtream Codes hesabınızı ya da M3U playlist adresinizi/dosyanızı ekleyin.\nCanlı yayınlar, filmler ve diziler otomatik olarak ayrılır.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                Button(action: addPlaylist) { Label("Playlist Ekle", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Yedekten Yükle…") { BackupActions.restore(model) }
                    .buttonStyle(GlassButtonStyle())
            }
            .padding(40)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Environment actions

/// Starts playback immediately at a given position (detail pages offer their own resume buttons).
struct StartPlaybackAction {
    var handler: @MainActor (PlaylistItem, [PlaylistItem], Double?) -> Void
    @MainActor func callAsFunction(_ item: PlaylistItem, in queue: [PlaylistItem], at position: Double?) { handler(item, queue, position) }
}

struct NavigateAction {
    var handler: @MainActor (Route) -> Void
    @MainActor func callAsFunction(_ route: Route) { handler(route) }
}

extension EnvironmentValues {
    @Entry var startPlayback = StartPlaybackAction { _, _, _ in }
    @Entry var navigate = NavigateAction { _ in }
}
