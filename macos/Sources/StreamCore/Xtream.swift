import Foundation

public struct XtreamCredentials: Codable, Hashable, Sendable {
    public var server: URL       // scheme://host:port
    public var username: String
    public var password: String

    public init(server: URL, username: String, password: String) {
        self.server = server
        self.username = username
        self.password = password
    }

    /// Accepts "host:port", "http://host:port/" or a full panel link such as
    /// `http://host:port/get.php?username=u&password=p&type=m3u_plus` (credentials are taken from it).
    public static func parse(server text: String, username: String = "", password: String = "") -> XtreamCredentials? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") { text = "http://" + text }
        guard let components = URLComponents(string: text), let host = components.host, !host.isEmpty else { return nil }

        let query = components.queryItems ?? []
        let user = username.isEmpty ? query.first { $0.name == "username" }?.value ?? "" : username
        let pass = password.isEmpty ? query.first { $0.name == "password" }?.value ?? "" : password
        guard !user.isEmpty, !pass.isEmpty else { return nil }

        var base = URLComponents()
        base.scheme = components.scheme?.lowercased()
        base.host = host
        base.port = components.port
        guard let server = base.url else { return nil }
        return XtreamCredentials(server: server, username: user, password: pass)
    }
}

public struct XtreamAccount: Codable, Hashable, Sendable {
    public var status: String?
    public var expiresAt: Date?
    public var maxConnections: Int?
    public var activeConnections: Int?
    public var isTrial: Bool
    public var allowedOutputFormats: [String]
}

public enum XtreamError: LocalizedError {
    case authenticationFailed
    case accountInactive(String)
    case badResponse(String)
    case clientRejected(Int)

    public var errorDescription: String? {
        switch self {
        case .authenticationFailed: String(localized: "Kullanıcı adı veya şifre hatalı (sunucu girişi reddetti).")
        case .accountInactive(let status): String(localized: "Hesap aktif değil (durum: \(status)).")
        case .clientRejected(let code): String(localized: "Sunucu bu uygulamanın isteğini reddetti (HTTP \(code)). Sağlayıcınızın önerdiği uygulamanın User-Agent değerini 'User-Agent' alanına girmeyi deneyin veya sağlayıcınıza danışın.")
        case .badResponse(let action): String(localized: "Sunucudan geçersiz yanıt alındı (\(action)). Adresin bir Xtream Codes paneli olduğundan emin olun.")
        }
    }
}

/// Raw API responses for one account. Kept as Data so they can be cached on disk verbatim and
/// re-parsed on the next launch without network access.
public struct XtreamCatalog: Sendable {
    public static let endpoints = [
        "account", "get_live_categories", "get_live_streams",
        "get_vod_categories", "get_vod_streams", "get_series_categories", "get_series",
    ]
    public var responses: [String: Data]

    public init(responses: [String: Data]) { self.responses = responses }
}

/// Client for the Xtream Codes `player_api.php` API.
public struct XtreamClient: Sendable {
    public var credentials: XtreamCredentials
    public var userAgent: String?

    public init(credentials: XtreamCredentials, userAgent: String? = nil) {
        self.credentials = credentials
        self.userAgent = userAgent
    }

