import AppKit
import CoreSpotlight
import StreamCore
import SwiftUI

@main
struct HLSStreamPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var services = MacServices.shared
    @State private var settings = MacSettings.shared

    private var model: AppModel { services.model }
    private var player: PlayerController { services.player }

    var body: some Scene {
        // A single main window (not a WindowGroup): links from widgets / Spotlight must not spawn new windows.
        Window("HLS Stream Player", id: "main") {
            ContentView()
                .environment(model)
                .environment(player)
                .frame(minWidth: 1000, minHeight: 640)
                .followsMotionSetting()
                .background(LaunchIntro())
        }
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("\(AppInfo.name) Hakkında") { AppInfo.showAboutPanel() }
            }
            CommandGroup(after: .newItem) {
                Button("Playlist Ekle…") { NotificationCenter.default.post(name: .showAddPlaylist, object: nil) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Playlist'i Yenile") { Task { await model.refresh() } }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.selectedSource == nil)
            }
            // No @AppStorage here: in the App struct every UserDefaults write re-evaluated the whole scene
            // and rebuilt the main menu, which looped while a large playlist was loading.
            CommandGroup(after: .sidebar) {
                Button("Kategori Sütununu Göster/Gizle") {
                    let defaults = UserDefaults.standard
                    defaults.set(!(defaults.object(forKey: "categoryRail.visible") as? Bool ?? true), forKey: "categoryRail.visible")
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                Button("Kategori Ara") {
                    services.showMain()
                    UserDefaults.standard.set(true, forKey: "categoryRail.visible")
                    // The column may only now be appearing; let it build before focusing its field.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        NotificationCenter.default.post(name: .focusCategorySearch, object: nil)
                    }
                }
                .keyboardShortcut("l", modifiers: .command)
                Button("İçerikte Ara") {
                    services.showMain()
                    NotificationCenter.default.post(name: .focusContentSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
                Divider()
            }
            CommandMenu("İzle") {
                Button("Hızlı Arama…") { services.palette.show() }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Çoklu İzleme") { services.showMultiview() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("TV Rehberi") { services.showGuide() }
                    .keyboardShortcut("g", modifiers: .command)
                Button("İzlemeye Devam Et") { services.resumeLatest() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                    .disabled(model.continueWatching.isEmpty)
                Divider()
                Button(player.isPlaying ? "Duraklat" : "Oynat") { player.togglePause() }
                    .disabled(player.current == nil)
                Button("Mini Oynatıcı") {
                    services.showPlayer()
                    NotificationCenter.default.post(name: .toggleMiniPlayer, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(player.current == nil)
                SleepTimerMenu(player: player)
            }
        }

        Window("Oynatıcı", id: "player") {
            PlayerView()
                .environment(model)
                .environment(player)
                .preferredColorScheme(.dark)
                .followsMotionSetting()
        }
        .defaultSize(width: 1280, height: 720)
        .windowStyle(.hiddenTitleBar)

        Window("Çoklu İzleme", id: "multiview") {
            MultiviewView()
                .environment(model)
                .frame(minWidth: 800, minHeight: 470)
                .followsMotionSetting()
        }
        .defaultSize(width: 1280, height: 760)

        MenuBarExtra(isInserted: $settings.menuBarIcon) {
            MenuBarView(services: services)
                .environment(model)
        } label: {
            Image(systemName: player.current != nil ? "play.tv.fill" : "play.tv")
        }
        .menuBarExtraStyle(.window)

        Settings {
            TabView {
                GeneralSettingsView()
                    .tabItem { Label("Genel", systemImage: "gearshape") }
                SettingsView()
                    .environment(model)
                    .tabItem { Label("Playlist'ler", systemImage: "list.bullet.rectangle") }
                PlaybackSettingsView()
                    .tabItem { Label("Oynatma", systemImage: "play.rectangle") }
                MacFeaturesSettings()
                    .tabItem { Label("Mac Özellikleri", systemImage: "macbook") }
                TVTransferSettingsView(controller: services.tvTransfer)
                    .tabItem { Label("TV", systemImage: "tv") }
                // For the iPhone and Apple Watch apps, which are not out yet.
                if !AppInfo.isAppStore {
                    SyncSettingsView(server: services.syncServer)
                        .tabItem { Label("iPhone ile Eşitle", systemImage: "iphone.and.arrow.forward") }
                    RemoteSettingsView(server: services.remoteServer)
                        .tabItem { Label("Kumanda", systemImage: "applewatch") }
                }
                AboutView()
                    .tabItem { Label("Hakkında", systemImage: "info.circle") }
            }
            .frame(width: 700, height: 460)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = AppLanguage.atLaunch
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        MainActor.assumeIsolated { MacServices.shared.start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated {
            let settings = MacSettings.shared
            return !(settings.stayInMenuBar && settings.menuBarIcon)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { MacServices.shared.showMain() } }
        return true
    }

    /// `hlsplayer://` links (widgets, menu bar, Shortcuts).
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls { MacServices.shared.handle(url: url) }
        }
    }

    /// Spotlight results and Handoff from the iPhone.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        MainActor.assumeIsolated {
            let services = MacServices.shared
            if userActivity.activityType == CSSearchableItemActionType,
               let id = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let item = SpotlightIndexer.item(fromIdentifier: id) {
                services.play(item)
                return true
            }
            if let (item, position) = HandoffPublisher.parse(userActivity) {
                services.play(item, startAt: position)
                return true
            }
            return false
        }
    }
}

extension Notification.Name {
    static let showAddPlaylist = Notification.Name("showAddPlaylist")
}

/// Starts playback, asking whether to resume when there is a saved position.
struct PlayAction {
    var handler: @MainActor (PlaylistItem, [PlaylistItem]) -> Void

    @MainActor func callAsFunction(_ item: PlaylistItem, in queue: [PlaylistItem]) { handler(item, queue) }
}

extension EnvironmentValues {
    @Entry var play = PlayAction { _, _ in }
}

/// Sleep timer choices, shared by the "İzle" menu and the menu bar.
struct SleepTimerMenu: View {
    let player: PlayerController

    var body: some View {
        Menu("Uyku Zamanlayıcısı") {
            Button("Kapalı") { player.sleepTimer = nil }
            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("\(minutes) dakika") { player.sleepTimer = .at(Date().addingTimeInterval(Double(minutes) * 60)) }
            }
            Button("İçerik bitince") { player.sleepTimer = .endOfItem }.disabled(player.isLive)
        }
        .disabled(player.current == nil)
    }
}
