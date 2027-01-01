import StreamCore
import SwiftUI

// MARK: - Card buttons

struct MovieButton: View {
    @Environment(AppModel.self) private var model
    let item: PlaylistItem

    var body: some View {
        NavigationLink(value: Route.movie(item)) {
            PosterCard(title: item.name, imageURL: item.logo, progress: model.progressBar(for: item), isFavorite: model.isFavorite(item))
        }
        .buttonStyle(.plain)
        .contextMenu { ItemContextMenu(item: item, queue: [item][...]) }
    }
}

struct SeriesButton: View {
    @Environment(AppModel.self) private var model
    let series: Series

    var body: some View {
        NavigationLink(value: Route.series(series)) {
            let progress = model.seriesProgress(for: series)
            PosterCard(title: series.name, imageURL: series.logo, subtitle: subtitle,
                       progress: progress.map { $0.fraction ?? 0.3 }, badge: progress?.episode.episodeCode,
                       isFavorite: model.isFavorite(series), placeholderIcon: "tv")
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.isFavorite(series) ? "Favorilerden Çıkar" : "Favorilere Ekle") { model.toggleFavorite(series) }
        }
    }

    private var subtitle: String? {
        if !series.needsEpisodes { return String(localized: "\(series.seasons.count) sezon") + " · " + String(localized: "\(series.episodeCount) bölüm") }
        return [series.year, series.rating.flatMap { $0 == "0" || $0.isEmpty ? nil : "★ \($0)" }].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }
}

struct ChannelButton: View {
    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    @Environment(\.play) private var play
    let item: PlaylistItem
    let queue: ArraySlice<PlaylistItem>
    @State private var epg: EPGNowNext?

    var body: some View {
        Button { play(item, in: Array(queue)) } label: {
            ChannelCard(item: item, isPlaying: player.current?.id == item.id, isFavorite: model.isFavorite(item),
                        programme: epg?.now, hasGuide: model.guide.isAvailable)
        }
        .buttonStyle(.plain)
        .nowNext(of: item, model: model, $epg)
        .contextMenu { ItemContextMenu(item: item, queue: queue) }
    }
}

