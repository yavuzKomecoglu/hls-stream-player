import StreamCore
import SwiftUI

// MARK: - Movie

struct MovieDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.startPlayback) private var startPlayback
    let item: PlaylistItem
    @State private var info: MovieInfo?

    var body: some View {
        ScrollView {
            ZStack(alignment: .bottomLeading) {
                ArtworkBackdrop(backdrop: info?.backdrop, poster: info?.poster ?? item.logo)
                    .frame(height: 620)
                    .clipped()

                HStack(alignment: .bottom, spacing: 32) {
                    CachedImage(url: info?.poster ?? item.logo, adaptive: true) { EmptyArtwork(title: item.name) }
                    .frame(width: 220, height: 330)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                    .shadow(color: .black.opacity(0.6), radius: 30, y: 16)

                    VStack(alignment: .leading, spacing: 14) {
                        Text(item.group.uppercased()).font(.system(size: 12, weight: .heavy)).tracking(1.2).foregroundStyle(Theme.secondaryText)
                        Text(item.name).font(.system(size: 46, weight: .bold)).foregroundStyle(.white).lineLimit(3)
                        MetaLine(parts: [info?.year, info?.durationText, info?.genre, rating, item.url.pathExtension.uppercased()])
                        if let plot = info?.plot, !plot.isEmpty {
                            Text(plot).font(.system(size: 15)).foregroundStyle(.white.opacity(0.82)).lineSpacing(3).lineLimit(6)
                                .frame(maxWidth: 640, alignment: .leading)
                        }
                        actions.padding(.top, 6)
                        credits
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 40)
            }
        }
        .underTransparentToolbar()
        .navigationTitle(item.name)
        .task(id: item.id) { info = await model.movieInfo(for: item) }
    }

    private var rating: String? {
        guard let r = info?.rating, !r.isEmpty, r != "0" else { return nil }
        return "★ \(r)"
    }

    private var actions: some View {
        HStack(spacing: 12) {
            if let position = model.resumePosition(for: item) {
                Button { startPlayback(item, in: [item], at: position) } label: {
                    Label("Devam Et · \(formatTime(position))", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button { startPlayback(item, in: [item], at: nil) } label: {
                    Label("Baştan Başla", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(GlassButtonStyle())
            } else {
                Button { startPlayback(item, in: [item], at: nil) } label: { Label("Oynat", systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            FavoriteCircleButton(isOn: model.isFavorite(item)) { model.toggleFavorite(item) }
        }
    }

    @ViewBuilder private var credits: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let director = info?.director, !director.isEmpty { Credit(label: String(localized: "Yönetmen"), value: director) }
            if let cast = info?.cast, !cast.isEmpty { Credit(label: String(localized: "Oyuncular"), value: cast) }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }
}

struct MetaLine: View {
    let parts: [String?]

    var body: some View {
        let text = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        if !text.isEmpty {
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondaryText)
        }
    }
}

struct Credit: View {
    let label: String
    let value: String

    var body: some View {
        (Text(label + "  ").foregroundStyle(Theme.tertiaryText) + Text(value).foregroundStyle(Theme.secondaryText))
            .font(.system(size: 13))
            .lineLimit(2)
    }
}

struct FavoriteCircleButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star").foregroundStyle(isOn ? .yellow : .white)
        }
        .buttonStyle(GlassButtonStyle(circle: true))
        .help(isOn ? "Favorilerden çıkar" : "Favorilere ekle")
    }
}

// MARK: - Series

/// Fetches episodes first for Xtream series (they are not part of the series list).
struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    let series: Series
    @State private var loaded: Series?
    @State private var error: String?

    var body: some View {
        Group {
            if let loaded {
                SeriesEpisodesView(series: loaded)
            } else if let error {
                VStack(spacing: 16) {
                    EmptyState(title: String(localized: "Bölümler yüklenemedi"), systemImage: "exclamationmark.triangle", message: error)
                    Button("Tekrar Dene") { Task { await load() } }.buttonStyle(PrimaryButtonStyle())
                }
            } else {
                ZStack {
                    ArtworkBackdrop(backdrop: series.backdrop, poster: series.logo).ignoresSafeArea()
                    ProgressView().controlSize(.large)
                }
            }
        }
        .navigationTitle(series.name)
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            loaded = try await model.loadEpisodes(for: series)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SeriesEpisodesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.startPlayback) private var startPlayback
    let series: Series
    @State private var seasonNumber: Int?

    private var season: Season? {
        series.seasons.first { $0.number == seasonNumber } ?? series.seasons.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                if series.seasons.count > 1 { seasonPicker }
                if let season {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 330), spacing: 24)], spacing: 30) {
                        ForEach(season.episodes) { episode in
                            Button { play(episode, in: season) } label: { EpisodeCard(episode: episode, series: series) }
                                .buttonStyle(.plain)
                                .contextMenu { ItemContextMenu(item: episode, queue: season.episodes[...]) }
                        }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                } else {
                    EmptyState(title: String(localized: "Bölüm bulunamadı"), systemImage: "tv")
                }
            }
            .padding(.bottom, 50)
        }
        .underTransparentToolbar()
        .onAppear { if seasonNumber == nil { seasonNumber = nextEpisode?.season ?? series.seasons.first?.number } }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            ArtworkBackdrop(backdrop: series.backdrop, poster: series.logo)
                .frame(height: 560)
                .clipped()
            HStack(alignment: .bottom, spacing: 32) {
                if series.backdrop == nil {
                    CachedImage(url: series.logo, adaptive: true) { EmptyArtwork(title: series.name) }
                        .frame(width: 200, height: 300)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                        .shadow(color: .black.opacity(0.6), radius: 30, y: 16)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(series.group.uppercased()).font(.system(size: 12, weight: .heavy)).tracking(1.2).foregroundStyle(Theme.secondaryText)
                    Text(series.name).font(.system(size: 46, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                    MetaLine(parts: [series.year, series.genre, String(localized: "\(series.seasons.count) sezon"), String(localized: "\(series.episodeCount) bölüm"),
                                     series.rating.flatMap { $0.isEmpty || $0 == "0" ? nil : "★ \($0)" }])
                    if let plot = series.plot, !plot.isEmpty {
                        Text(plot).font(.system(size: 15)).foregroundStyle(.white.opacity(0.82)).lineSpacing(3).lineLimit(5)
                            .frame(maxWidth: 640, alignment: .leading)
                    }
                    HStack(spacing: 12) {
                        if let next = nextEpisode {
                            Button {
                                if let season = series.seasons.first(where: { $0.episodes.contains(next) }) { play(next, in: season) }
                            } label: {
                                Label(hasProgress ? String(localized: "Devam Et · \(episodeLabel(next))") : String(localized: "İzlemeye Başla"), systemImage: "play.fill")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        FavoriteCircleButton(isOn: model.isFavorite(series)) { model.toggleFavorite(series) }
                    }
                    .padding(.top, 6)
                    if let cast = series.cast, !cast.isEmpty { Credit(label: String(localized: "Oyuncular"), value: cast).frame(maxWidth: 640, alignment: .leading) }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 30)
        }
    }

    private var seasonPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(series.seasons) { season in
                    let selected = season.number == (seasonNumber ?? series.seasons.first?.number)
                    Button { seasonNumber = season.number } label: {
                        Text("Sezon \(season.number)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(selected ? .black : .white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(selected ? .white : .white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
        }
    }

    /// The most recently watched episode of this show (to resume), or the first episode.
    private var nextEpisode: PlaylistItem? {
        let episodes = series.allEpisodes
        if let last = model.userState.history.first(where: { entry in episodes.contains { $0.stateKey == entry.item.stateKey } }) {
            return episodes.first { $0.stateKey == last.item.stateKey }
        }
        return episodes.first
    }

    private var hasProgress: Bool {
        let keys = Set(series.allEpisodes.map(\.stateKey))
        return model.userState.history.contains { keys.contains($0.item.stateKey) }
    }

    private func play(_ episode: PlaylistItem, in season: Season) {
        startPlayback(episode, in: season.episodes, at: model.resumePosition(for: episode))
    }
}

struct EpisodeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    let episode: PlaylistItem
    let series: Series
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(Theme.surface).overlay {
                    CachedImage(url: episode.logo ?? series.backdrop ?? series.logo, adaptive: true) {
                        EmptyArtwork(title: series.name, showsTitle: false)
                    }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                if hovering {
                    Image(systemName: "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 52, height: 52)
                        .background(.white, in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let position = model.resumePosition(for: episode) {
                    ProgressStrip(progress: episode.duration > 0 ? position / Double(episode.duration) : 0.35).padding(10)
                }
                if player.current?.id == episode.id { LiveBadge(text: String(localized: "OYNATILIYOR")).padding(10).frame(maxHeight: .infinity, alignment: .top) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .modifier(HoverLift(hovering: $hovering))

            VStack(alignment: .leading, spacing: 3) {
                Text(episode.episode.map { String(localized: "BÖLÜM \($0)") } ?? String(localized: "BÖLÜM"))
                    .font(.system(size: 11, weight: .heavy)).tracking(0.8).foregroundStyle(Theme.tertiaryText)
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if episode.duration > 0 {
                    Text("\(episode.duration / 60) dk").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                }
            }
            .offset(y: hovering ? 6 : 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    /// Strip the repeated show name / "S01E02" prefix providers put in episode titles.
    private var title: String {
        let separators = CharacterSet(charactersIn: " -–|:.").union(.whitespaces)
        var name = episode.name
        if name.hasPrefix(series.name) { name = String(name.dropFirst(series.name.count)) }
        name = name.trimmingCharacters(in: separators)
        if let marker = name.range(of: #"^S\d{1,3}\s*E\d{1,4}"#, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(marker)
        }
        name = name.trimmingCharacters(in: separators)
        return name.isEmpty ? String(localized: "Bölüm \(episode.episode ?? 0)") : name
    }
}
