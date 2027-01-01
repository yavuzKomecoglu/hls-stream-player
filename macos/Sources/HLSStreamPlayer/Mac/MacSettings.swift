import Foundation
import Observation

/// Switches for the Mac-specific extras (Settings › Mac Özellikleri), persisted in UserDefaults.
@MainActor
@Observable
final class MacSettings {
    static let shared = MacSettings()

    var notchIsland = MacSettings.bool("mac.notchIsland", true) { didSet { save("mac.notchIsland", notchIsland) } }
    var islandToasts = MacSettings.bool("mac.islandToasts", true) { didSet { save("mac.islandToasts", islandToasts) } }
    var menuBarIcon = MacSettings.bool("mac.menuBarIcon", true) { didSet { save("mac.menuBarIcon", menuBarIcon) } }
    var stayInMenuBar = MacSettings.bool("mac.stayInMenuBar", false) { didSet { save("mac.stayInMenuBar", stayInMenuBar) } }
    var globalHotKey = MacSettings.bool("mac.globalHotKey", true) { didSet { save("mac.globalHotKey", globalHotKey) } }
    var pauseOnLock = MacSettings.bool("mac.pauseOnLock", true) { didSet { save("mac.pauseOnLock", pauseOnLock) } }
    var newEpisodeAlerts = MacSettings.bool("mac.newEpisodeAlerts", true) { didSet { save("mac.newEpisodeAlerts", newEpisodeAlerts) } }
    /// iPhone / Apple Watch remote control over the local network.
    var remoteControl = MacSettings.bool("mac.remoteControl", true) { didSet { save("mac.remoteControl", remoteControl) } }
    var trackpadGestures = MacSettings.bool("mac.trackpadGestures", true) { didSet { save("mac.trackpadGestures", trackpadGestures) } }

    /// Page transitions and other in-app effects (Settings › Genel); see `motionEnabled`.
    var animations = MacSettings.bool("app.animations", true) { didSet { save("app.animations", animations) } }

    /// Daily look for a newer release on GitHub (Settings › Genel).
    var updateCheck = MacSettings.bool("app.updateCheck", true) { didSet { save("app.updateCheck", updateCheck) } }

    /// Set by the active Focus filter (not persisted: the system re-applies it).
    var focusMutesToasts = false
    var focusStartSection: LibrarySection?

    private init() {}

    nonisolated private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    private func save(_ key: String, _ value: Bool) { UserDefaults.standard.set(value, forKey: key) }
}
