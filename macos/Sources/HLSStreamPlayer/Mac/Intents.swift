import AppIntents
import StreamCore

// Siri, Shortcuts, Spotlight actions and Focus filters. App Intents run inside the app process.

@MainActor
private func waitForLibrary() async -> MediaLibrary? {
    let model = MacServices.shared.model
    for _ in 0..<60 where model.library == nil { try? await Task.sleep(for: .milliseconds(250)) }
    return model.library
}

struct ChannelEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Kanal")
    static let defaultQuery = ChannelQuery()

    /// The encoded item itself, so a saved shortcut keeps working across playlist refreshes.
    var id: String
    var name: String
    var group: String

    init(_ item: PlaylistItem) {
        id = ItemLink.encode(item)
        name = item.name
        group = item.group
    }

    var item: PlaylistItem? { ItemLink.decode(id) }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(group)")
    }
}

struct ChannelQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ChannelEntity] {
        identifiers.compactMap { id in ItemLink.decode(id).map(ChannelEntity.init) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ChannelEntity] {
        guard let library = await waitForLibrary() else { return [] }
        let folded = SearchText.fold(string)
        var exact: [PlaylistItem] = [], other: [PlaylistItem] = []
        for item in library.allLive where SearchText.matches(item.searchKey, folded) {
            if item.searchKey == folded || item.searchKey.hasPrefix(folded) { exact.append(item) } else { other.append(item) }
            if exact.count >= 20 { break }
        }
        return (exact + other).prefix(20).map(ChannelEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [ChannelEntity] {
        let model = MacServices.shared.model
        var seen = Set<String>()
        return (model.favorites(of: .live) + model.recentChannels).filter { seen.insert($0.id).inserted }.prefix(30).map(ChannelEntity.init)
    }
}

struct PlayChannelIntent: AppIntent {
    static let title: LocalizedStringResource = "Kanal Aç"
    static let description = IntentDescription("HLS Stream Player'da bir canlı TV kanalını oynatır.")
    static let openAppWhenRun = true

    @Parameter(title: "Kanal")
    var channel: ChannelEntity

    static var parameterSummary: some ParameterSummary { Summary("\(\.$channel) kanalını aç") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let item = channel.item else { return .result(dialog: "Kanal bulunamadı.") }
        _ = await waitForLibrary()
        MacServices.shared.play(item)
        return .result(dialog: "\(item.name) açılıyor.")
    }
}

struct ResumeWatchingIntent: AppIntent {
    static let title: LocalizedStringResource = "İzlemeye Devam Et"
    static let description = IntentDescription("En son yarım bıraktığınız film veya bölümü kaldığı yerden oynatır.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = await waitForLibrary()
        return MacServices.shared.resumeLatest() ? .result(dialog: "Kaldığınız yerden devam ediliyor.") : .result(dialog: "Devam edilecek bir içerik yok.")
    }
}

struct OpenQuickSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Hızlı Arama'yı Aç"
    static let description = IntentDescription("HLS Stream Player'ın kanal, film ve dizi aramasını açar.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        MacServices.shared.palette.show()
        return .result()
    }
}

struct OpenMultiviewIntent: AppIntent {
    static let title: LocalizedStringResource = "Çoklu İzlemeyi Aç"
    static let description = IntentDescription("Birden fazla kanalı aynı anda izlemek için Çoklu İzleme penceresini açar.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        MacServices.shared.showMultiview()
        return .result()
    }
}

struct AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayChannelIntent(), phrases: [
            "\(.applicationName) ile \(\.$channel) aç",
            "\(.applicationName)'de \(\.$channel) kanalını aç",
            "\(.applicationName) \(\.$channel)",
        ], shortTitle: "Kanal Aç", systemImageName: "tv")
        AppShortcut(intent: ResumeWatchingIntent(), phrases: [
            "\(.applicationName) ile kaldığım yerden devam et",
            "\(.applicationName)'de izlemeye devam et",
        ], shortTitle: "İzlemeye Devam Et", systemImageName: "play.circle")
        AppShortcut(intent: OpenQuickSearchIntent(), phrases: [
            "\(.applicationName) hızlı arama",
            "\(.applicationName)'de ara",
        ], shortTitle: "Hızlı Arama", systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenMultiviewIntent(), phrases: [
            "\(.applicationName) çoklu izleme",
        ], shortTitle: "Çoklu İzleme", systemImageName: "square.grid.2x2")
    }
}

// MARK: - Focus filter

enum FocusSection: String, AppEnum {
    case home, live, movies, series, favorites

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bölüm")
    static let caseDisplayRepresentations: [FocusSection: DisplayRepresentation] = [
        .home: "Ana Sayfa", .live: "Canlı TV", .movies: "Filmler", .series: "Diziler", .favorites: "Favoriler",
    ]

    var section: LibrarySection { LibrarySection(rawValue: rawValue) ?? .home }
}

/// Settings › Focus › (a Focus) › Focus Filters › HLS Stream Player.
struct PlayerFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "HLS Stream Player"
    static let description = IntentDescription("Bu odak açıkken HLS Stream Player'ın hangi bölümle açılacağını ve çentik bildirimlerini ayarlar.")

    @Parameter(title: "Açılış bölümü")
    var startSection: FocusSection?

    @Parameter(title: "Çentik bildirimlerini sessize al", default: false)
    var muteToasts: Bool

    var displayRepresentation: DisplayRepresentation {
        let section = startSection.flatMap { FocusSection.caseDisplayRepresentations[$0]?.title } ?? "Varsayılan"
        return DisplayRepresentation(title: "Açılış: \(section)", subtitle: muteToasts ? "Bildirimler sessiz" : "Bildirimler açık")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        MacSettings.shared.focusStartSection = startSection?.section
        MacSettings.shared.focusMutesToasts = muteToasts
        return .result()
    }
}
