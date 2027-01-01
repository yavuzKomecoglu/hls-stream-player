import StreamCore
import SwiftUI

/// Visual language modelled on the Apple TV app: near-black canvas, large bold type, artwork-first
/// cards that lift on hover, white capsule primary buttons and translucent glass controls.
enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.045)
    static let surface = Color.white.opacity(0.07)
    static let surfaceRaised = Color.white.opacity(0.12)
    static let stroke = Color.white.opacity(0.08)
    static let secondaryText = Color.white.opacity(0.62)
    static let tertiaryText = Color.white.opacity(0.4)
    static let accent = Color(red: 0.98, green: 0.24, blue: 0.27)
    static let cardRadius: CGFloat = 12
    static let pagePadding: CGFloat = 40
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            // A faint glow at the top gives the canvas depth without competing with artwork.
            RadialGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.26).opacity(0.45), .clear],
                           center: .top, startRadius: 0, endRadius: 900)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Buttons

/// White capsule ("Oynat") button.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .background(Capsule().fill(.white))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
    }
}

/// Translucent glass capsule for secondary actions.
struct GlassButtonStyle: ButtonStyle {
    var circle = false

    func makeBody(configuration: Configuration) -> some View {
        GlassLabel(configuration: configuration, circle: circle)
    }

    private struct GlassLabel: View {
        let configuration: Configuration
        let circle: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, circle ? 0 : 20)
                .padding(.vertical, circle ? 0 : 11)
                .frame(width: circle ? 42 : nil, height: circle ? 42 : nil)
                .background {
                    if circle { Circle().fill(.white.opacity(hovering ? 0.24 : 0.14)) } else { Capsule().fill(.white.opacity(hovering ? 0.24 : 0.14)) }
                }
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(Capsule())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }
}

/// Icon button used on the player's glass panel.
struct PlayerIconButtonStyle: ButtonStyle {
    var size: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, size: size)
    }

    private struct Label: View {
        let configuration: Configuration
        let size: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.3))
                .frame(width: size * 2.2, height: size * 2.2)
                .background(Circle().fill(.white.opacity(hovering && isEnabled ? 0.16 : 0)))
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .contentShape(Circle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}

// MARK: - Hover lift

/// Apple TV–style focus: the card grows, casts a deeper shadow and gains a bright rim.
struct HoverLift: ViewModifier {
    var radius: CGFloat = Theme.cardRadius
    @Binding var hovering: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(.white.opacity(hovering ? 0.85 : 0.07), lineWidth: hovering ? 2.5 : 1)
            }
            .shadow(color: .black.opacity(hovering ? 0.65 : 0.35), radius: hovering ? 22 : 8, y: hovering ? 14 : 4)
            .scaleEffect(hovering ? 1.06 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: hovering)
    }
}

// MARK: - Cards

struct PosterCard: View {
    let title: String
    let imageURL: URL?
    var subtitle: String?
    var progress: Double?
    /// Small label above the progress bar, e.g. the last watched episode ("S02E04").
    var badge: String?
    var isFavorite = false
    var placeholderIcon = "film"

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The 2:3 plate sets the card's size; artwork sits in an overlay so no image shape can resize it.
            Rectangle().fill(LinearGradient(colors: [Theme.surfaceRaised, Theme.surface], startPoint: .top, endPoint: .bottom))
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    CachedImage(url: imageURL, adaptive: true) { EmptyArtwork(title: title) }
                }
                .overlay(alignment: .bottomLeading) {
                    if progress != nil || badge != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            if let badge {
                                Text(badge)
                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                            }
                            if let progress { ProgressStrip(progress: progress) }
                        }
                        .padding(10)
                    }
                }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(alignment: .topTrailing) {
                if isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.yellow)
                        .padding(6)
                        .background(.black.opacity(0.5), in: Circle())
                        .padding(8)
                }
            }
            .modifier(HoverLift(hovering: $hovering))

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(hovering ? .white : Theme.secondaryText).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText).lineLimit(1)
                }
            }
            .offset(y: hovering ? 6 : 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct ProgressStrip: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3))
                Capsule().fill(Theme.accent).frame(width: geo.size.width * min(max(progress, 0.03), 1))
            }
        }
        .frame(height: 4)
    }
}