extension View {
    /// Keeps `value` at the channel's current and next programme while the view is on screen.
    func nowNext(of item: PlaylistItem, model: AppModel, _ value: Binding<EPGNowNext?>) -> some View {
        task(id: "\(item.id)|\(model.guide.revision)") {
            guard item.type == .live, model.guide.isAvailable else { return }
            while !Task.isCancelled {
                let info = await model.nowNext(for: item)
                if Task.isCancelled { return }
                value.wrappedValue = info
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

struct ItemContextMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.play) private var play
    let item: PlaylistItem
    let queue: ArraySlice<PlaylistItem>

    var body: some View {
        Button("Oynat") { play(item, in: Array(queue)) }
        Button(model.isFavorite(item) ? "Favorilerden Çıkar" : "Favorilere Ekle") { model.toggleFavorite(item) }
        if item.type == .live {
            Button("Çoklu İzlemeye Ekle") {
                MacServices.shared.multiview.add(item)
                MacServices.shared.showMultiview()
            }
        }
        Divider()
        Button("Yayın Adresini Kopyala") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
        }
    }
}

// MARK: - Home

struct HomePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.navigate) private var navigate
    @Environment(\.startPlayback) private var startPlayback
    let library: MediaLibrary

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                hero

                if !model.continueWatching.isEmpty {
                    Shelf(title: String(localized: "İzlemeye Devam Et"), items: model.continueWatching, itemWidth: 168) { item in
                        Button { resume(item) } label: {
                            PosterCard(title: item.seriesName ?? item.name, imageURL: item.logo,
                                       subtitle: item.type == .series ? episodeLabel(item) : remaining(item),
                                       progress: model.progressBar(for: item), placeholderIcon: item.type == .series ? "tv" : "film")
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !model.recentChannels.isEmpty {
                    Shelf(title: String(localized: "Son İzlenen Kanallar"), items: model.recentChannels, itemWidth: 230) { item in
                        ChannelButton(item: item, queue: model.recentChannels[...])
                    }
                }
                let favoriteChannels = model.favorites(of: .live)
                if !favoriteChannels.isEmpty {
                    Shelf(title: String(localized: "Favori Kanallar"), items: favoriteChannels, itemWidth: 230) { item in
                        ChannelButton(item: item, queue: favoriteChannels[...])
                    }
                }

                // Interleave the provider's first categories (usually "Top", "New" lists) for variety.
                ForEach(Array(featuredRows.enumerated()), id: \.offset) { _, row in
                    switch row {
                    case .movies(let category):
                        Shelf(title: category.name, items: Array(category.items.prefix(20)), seeAll: { navigate(.movieCategory(category.name)) }) {
                            MovieButton(item: $0)
                        }
                    case .series(let category):
                        Shelf(title: category.name, items: Array(category.series.prefix(20)), seeAll: { navigate(.seriesCategory(category.name)) }) {
                            SeriesButton(series: $0)
                        }
                    case .live(let category):
                        Shelf(title: category.name, items: Array(category.items.prefix(20)), itemWidth: 230) {
                            ChannelButton(item: $0, queue: category.items)
                        }
                    }
                }
            }
            .padding(.bottom, 50)
        }
        .scrollContentBackground(.hidden)
        .underTransparentToolbar()
    }

    private enum Row {
        case movies(StreamCore.Category), series(SeriesCategory), live(StreamCore.Category)
    }

    private var featuredRows: [Row] {
        var rows: [Row] = []
        let movies = library.movies.prefix(3), series = library.series.prefix(3)
        for i in 0..<max(movies.count, series.count) {
            if i < movies.count { rows.append(.movies(movies[movies.startIndex + i])) }
            if i < series.count { rows.append(.series(series[series.startIndex + i])) }
            if i == 0, let live = library.live.first { rows.append(.live(live)) }
        }
        if rows.isEmpty, let live = library.live.first { rows.append(.live(live)) }
        return rows
    }

    @ViewBuilder private var hero: some View {
        if let show = library.series.first?.series.first(where: { $0.backdrop != nil }) ?? library.allSeries.first {
            HeroBanner(title: show.name, eyebrow: String(localized: "ÖNE ÇIKAN DİZİ"), meta: [show.year, show.genre, show.rating.map { "★ \($0)" }],
                       plot: show.plot, backdrop: show.backdrop, poster: show.logo,
                       primaryTitle: String(localized: "Bölümleri Gör"), primaryIcon: "play.fill") {
                navigate(.series(show))
            }
        } else if let movie = library.allMovies.first {
            HeroBanner(title: movie.name, eyebrow: String(localized: "ÖNE ÇIKAN FİLM"), meta: [], plot: nil, backdrop: nil, poster: movie.logo,
                       primaryTitle: String(localized: "Detaylar"), primaryIcon: "info.circle") {
                navigate(.movie(movie))
            }
        } else if let channel = library.allLive.first {
            HeroBanner(title: String(localized: "Canlı TV"), eyebrow: String(localized: "\(library.allLive.count) KANAL"), meta: [], plot: String(localized: "Kanalları kategorilere göre keşfedin."),
                       backdrop: nil, poster: channel.logo, primaryTitle: String(localized: "İzle"), primaryIcon: "play.fill") {
                startPlayback(channel, in: Array(library.allLive.prefix(500)), at: nil)
            }
        }
    }

    private func resume(_ item: PlaylistItem) {
        let queue = model.season(containing: item)?.episodes ?? [item]
        startPlayback(item, in: queue, at: model.resumePosition(for: item))
    }

    private func remaining(_ item: PlaylistItem) -> String? {
        model.resumePosition(for: item).map { String(localized: "\(formatTime($0)) kaldığınız yer") }
    }
}