    func apiURL(action: String?, extra: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: credentials.server.appendingPathComponent("player_api.php"), resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "username", value: credentials.username), URLQueryItem(name: "password", value: credentials.password)]
        if let action { query.append(URLQueryItem(name: "action", value: action)) }
        components.queryItems = query + extra
        return components.url!
    }

    func get(_ action: String?, extra: [URLQueryItem] = []) async throws -> Data {
        var request = URLRequest(url: apiURL(action: action, extra: extra), timeoutInterval: 90)
        request.setValue(userAgent ?? PlaylistLoader.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 { throw XtreamError.authenticationFailed }
            if http.statusCode == 418 || http.statusCode == 406 { throw XtreamError.clientRejected(http.statusCode) }
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: String(localized: "Sunucu HTTP \(http.statusCode) döndürdü.")])
        }
        return data
    }

    /// Verifies the credentials and returns the account details.
    public func authenticate() async throws -> (XtreamAccount, Data) {
        let data = try await get(nil)
        return (try Self.parseAccount(data), data)
    }

    /// Many panels give an `https://` address but only speak plain HTTP on that port. When the TLS
    /// handshake fails, retries over HTTP and returns the credentials that worked.
    public func resolvingScheme() async throws -> XtreamClient {
        do {
            _ = try await authenticate()
            return self
        } catch let error as URLError where credentials.server.scheme == "https" && Self.isTLSFailure(error) {
            var fallback = self
            var components = URLComponents(url: credentials.server, resolvingAgainstBaseURL: false)!
            components.scheme = "http"
            fallback.credentials.server = components.url!
            _ = try await fallback.authenticate()
            return fallback
        }
    }

    static func isTLSFailure(_ error: URLError) -> Bool {
        [.secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
         .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
         .cannotLoadFromNetwork].contains(error.code)
    }

    /// Downloads every list in parallel. Series episodes are fetched later, per series.
    public func fetchCatalog() async throws -> XtreamCatalog {
        let (_, accountData) = try await authenticate()
        let actions = XtreamCatalog.endpoints.dropFirst()
        let responses = try await withThrowingTaskGroup(of: (String, Data).self) { group in
            for action in actions {
                group.addTask { (action, try await get(action)) }
            }
            var result = ["account": accountData]
            for try await (action, data) in group { result[action] = data }
            return result
        }
        return XtreamCatalog(responses: responses)
    }

    public func fetchSeriesInfo(_ series: Series) async throws -> Series {
        guard let id = series.xtreamID else { return series }
        let data = try await get("get_series_info", extra: [URLQueryItem(name: "series_id", value: String(id))])
        return try parseSeriesInfo(data, series: series)
    }

    // MARK: Parsing

    static func parseAccount(_ data: Data) throws -> XtreamAccount {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = root["user_info"] as? [String: Any]
        else { throw XtreamError.authenticationFailed }
        guard int(info["auth"]) == 1 else { throw XtreamError.authenticationFailed }
        let status = string(info["status"])
        if let status, status.lowercased() != "active" { throw XtreamError.accountInactive(status) }
        return XtreamAccount(
            status: status,
            expiresAt: int(info["exp_date"]).map { Date(timeIntervalSince1970: TimeInterval($0)) },
            maxConnections: int(info["max_connections"]),
            activeConnections: int(info["active_cons"]),
            isTrial: int(info["is_trial"]) == 1,
            allowedOutputFormats: (info["allowed_output_formats"] as? [Any])?.compactMap(string) ?? []
        )
    }

    /// Builds the library from cached / downloaded responses.
    public func makeLibrary(from catalog: XtreamCatalog) throws -> MediaLibrary {
        // Kept as NSArray/NSDictionary: bridging every element to [String: Any] cost more than the parse itself.
        func array(_ key: String) -> [NSDictionary] {
            guard let data = catalog.responses[key],
                  let list = (try? JSONSerialization.jsonObject(with: data)) as? NSArray else { return [] }
            return list.compactMap { $0 as? NSDictionary }
        }
        func categoryNames(_ key: String) -> [(id: String, name: String)] {
            array(key).compactMap { c in
                guard let id = Self.string(c["category_id"]) else { return nil }
                return (id, Self.string(c["category_name"]) ?? MediaLibrary.uncategorized)
            }
        }

        let account = catalog.responses["account"].flatMap { try? Self.parseAccount($0) }
        // VLC handles raw MPEG-TS best; fall back to HLS when the panel does not allow ts.
        let formats = account?.allowedOutputFormats ?? []
        let liveExt = formats.isEmpty || formats.contains("ts") ? "ts" : "m3u8"

        // The three lists are independent; decode them in parallel (JSON parsing dominates on big accounts).
        var live: [(String, [PlaylistItem])] = [], movies: [(String, [PlaylistItem])] = [], series: [(String, [Series])] = []
        DispatchQueue.concurrentPerform(iterations: 3) { section in
            switch section {
            case 0:
                let items: [PlaylistItem] = Self.parallelCompactMap(array("get_live_streams")) { s in
                    guard let id = Self.string(s["stream_id"]) else { return nil }
                    let url = streamURL(kind: "live", id: id, ext: liveExt)
                    return PlaylistItem(id: url.absoluteString, name: Self.string(s["name"]) ?? id, url: url,
                                        logo: Self.url(s["stream_icon"]), group: Self.string(s["category_id"]) ?? "",
                                        tvgID: Self.string(s["epg_channel_id"]), type: .live, added: Self.int(s["added"]))
                }
                live = Self.group(Self.uniqued(items), by: categoryNames("get_live_categories"), category: \.group, rename: { $0.group = $1 })
            case 1:
                let items: [PlaylistItem] = Self.parallelCompactMap(array("get_vod_streams")) { s in
                    guard let id = Self.string(s["stream_id"]) else { return nil }
                    let url = streamURL(kind: "movie", id: id, ext: Self.string(s["container_extension"]) ?? "mp4")
                    return PlaylistItem(id: url.absoluteString, name: Self.string(s["name"]) ?? id, url: url,
                                        logo: Self.url(s["stream_icon"]), group: Self.string(s["category_id"]) ?? "", type: .movie,
                                        added: Self.int(s["added"]), year: Self.yearInt(s["year"] ?? s["releaseDate"] ?? s["release_date"]),
                                        rating: Self.double(s["rating"]))
                }
                movies = Self.group(Self.uniqued(items), by: categoryNames("get_vod_categories"), category: \.group, rename: { $0.group = $1 })
            default:
                let shows: [Series] = Self.parallelCompactMap(array("get_series")) { s in
                    guard let id = Self.int(s["series_id"]) else { return nil }
                    return Series(name: Self.string(s["name"]) ?? "\(id)", group: Self.string(s["category_id"]) ?? "",
                                  logo: Self.url(s["cover"]), seasons: [], xtreamID: id,
                                  plot: Self.string(s["plot"]), rating: Self.string(s["rating"]),
                                  backdrop: Self.firstURL(s["backdrop_path"]), genre: Self.string(s["genre"]),
                                  year: Self.year(s["releaseDate"] ?? s["release_date"]), cast: Self.string(s["cast"]),
                                  added: Self.int(s["last_modified"]))
                }
                series = Self.group(shows, by: categoryNames("get_series_categories"), category: \.group, rename: { $0.group = $1 })
            }
        }

        var epg = URLComponents(url: credentials.server.appendingPathComponent("xmltv.php"), resolvingAgainstBaseURL: false)!
        epg.queryItems = [URLQueryItem(name: "username", value: credentials.username), URLQueryItem(name: "password", value: credentials.password)]

        return MediaLibrary(
            live: live,
            movies: movies,
            series: series,
            epgURL: epg.url
        )
    }

    /// Building items (mostly URL parsing) parallelizes well, unlike JSONSerialization.
    static func parallelCompactMap<T>(_ input: [NSDictionary], _ transform: (NSDictionary) -> T?) -> [T] {
        let chunkSize = 4096
        guard input.count > chunkSize * 2 else { return input.compactMap(transform) }
        let chunks = (input.count + chunkSize - 1) / chunkSize
        var parts = [[T]](repeating: [], count: chunks)
        parts.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: chunks) { c in
                out[c] = input[(c * chunkSize)..<min(input.count, (c + 1) * chunkSize)].compactMap(transform)
            }
        }
        return parts.flatMap { $0 }
    }

    /// Panels occasionally list the same stream twice; ids must stay unique for SwiftUI lists.
    static func uniqued(_ items: [PlaylistItem]) -> [PlaylistItem] {
        var seen = Set<String>(minimumCapacity: items.count)
        return items.map { item in
            guard !seen.insert(item.id).inserted else {
                var copy = item
                copy.id += "#\(seen.count)"
                seen.insert(copy.id)
                return copy
            }
            return item
        }
    }

    /// Orders elements by the panel's category order and replaces category ids with names.
    static func group<T>(_ elements: [T], by categories: [(id: String, name: String)],
                         category: KeyPath<T, String>, rename: (inout T, String) -> Void) -> [(String, [T])] {
        var byID: [String: [T]] = [:]
        var unknownOrder: [String] = []
        for element in elements {
            let id = element[keyPath: category]
            if byID[id] == nil { unknownOrder.append(id) }
            byID[id, default: []].append(element)
        }
        var result: [(String, [T])] = []
        var used = Set<String>()
        var nameCount: [String: Int] = [:]
        for (id, name) in categories {
            guard var items = byID[id], !items.isEmpty, used.insert(id).inserted else { continue }
            // Category names are not guaranteed unique; disambiguate so they stay separate in the UI.
            nameCount[name, default: 0] += 1
            let finalName = nameCount[name]! > 1 ? "\(name) (\(nameCount[name]!))" : name
            for i in items.indices { rename(&items[i], finalName) }
            result.append((finalName, items))
        }
        let leftovers = unknownOrder.filter { !used.contains($0) }.flatMap { byID[$0] ?? [] }
        if !leftovers.isEmpty {
            var items = leftovers
            for i in items.indices { rename(&items[i], MediaLibrary.uncategorized) }
            result.append((MediaLibrary.uncategorized, items))
        }
        return result
    }

    func parseSeriesInfo(_ data: Data, series: Series) throws -> Series {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XtreamError.badResponse("get_series_info")
        }
        // "episodes" is usually {"1": [...], "2": [...]} but some panels return a flat array.
        var raw: [[String: Any]] = []
        if let dict = root["episodes"] as? [String: Any] {
            raw = dict.values.compactMap { $0 as? [[String: Any]] }.flatMap { $0 }
        } else if let list = root["episodes"] as? [Any] {
            raw = list.flatMap { ($0 as? [[String: Any]]) ?? ([$0 as? [String: Any]].compactMap { $0 }) }
        }

        var bySeason: [Int: [PlaylistItem]] = [:]
        for e in raw {
            guard let id = Self.string(e["id"]) else { continue }
            let info = e["info"] as? [String: Any]
            let season = Self.int(e["season"]) ?? 1
            let number = Self.int(e["episode_num"])
            let url = streamURL(kind: "series", id: id, ext: Self.string(e["container_extension"]) ?? "mp4")
            let title = Self.string(e["title"]) ?? String(localized: "Bölüm \(number ?? 0)")
            let item = PlaylistItem(id: url.absoluteString, name: title, url: url,
                                    logo: Self.url(info?["movie_image"]) ?? series.logo, group: series.group,
                                    duration: Self.int(info?["duration_secs"]) ?? -1,
                                    type: .series, seriesName: series.name, season: season, episode: number)
            bySeason[season, default: []].append(item)
        }

        var result = series
        result.seasons = bySeason.keys.sorted().map { number in
            Season(number: number, episodes: bySeason[number]!.sorted { ($0.episode ?? .max) < ($1.episode ?? .max) })
        }
        if let info = root["info"] as? [String: Any] {
            result.plot = Self.string(info["plot"]) ?? result.plot
            result.rating = Self.string(info["rating"]) ?? result.rating
            result.backdrop = Self.firstURL(info["backdrop_path"]) ?? result.backdrop
            result.genre = Self.string(info["genre"]) ?? result.genre
            result.cast = Self.string(info["cast"]) ?? result.cast
            result.year = Self.year(info["releaseDate"] ?? info["release_date"]) ?? result.year
        }
        return result
    }

    /// Detail metadata for a movie item (`/movie/u/p/<id>.<ext>` URL). Returns nil for non-Xtream items.
    public func fetchMovieInfo(for item: PlaylistItem) async throws -> MovieInfo? {
        let url = item.url
        guard url.path.contains("/movie/") else { return nil }
        let id = url.deletingPathExtension().lastPathComponent
        let data = try await get("get_vod_info", extra: [URLQueryItem(name: "vod_id", value: id)])
        return Self.parseMovieInfo(data)
    }

    static func parseMovieInfo(_ data: Data) -> MovieInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = root["info"] as? [String: Any] else { return nil }
        var duration = string(info["duration"])
        if let secs = int(info["duration_secs"]), secs > 0 {
            duration = secs >= 3600 ? "\(secs / 3600) sa \(secs / 60 % 60) dk" : "\(secs / 60) dk"
        }
        return MovieInfo(
            plot: string(info["plot"]) ?? string(info["description"]),
            genre: string(info["genre"]),
            year: year(info["releasedate"] ?? info["release_date"] ?? info["year"]),
            durationText: duration,
            rating: string(info["rating"]),
            cast: string(info["cast"]) ?? string(info["actors"]),
            director: string(info["director"]),
            backdrop: firstURL(info["backdrop_path"]),
            poster: url(info["movie_image"]) ?? url(info["cover_big"])
        )
    }

    static func yearInt(_ value: Any?) -> Int? { year(value).flatMap { Int($0) } }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.replacingOccurrences(of: ",", with: "."))
        default: return nil
        }
    }

    static func firstURL(_ value: Any?) -> URL? {
        if let list = value as? [Any] { return list.lazy.compactMap { url($0) }.first }
        return url(value)
    }

    static func year(_ value: Any?) -> String? {
        guard let text = string(value), text.count >= 4 else { return nil }
        let prefix = String(text.prefix(4))
        return Int(prefix) != nil ? prefix : nil
    }

    func streamURL(kind: String, id: String, ext: String) -> URL {
        let user = credentials.username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? credentials.username
        let pass = credentials.password.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? credentials.password
        return URL(string: "\(credentials.server.absoluteString.trimmingSuffix("/"))/\(kind)/\(user)/\(pass)/\(id).\(ext)")!
    }

    // Xtream panels are loosely typed: numbers arrive as strings and vice versa.
    static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s.isEmpty ? nil : s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s) ?? Double(s).map { Int($0) }
        default: return nil
        }
    }

    static func url(_ value: Any?) -> URL? {
        guard let s = string(value)?.trimmingCharacters(in: .whitespaces), s.hasPrefix("http") else { return nil }
        return URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
