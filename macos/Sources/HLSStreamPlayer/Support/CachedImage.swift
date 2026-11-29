#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif
import ImageIO
import SwiftUI

/// Image loader with an in-memory cache plus URLCache on disk. Logos/posters in playlists repeat a
/// lot and AsyncImage does not cache, so grids would re-download constantly without this.
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    /// Default decode size: sharp on Retina for cards and detail posters (~330 pt × 2–3).
    nonisolated static let cardPixelSize = 900

    private let memory = NSCache<NSString, PlatformImage>()
    private var failed = Set<URL>()
    private let session: URLSession

    private init() {
        memory.countLimit = 1500
        // Bound by decoded bytes rather than count, so larger (sharper) bitmaps cannot pile up.
        #if os(macOS)
        memory.totalCostLimit = 384 << 20
        #else
        memory.totalCostLimit = 192 << 20
        #endif
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 << 20, diskCapacity: 512 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        config.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: config)
    }

    private func key(_ url: URL, _ size: Int) -> NSString { "\(size)@\(url.absoluteString)" as NSString }

    func cached(_ url: URL, maxPixelSize: Int = ImageCache.cardPixelSize) -> PlatformImage? { memory.object(forKey: key(url, maxPixelSize)) }

    func load(_ url: URL, maxPixelSize: Int = ImageCache.cardPixelSize) async -> PlatformImage? {
        if let image = cached(url, maxPixelSize: maxPixelSize) { return image }
        if failed.contains(url) { return nil }
        guard let (data, _) = try? await session.data(from: url),
              let image = await Task.detached(priority: .utility, operation: { Self.thumbnail(data, maxPixelSize: maxPixelSize) }).value
        else {
            failed.insert(url)
            return nil
        }
        memory.setObject(image, forKey: key(url, maxPixelSize), cost: Self.byteCost(image))
        return image
    }

    private static func byteCost(_ image: PlatformImage) -> Int {
        #if os(macOS)
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        let cg = image.cgImage
        #endif
        guard let cg else { return 1 << 20 }
        return cg.bytesPerRow * cg.height
    }

    /// Decodes and downsamples off the main thread. Provider logos/posters are often 1000px+ originals;
    /// decoding them at draw time stalled scrolling and kept large bitmaps in the cache.
    nonisolated private static func thumbnail(_ data: Data, maxPixelSize: Int) -> PlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return PlatformImage(data: data)  // e.g. SVG, which ImageIO does not handle
        }
        #if os(macOS)
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        return UIImage(cgImage: cgImage)
        #endif
    }
}

struct CachedImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fit
    /// Fill only when the image is roughly the frame's shape; otherwise show it whole over a blurred
    /// copy of itself. VOD "posters" in playlists are often square or landscape channel logos, which `.fill`
    /// would crop into an unreadable middle slice of a 2:3 card.
    var adaptive = false
    /// Decode size; cards use the default, full-width backdrops need more.
    var maxPixelSize = ImageCache.cardPixelSize
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: PlatformImage?
    /// Placeholder only for a missing / broken image — not while it is still loading.
    @State private var failed: Bool

    init(url: URL?, contentMode: ContentMode = .fit, adaptive: Bool = false, maxPixelSize: Int = ImageCache.cardPixelSize, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.adaptive = adaptive
        self.maxPixelSize = maxPixelSize
        self.placeholder = placeholder
        _image = State(initialValue: url.flatMap { ImageCache.shared.cached($0, maxPixelSize: maxPixelSize) })
        _failed = State(initialValue: url == nil)
    }

    var body: some View {
        Group {
            if let image, adaptive {
                AdaptiveArtwork(image: image)
            } else if let image {
                platformImage(image).resizable().aspectRatio(contentMode: contentMode)
            } else if failed {
                placeholder().foregroundStyle(.secondary)
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            guard let url else { image = nil; failed = true; return }
            if image == nil { failed = false }
            let loaded = await ImageCache.shared.load(url, maxPixelSize: maxPixelSize)
            image = loaded
            failed = loaded == nil
        }
    }
}

/// Takes exactly the size it is offered (never the image's), so it cannot stretch its card.
private struct AdaptiveArtwork: View {
    let image: PlatformImage

    var body: some View {
        GeometryReader { geo in
            let picture = platformImage(image).resizable()
            if Self.fills(image.size, geo.size) {
                picture.aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                ZStack {
                    picture.aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 18)
                        .opacity(0.55)
                    Color.black.opacity(0.25)
                    picture.aspectRatio(contentMode: .fit)
                        .padding(min(geo.size.width, geo.size.height) * 0.08)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .clipped()
    }

    /// Within ~25% of the frame's aspect ratio a crop only trims edges; beyond that it cuts content.
    static func fills(_ image: CGSize, _ frame: CGSize) -> Bool {
        guard image.width > 0, image.height > 0, frame.width > 0, frame.height > 0 else { return true }
        return abs(log((image.width / image.height) / (frame.width / frame.height))) < 0.22
    }
}

private func platformImage(_ image: PlatformImage) -> Image {
    #if os(macOS)
    Image(nsImage: image)
    #else
    Image(uiImage: image)
    #endif
}