/// Large artwork banner at the top of pages, as on Apple TV.
struct HeroBanner: View {
    let title: String
    var eyebrow: String?
    var meta: [String?]
    var plot: String?
    var backdrop: URL?
    var poster: URL?
    var primaryTitle: String
    var primaryIcon: String
    var primary: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ArtworkBackdrop(backdrop: backdrop, poster: poster)
                .frame(height: 480)
                .clipped()

            HStack(alignment: .bottom, spacing: 28) {
                if backdrop == nil, let poster {
                    CachedImage(url: poster, adaptive: true) { EmptyArtwork(title: title) }
                        .background(Theme.surface)
                        .frame(width: 170, height: 255)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                        .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
                }
                VStack(alignment: .leading, spacing: 12) {
                    if let eyebrow {
                        Text(eyebrow).font(.system(size: 12, weight: .heavy)).tracking(1.2).foregroundStyle(Theme.secondaryText)
                    }
                    Text(title)
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.5), radius: 10)
                    let metaText = meta.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
                    if !metaText.isEmpty {
                        Text(metaText).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    }
                    if let plot, !plot.isEmpty {
                        Text(plot).font(.system(size: 14)).foregroundStyle(.white.opacity(0.8)).lineLimit(3).frame(maxWidth: 560, alignment: .leading)
                    }
                    Button(action: primary) { Label(primaryTitle, systemImage: primaryIcon) }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 36)
        }
    }
}

/// Backdrop artwork faded into the page; a blurred poster stands in when there is no wide image.
struct ArtworkBackdrop: View {
    var backdrop: URL?
    var poster: URL?

    var body: some View {
        ZStack {
            // Artwork in an overlay: a very wide or tall image must not grow the backdrop past its frame.
            Theme.background.overlay {
                if let backdrop {
                    CachedImage(url: backdrop, contentMode: .fill, maxPixelSize: 2880) { Color.clear }
                } else if let poster {
                    CachedImage(url: poster, contentMode: .fill) { Color.clear }
                        .blur(radius: 50)
                        .scaleEffect(1.3)
                        .opacity(0.7)
                }
            }
            .clipped()
            LinearGradient(colors: [.clear, Theme.background.opacity(0.6), Theme.background], startPoint: .center, endPoint: .bottom)
            LinearGradient(colors: [Theme.background.opacity(0.85), .clear], startPoint: .leading, endPoint: .center)
            LinearGradient(colors: [Theme.background.opacity(0.5), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.25))
        }
    }
}

// MARK: - Live TV

struct LiveTVPage: View {
    @Environment(AppModel.self) private var model
    let library: MediaLibrary
    let search: String

    var body: some View {
        CategoryBrowser(section: .live, total: library.allLive.count) { selection in
            if selection == CategorySelection.all && search.isEmpty {
                shelves
            } else {
                channelGrid(selection)
            }
        }
    }

    /// "Tümü": every category as a row, as on the other pages.
    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                PageHeader(title: String(localized: "Canlı TV"), subtitle: String(localized: "\(library.allLive.count) kanal") + " · " + String(localized: "\(library.live.count) kategori"))
                    .padding(.top, 18)
                ForEach(library.live) { category in
                    let items = model.liveSort == .provider ? category.items : category.items.sorted(by: model.liveSort)[...]
                    Shelf(title: category.name, items: Array(items.prefix(20)), itemWidth: 230,
                          seeAll: { model.selectCategory(category.name, in: .live) }) {
                        ChannelButton(item: $0, queue: items)
                    }
                }
            }
            .padding(.bottom, 50)
        }
    }

    private func items(_ selection: String) -> ArraySlice<PlaylistItem> {
        let inCategory = CategorySelection.isCategory(selection) && (search.isEmpty || !model.searchAllCategories)
        var base = inCategory ? library.live.first { $0.name == selection }?.items ?? [] : library.allLive[...]
        if !search.isEmpty {
            let query = SearchText.fold(search.trimmingCharacters(in: .whitespaces))
            base = base.filter { SearchText.matches($0.searchKey, query) }[...]
        }
        return model.liveSort == .provider ? base : base.sorted(by: model.liveSort)[...]
    }

    private func channelGrid(_ selection: String) -> some View {
        let items = items(selection)
        let title = !search.isEmpty ? "“\(search)”" : CategorySelection.isCategory(selection) ? selection : String(localized: "Canlı TV")
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: title, subtitle: String(localized: "\(items.count) kanal")).padding(.top, 18)
                if !search.isEmpty {
                    CategorySearchAccessory(section: .live, search: search, selection: selection)
                }
                if items.isEmpty {
                    EmptyState(title: String(localized: "Kanal bulunamadı"), systemImage: "tv.slash")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 24)], spacing: 30) {
                        ForEach(items) { ChannelButton(item: $0, queue: items) }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                }
            }
            .padding(.bottom, 40)
        }
    }
}

