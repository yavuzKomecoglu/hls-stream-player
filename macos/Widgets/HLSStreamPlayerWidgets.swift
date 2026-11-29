import AppKit
import SwiftUI
import WidgetKit

@main
struct HLSStreamPlayerWidgetBundle: WidgetBundle {
    var body: some Widget {
        ContinueWatchingWidget()
        FavoriteChannelsWidget()
    }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    var date = Date()
    var snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(snapshot: WidgetSnapshot.load() ?? (context.isPreview ? .preview : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads the widgets whenever its data changes; this is just a safety net.
        completion(Timeline(entries: [SnapshotEntry(snapshot: WidgetSnapshot.load())], policy: .after(Date().addingTimeInterval(3600))))
    }
}

extension WidgetSnapshot {
    static var preview: WidgetSnapshot {
        var s = WidgetSnapshot()
        let link = URL(string: "hlsplayer://open")!
        s.continueWatching = [
            .init(title: String(localized: "Film"), subtitle: String(localized: "\("45:12") noktasından devam"), image: nil, progress: 0.4, link: link),
            .init(title: String(localized: "Dizi"), subtitle: String(localized: "S\(2) · B\(5)"), image: nil, progress: 0.7, link: link),
        ]
        s.favoriteChannels = (1...8).map { .init(title: String(localized: "Kanal \($0)"), subtitle: "", image: nil, progress: nil, link: link) }
        return s
    }

    static func image(_ name: String?) -> NSImage? {
        guard let name, let url = folder?.appendingPathComponent(name) else { return nil }
        return NSImage(contentsOf: url)
    }
}

private let background = LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.16), Color(red: 0.03, green: 0.03, blue: 0.06)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)

// MARK: - Continue watching

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "continue-watching", provider: SnapshotProvider()) { entry in
            ContinueWatchingView(entry: entry).containerBackground(background, for: .widget)
        }
        .configurationDisplayName("İzlemeye Devam Et")
        .description("Yarım kalan film ve bölümlere tek tıkla dönün.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct ContinueWatchingView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let items = Array((entry.snapshot?.continueWatching ?? []).prefix(family == .systemLarge ? 4 : 2))
        VStack(alignment: .leading, spacing: 10) {
            Header(title: "İzlemeye Devam Et", icon: "play.circle.fill")
            if items.isEmpty {
                Empty(text: "Yarım kalan bir film veya bölüm yok.")
            } else if family == .systemLarge {
                ForEach(items, id: \.self) { item in
                    Link(destination: item.link) { Row(item: item) }
                }
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 12) {
                    ForEach(items, id: \.self) { item in
                        Link(destination: item.link) { Tile(item: item) }
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }
}

private struct Tile: View {
    let item: WidgetSnapshot.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Artwork(name: item.image, title: item.title)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottom) { ProgressBar(value: item.progress ?? 0).padding(6) }
            Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(item.subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
    }
}

private struct Row: View {
    let item: WidgetSnapshot.Entry

    var body: some View {
        HStack(spacing: 12) {
            Artwork(name: item.image, title: item.title)
                .frame(width: 92, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(item.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                ProgressBar(value: item.progress ?? 0)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
        }
    }
}

// MARK: - Favorite channels

struct FavoriteChannelsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "favorite-channels", provider: SnapshotProvider()) { entry in
            FavoriteChannelsView(entry: entry).containerBackground(background, for: .widget)
        }
        .configurationDisplayName("Favori Kanallar")
        .description("Favori ve son izlediğiniz kanallar; tıklayınca hemen açılır.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct FavoriteChannelsView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let limit = family == .systemSmall ? 4 : 8
        let channels = Array((entry.snapshot?.favoriteChannels ?? []).prefix(limit))
        let columns = family == .systemSmall ? 2 : 4
        VStack(alignment: .leading, spacing: 8) {
            Header(title: family == .systemSmall ? "Kanallar" : "Favori Kanallar", icon: "star.fill")
            if channels.isEmpty {
                Empty(text: "Kanalları favorilere ekleyin.")
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(channels, id: \.self) { channel in
                        Link(destination: channel.link) {
                            VStack(spacing: 4) {
                                ChannelLogo(name: channel.image, title: channel.title)
                                    .frame(height: family == .systemLarge ? 64 : 40)
                                if family != .systemSmall {
                                    Text(channel.title).font(.system(size: 9.5, weight: .medium)).lineLimit(1).foregroundStyle(.white.opacity(0.75))
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Pieces

private struct Header: View {
    let title: LocalizedStringKey
    let icon: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
            Text(title).font(.system(size: 12, weight: .bold))
            Spacer()
            Text("HLS Stream Player").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
        }
    }
}

private struct Empty: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 3)
    }
}

private struct Artwork: View {
    let name: String?
    let title: String

    var body: some View {
        if let image = WidgetSnapshot.image(name) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Placeholder(title: title)
        }
    }
}

private struct ChannelLogo: View {
    let name: String?
    let title: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08))
            if let image = WidgetSnapshot.image(name) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).padding(6)
            } else {
                Text(String(title.prefix(2)).uppercased()).font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

/// Same title-derived gradient as the app's empty artwork.
private struct Placeholder: View {
    let title: String

    var body: some View {
        var h: UInt32 = 5381
        for unit in title.utf16 { h = (h &* 33) &+ UInt32(unit) }
        let hue = Double(h % 360)
        return LinearGradient(colors: [Color(hue: hue / 360, saturation: 0.59, brightness: 0.48),
                                       Color(hue: (hue + 50).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.67, brightness: 0.225)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "photo").foregroundStyle(.white.opacity(0.3)))
    }
}