/// 16:9 tile for live channels: logo on a soft gradient plate.
struct ChannelCard: View {
    let item: PlaylistItem
    var isPlaying = false
    var isFavorite = false
    /// What is on now, when the guide knows it. With a guide the line is always there, so that cards keep their height.
    var programme: EPGProgramme?
    var hasGuide = false

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                CachedImage(url: item.logo) {
                    Text(initials).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(alignment: .bottom) {
                if let programme { ProgressStrip(progress: programme.progress()).padding(10) }
            }
            .overlay(alignment: .topLeading) {
                if isPlaying { LiveBadge(text: String(localized: "OYNATILIYOR")).padding(8) }
            }
            .overlay(alignment: .topTrailing) {
                if isFavorite {
                    Image(systemName: "star.fill").font(.caption2.bold()).foregroundStyle(.yellow).padding(8)
                }
            }
            .modifier(HoverLift(hovering: $hovering))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(hovering ? .white : Theme.secondaryText)
                if hasGuide { Text(programme?.title ?? " ").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText) }
            }
            .lineLimit(1)
            .offset(y: hovering ? 6 : 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var initials: String {
        let words = item.name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2)
        return words.compactMap(\.first).map(String.init).joined().uppercased()
    }
}

struct LiveBadge: View {
    var text = String(localized: "CANLI")

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.white).frame(width: 6, height: 6)
            Text(text).font(.system(size: 10, weight: .heavy)).tracking(0.5)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.accent, in: Capsule())
    }
}

// MARK: - Shelf

/// Horizontal row of cards with a title, "Tümünü Gör" and paging chevrons on hover.
struct Shelf<Item: Identifiable, Card: View>: View {
    let title: String
    let items: [Item]
    var itemWidth: CGFloat = 168
    var seeAll: (() -> Void)?
    @ViewBuilder let card: (Item) -> Card

    @State private var hovering = false
    @State private var firstVisible = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 21, weight: .bold)).foregroundStyle(.white)
                Spacer()
                if let seeAll {
                    Button(action: seeAll) {
                        HStack(spacing: 4) {
                            Text("Tümünü Gör")
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.pagePadding)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(items) { item in
                            card(item).frame(width: itemWidth).id(item.id)
                        }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.vertical, 18)
                }
                .overlay {
                    if hovering && items.count > 4 {
                        HStack {
                            pageButton("chevron.left") { page(-1, proxy) }.opacity(firstVisible > 0 ? 1 : 0)
                            Spacer()
                            pageButton("chevron.right") { page(1, proxy) }
                        }
                        .padding(.horizontal, 6)
                        .transition(.opacity)
                    }
                }
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private func page(_ direction: Int, _ proxy: ScrollViewProxy) {
        let step = 5
        firstVisible = min(max(0, firstVisible + direction * step), max(0, items.count - 1))
        withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(items[firstVisible].id, anchor: .leading) }
    }

    private func pageButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
    }
}

/// Category sort picker (toolbar menu).
struct SortMenu: View {
    @Binding var selection: ContentSort
    let options: [ContentSort]

    var body: some View {
        Menu {
            Picker("Sırala", selection: $selection) {
                ForEach(options) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sırala: \(selection.title)", systemImage: "arrow.up.arrow.down")
        }
        .help("Kategorinin içeriğini sırala")
    }
}

struct PageHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
            if let subtitle { Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.secondaryText) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pagePadding)
    }
}

struct EmptyState: View {
    let title: String
    let systemImage: String
    var message: String?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage).font(.system(size: 44, weight: .light)).foregroundStyle(Theme.tertiaryText)
            Text(title).font(.title3.bold()).foregroundStyle(.white)
            if let message { Text(message).font(.callout).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: 420)
        .padding(60)
        .frame(maxWidth: .infinity)
    }
}

func episodeLabel(_ item: PlaylistItem) -> String {
    let season = item.season ?? 1
    guard let episode = item.episode else { return "S\(season)" }
    return String(localized: "S\(season) · B\(episode)")
}

// MARK: - Full-bleed pages

/// Lets a scrolling page run up under the transparent toolbar (hero artwork reaches the window top)
/// while its scroll indicator still starts below the toolbar, clear of the sort menu and search field.
private struct UnderTransparentToolbar: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .contentMargins(.top, geo.safeAreaInsets.top, for: .scrollIndicators)
                .ignoresSafeArea(edges: .top)
        }
    }
}

extension View {
    func underTransparentToolbar() -> some View { modifier(UnderTransparentToolbar()) }
}
