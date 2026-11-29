import SwiftUI

/// Stand-in for a missing poster / thumbnail (shared by the macOS and iOS apps).
///
/// A colour gradient derived from the title — every title gets its own, stable colours, identical on
/// all HLS Stream Player platforms — with a dashed "empty slot" frame, a faded image-off glyph and the title,
/// so it reads as "no cover" rather than a broken or still-loading image.
struct EmptyArtwork: View {
    let title: String
    var showsTitle = true

    var body: some View {
        let colors = ArtworkPalette.colors(for: title)
        ZStack {
            LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.10), .clear], center: .topLeading, startRadius: 0, endRadius: 220)
            GeometryReader { geo in
                let inset = max(5, min(geo.size.width, geo.size.height) * 0.06)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .padding(inset)
                VStack(spacing: geo.size.height * 0.04) {
                    Image(systemName: "photo")
                        .font(.system(size: min(geo.size.width, geo.size.height) * 0.22, weight: .light))
                        .foregroundStyle(.white.opacity(0.32))
                    if showsTitle {
                        Text(title)
                            .font(.system(size: max(9, min(14, geo.size.width * 0.085)), weight: .semibold))
                            .foregroundStyle(.white.opacity(0.68))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, inset * 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

enum ArtworkPalette {
    /// djb2 hash of the UTF-16 title → hue; the same formula is used on Android and webOS.
    static func hue(for title: String) -> Double {
        var h: UInt32 = 5381
        for unit in title.utf16 { h = (h &* 33) &+ UInt32(unit) }
        return Double(h % 360)
    }

    /// Two-stop gradient: a muted mid tone into a deep shade of a neighbouring hue
    /// (HSL 42%/34% → 50%/15%, expressed in HSB).
    static func colors(for title: String) -> (Color, Color) {
        let h = hue(for: title)
        return (
            Color(hue: h / 360, saturation: 0.59, brightness: 0.48),
            Color(hue: (h + 50).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.67, brightness: 0.225)
        )
    }
}