// MARK: - Movies & Series

struct MoviesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.navigate) private var navigate
    let library: MediaLibrary
    let search: String

    var body: some View {
        if library.allMovies.isEmpty {
            EmptyState(title: String(localized: "Film yok"), systemImage: "film", message: String(localized: "Bu playlist'te film bulunmuyor."))
        } else {
            CategoryBrowser(section: .movies, total: library.allMovies.count) { selection in
                if !search.isEmpty {
                    let inCategory = CategorySelection.isCategory(selection) && !model.searchAllCategories
                    PosterGridPage(title: "“\(search)”", items: inCategory ? items(of: selection) : library.allMovies[...], search: search) {
                        CategorySearchAccessory(section: .movies, search: search, selection: selection)
                    }
                } else if selection == CategorySelection.featured {
                    featured
                } else if selection == CategorySelection.all {
                    shelves
                } else {
                    PosterGridPage(title: selection, items: items(of: selection), search: "")
                }
            }
        }
    }

    private func items(of category: String) -> ArraySlice<PlaylistItem> {
        library.movies.first { $0.name == category }?.items ?? []
    }

    /// "Tümü": every category as a row, as the page used to be.
    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                PageHeader(title: String(localized: "Tüm Filmler"), subtitle: String(localized: "\(library.allMovies.count) film") + " · " + String(localized: "\(library.movies.count) kategori"))
                    .padding(.top, 18)
                ForEach(library.movies) { category in
                    Shelf(title: category.name, items: Array(category.items.sorted(by: model.movieSort).prefix(20)),
                          seeAll: { model.selectCategory(category.name, in: .movies) }) {
                        MovieButton(item: $0)
                    }
                }
            }
            .padding(.bottom, 50)
        }
    }

    private var featured: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let movie = library.allMovies.first {
                    HeroBanner(title: movie.name, eyebrow: library.movies.first?.name.uppercased(), meta: [], plot: nil,
                               backdrop: nil, poster: movie.logo, primaryTitle: String(localized: "Detaylar"), primaryIcon: "info.circle") {
                        navigate(.movie(movie))
                    }
                }
                ForEach(model.featuredCategoryNames(.movies), id: \.self) { name in
                    Shelf(title: name, items: Array(items(of: name).sorted(by: model.movieSort).prefix(20)),
                          seeAll: { model.selectCategory(name, in: .movies) }) {
                        MovieButton(item: $0)
                    }
                }
                AllCategoriesHint(section: .movies)
            }
            .padding(.bottom, 50)
        }
        .underTransparentToolbar()
    }
}

