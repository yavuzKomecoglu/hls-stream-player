import AppKit
import Observation
import StreamCore

/// Looks for a newer release once a day (Settings › General, on by default) and shows it in the toolbar, in the
/// About tab and once as a toast. Downloading is left to the user. The App Store updates its own version of the app.
@MainActor
@Observable
final class UpdateChecker {
    enum Status { case idle, checking, upToDate, failed }

    private unowned let services: MacServices
    @ObservationIgnored private let defaults = UserDefaults.standard
    private(set) var status = Status.idle
    private var latest: String?

    private static let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    init(services: MacServices) {
        self.services = services
        latest = defaults.string(forKey: "update.latest")
    }

    /// The newer version, if one is known.
    var available: String? { AppInfo.isAppStore ? nil : latest.flatMap { UpdateCheck.isNewer($0, than: Self.current) ? $0 : nil } }

    func start() {
        guard !AppInfo.isAppStore else { return }
        Task {
            while true {
                let last = defaults.object(forKey: "update.checked") as? Date
                let due = last.map { abs($0.timeIntervalSinceNow) >= 24 * 3600 } ?? true
                if services.settings.updateCheck, due { await check() }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        defaults.set(Date(), forKey: "update.checked")
        do {
            let version = try await UpdateCheck.latestVersion()
            let isNews = version != latest
            latest = version
            defaults.set(version, forKey: "update.latest")
            status = .upToDate
            if isNews, let available {
                services.island.toast(ToastMessage(icon: "arrow.down.circle.fill", title: String(localized: "Yeni sürüm: \(available)"), subtitle: AppInfo.name))
            }
        } catch {
            status = .failed
        }
    }

    func openDownloadPage() { NSWorkspace.shared.open(UpdateCheck.releasesPage) }
}
