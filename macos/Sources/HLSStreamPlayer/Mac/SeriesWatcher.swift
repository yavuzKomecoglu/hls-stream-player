import Foundation
import StreamCore
import UserNotifications

/// Once a day, checks the favorite Xtream series for new episodes and announces them (notch toast and a
/// system notification). Cheap: a series is only re-fetched when its `last_modified` changed.
@MainActor
final class SeriesWatcher {
    private unowned let services: MacServices
    private var lastLibraryCount = -1
    private let defaults = UserDefaults.standard

    init(services: MacServices) {
        self.services = services
    }

    func start() {
        Task {
            while true {
                await check()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private struct Known: Codable {
        var modified: Int?
        var episodes: Int
    }

    private func check() async {
        guard services.settings.newEpisodeAlerts else { return }
        // Wait for the library.
        for _ in 0..<120 where services.model.library == nil { try? await Task.sleep(for: .seconds(1)) }
        guard let sourceID = services.model.selectedSourceID, services.model.library != nil else { return }
        let checkedKey = "series.checked.\(sourceID)"
        if let last = defaults.object(forKey: checkedKey) as? Date, Date().timeIntervalSince(last) < 20 * 3600 { return }
        defaults.set(Date(), forKey: checkedKey)

        let storeKey = "series.known.\(sourceID)"
        var known = (defaults.data(forKey: storeKey)).flatMap { try? JSONDecoder().decode([String: Known].self, from: $0) } ?? [:]
        let firstRun = known.isEmpty
        var found: [(Series, Int)] = []
        for series in services.model.favoriteSeries.prefix(25) {
            let key = "\(series.group)/\(series.name)"
            if let entry = known[key], entry.modified == series.added, series.added != nil { continue }
            guard let loaded = try? await services.model.loadEpisodes(for: series) else { continue }
            let count = loaded.episodeCount
            if let entry = known[key], count > entry.episodes { found.append((loaded, count - entry.episodes)) }
            known[key] = Known(modified: series.added, episodes: count)
        }
        if let data = try? JSONEncoder().encode(known) { defaults.set(data, forKey: storeKey) }
        guard !firstRun else { return }
        for (series, added) in found { announce(series, added: added) }
    }

    private func announce(_ series: Series, added: Int) {
        services.island.toast(ToastMessage(icon: "sparkles.tv.fill", title: series.name, subtitle: String(localized: "\(added) yeni bölüm yayında")))
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = series.name
            content.body = String(localized: "Favori dizinizde \(added) yeni bölüm var.")
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "series.\(series.name)", content: content, trigger: nil))
        }
    }
}