struct SeriesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.navigate) private var navigate
    let library: MediaLibrary
    let search: String

    var body: some View {
        if library.allSeries.isEmpty {
            EmptyState(title: String(localized: "Dizi yok"), systemImage: "tv", message: String(localized: "Bu playlist'te dizi bulunmuyor."))
        } else {
            CategoryBrowser(section: .series, total: library.allSeries.count) { selection in
                if !search.isEmpty {
                    let inCategory = CategorySelection.isCategory(selection) && !model.searchAllCategories
                    SeriesGridPage(title: "“\(search)”", series: inCategory ? series(of: selection) : library.allSeries, search: search) {
                        CategorySearchAccessory(section: .series, search: search, selection: selection)
                    }
                } else if selection == CategorySelection.featured {
                    featured
                } else if selection == CategorySelection.all {
                    shelves
                } else {
                    SeriesGridPage(title: selection, series: series(of: selection), search: "")
                }
            }
        }
    }

    private func series(of category: String) -> [Series] {
        library.series.first { $0.name == category }?.series ?? []
    }

    /// "Tümü": every category as a row, as the page used to be.
    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                PageHeader(title: String(localized: "Tüm Diziler"), subtitle: String(localized: "\(library.allSeries.count) dizi") + " · " + String(localized: "\(library.series.count) kategori"))
                    .padding(.top, 18)
                ForEach(library.series) { category in
                    Shelf(title: category.name, items: Array(category.series.sorted(by: model.seriesSort).prefix(20)),
                          seeAll: { model.selectCategory(category.name, in: .series) }) {
                        SeriesButton(series: $0)
                    }
                }
            }
            .padding(.bottom, 50)
        }
    }

    private var featured: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let show = library.series.first?.series.first(where: { $0.backdrop != nil }) ?? library.allSeries.first {
                    HeroBanner(title: show.name, eyebrow: library.series.first?.name.uppercased(),
                               meta: [show.year, show.genre, show.rating.map { "★ \($0)" }], plot: show.plot,
                               backdrop: show.backdrop, poster: show.logo, primaryTitle: String(localized: "Bölümleri Gör"), primaryIcon: "play.fill") {
                        navigate(.series(show))
                    }
                }
                ForEach(model.featuredCategoryNames(.series), id: \.self) { name in
                    Shelf(title: name, items: Array(series(of: name).sorted(by: model.seriesSort).prefix(20)),
                          seeAll: { model.selectCategory(name, in: .series) }) {
                        SeriesButton(series: $0)
                    }
                }
                AllCategoriesHint(section: .series)
            }
            .padding(.bottom, 50)
        }
        .underTransparentToolbar()
    }
}

/// End of the featured shelves: points to the rest of the categories instead of listing hundreds of rows.
private struct AllCategoriesHint: View {
    @Environment(AppModel.self) private var model
    @AppStorage("categoryRail.visible") private var railVisible = true
    let section: LibrarySection

    var body: some View {
        let total = model.categoryIndex(section).byName.count
        let shown = model.featuredCategoryNames(section).count
        if total > shown {
            HStack(spacing: 12) {
                Text("\(total - shown) kategori daha var.")
                    .foregroundStyle(Theme.secondaryText)
                Button("Kategori Ara") {
                    railVisible = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        NotificationCenter.default.post(name: .focusCategorySearch, object: nil)
                    }
                }
                .buttonStyle(GlassButtonStyle())
            }
            .font(.system(size: 14))
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 6)
        }
    }
}

private let posterColumns = [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 24)]

struct PosterGridPage<Accessory: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let items: ArraySlice<PlaylistItem>
    let search: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        let query = SearchText.fold(search.trimmingCharacters(in: .whitespaces))
        let filtered = search.isEmpty ? items : items.filter { SearchText.matches($0.searchKey, query) }[...]
        let visible = model.movieSort == .provider ? filtered : filtered.sorted(by: model.movieSort)[...]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: title, subtitle: String(localized: "\(visible.count) film")).padding(.top, 18)
                accessory()
                if visible.isEmpty {
                    EmptyState(title: String(localized: "Sonuç yok"), systemImage: "magnifyingglass")
                } else {
                    LazyVGrid(columns: posterColumns, spacing: 34) {
                        ForEach(visible) { MovieButton(item: $0) }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                }
            }
            .padding(.bottom, 40)
        }
    }
}

