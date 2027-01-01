import Foundation

/// Asks GitHub for the latest release. Nothing about the user is sent and nothing is downloaded or installed.
public enum UpdateCheck {
    public static let releasesPage = URL(string: "https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest")!
    private static let api = URL(string: "https://api.github.com/repos/yavuzKomecoglu/hls-stream-player/releases/latest")!

    /// "1.10.0" is newer than "1.9.3"; a leading "v" is ignored. Anything that is not a version is never newer.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let a = parse(candidate), let b = parse(current) else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func parse(_ version: String) -> [Int]? {
        let parts = (version.hasPrefix("v") ? version.dropFirst() : version[...]).split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    /// Version of the latest release, without the "v".
    public static func latestVersion(session: URLSession = .shared) async throws -> String {
        struct Release: Decodable { var tag_name: String }
        var request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("HLSStreamPlayer", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }
}