struct SeriesGridPage<Accessory: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let series: [Series]
    let search: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        let query = SearchText.fold(search.trimmingCharacters(in: .whitespaces))
        let filtered = search.isEmpty ? series : series.filter { SearchText.matches($0.searchKey, query) }
        let visible = filtered.sorted(by: model.seriesSort)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: title, subtitle: String(localized: "\(visible.count) dizi")).padding(.top, 18)
                accessory()
                if visible.isEmpty {
                    EmptyState(title: String(localized: "Sonuç yok"), systemImage: "magnifyingglass")
                } else {
                    LazyVGrid(columns: posterColumns, spacing: 34) {
                        ForEach(visible) { SeriesButton(series: $0) }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                }
            }
            .padding(.bottom, 40)
        }
    }
}

extension PosterGridPage where Accessory == EmptyView {
    init(title: String, items: ArraySlice<PlaylistItem>, search: String) {
        self.init(title: title, items: items, search: search) { EmptyView() }
    }
}

extension SeriesGridPage where Accessory == EmptyView {
    init(title: String, series: [Series], search: String) {
        self.init(title: title, series: series, search: search) { EmptyView() }
    }
}

// MARK: - Favorites & history

struct FavoritesPage: View {
    @Environment(AppModel.self) private var model
    let search: String

    var body: some View {
        let query = SearchText.fold(search)
        let channels = model.favorites(of: .live).filter { SearchText.matches($0.searchKey, query) }
        let movies = model.favorites(of: .movie).filter { SearchText.matches($0.searchKey, query) }
        let shows = model.favoriteSeries.filter { SearchText.matches($0.searchKey, query) }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(title: String(localized: "Favoriler")).padding(.top, 18)
                if channels.isEmpty && movies.isEmpty && shows.isEmpty {
                    EmptyState(title: String(localized: "Henüz favori yok"), systemImage: "star",
                               message: String(localized: "Kanal, film ve dizileri sağ tıklayıp ya da detay sayfasındaki yıldızla favorilere ekleyin."))
                }
                if !channels.isEmpty {
                    Shelf(title: String(localized: "Kanallar"), items: channels, itemWidth: 230) { ChannelButton(item: $0, queue: channels[...]) }
                }
                if !movies.isEmpty {
                    Shelf(title: String(localized: "Filmler"), items: movies) { MovieButton(item: $0) }
                }
                if !shows.isEmpty {
                    Shelf(title: String(localized: "Diziler"), items: shows) { SeriesButton(series: $0) }
                }
            }
            .padding(.bottom, 40)
        }
    }
}

struct HistoryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.startPlayback) private var startPlayback
    let search: String

    var body: some View {
        let query = SearchText.fold(search)
        let items = model.userState.history.map(\.item).filter { SearchText.matches($0.searchKey, query) }
        let channels = items.filter { $0.type == .live }
        let vod = items.filter { $0.type != .live }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    PageHeader(title: String(localized: "Son İzlenenler"))
                    if !items.isEmpty {
                        Button("Geçmişi Temizle") { model.clearHistory() }
                            .buttonStyle(GlassButtonStyle())
                            .padding(.trailing, Theme.pagePadding)
                    }
                }
                .padding(.top, 18)
                if items.isEmpty { EmptyState(title: String(localized: "Henüz bir şey izlenmedi"), systemImage: "clock") }
                if !channels.isEmpty {
                    Shelf(title: String(localized: "Kanallar"), items: channels, itemWidth: 230) { ChannelButton(item: $0, queue: channels[...]) }
                }
                if !vod.isEmpty {
                    Shelf(title: String(localized: "Filmler ve Bölümler"), items: vod) { item in
                        Button {
                            startPlayback(item, in: model.season(containing: item)?.episodes ?? [item], at: model.resumePosition(for: item))
                        } label: {
                            PosterCard(title: item.seriesName ?? item.name, imageURL: item.logo,
                                       subtitle: item.type == .series ? episodeLabel(item) : nil,
                                       progress: model.progressBar(for: item),
                                       placeholderIcon: item.type == .series ? "tv" : "film")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.bottom, 40)
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
