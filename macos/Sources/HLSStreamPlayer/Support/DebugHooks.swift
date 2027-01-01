#if DEBUG
import AppKit
import StreamCore
import SwiftUI

/// Development-only automation, driven by environment variables:
/// - `HSP_AUTOPLAY=<name substring>` starts playing the first matching item after launch.
/// - `HSP_SHOW_ADD=1` opens the add-playlist sheet; `HSP_SECTION=live|movies|series|…` picks the start section.
/// - `HSP_SEARCH=<text>` types into the search after launch; `HSP_CATEGORY=<name>|all` selects a category.
/// - `HSP_ROUTE=series|movie|moviecat` opens a detail page; `HSP_PLAYER_UI=1` drives the player's list and full screen.
/// - `HSP_NEXT_DEMO=1` plays the first "Continue Watching" episode and walks through the "Next Episode" button
///   (needs a show with 40-second test episodes S01E01, S01E02 and S02E01).
/// - `HSP_PERF=1` logs library load time, memory footprint and main-thread stalls.
/// - `HSP_SNAPSHOT_DIR=<dir>` writes PNG snapshots of every window a few times after launch,
///   which works without Screen Recording permission.
@MainActor
enum DebugHooks {
    static func run(model: AppModel, player: PlayerController, openWindow: OpenWindowAction, navigate: @escaping (Route) -> Void) {
        let env = ProcessInfo.processInfo.environment
        setvbuf(stdout, nil, _IOLBF, 0)  // line-buffered, so logs survive when the process is killed
        if let query = env["HSP_AUTOPLAY"] {
            Task {
                while model.library == nil { try? await Task.sleep(for: .milliseconds(200)) }
                let lib = model.library!
                var all = lib.allLive + lib.allMovies + lib.allSeries.flatMap(\.allEpisodes)
                if !all.contains(where: { $0.name.localizedStandardContains(query) }),
                   let show = lib.allSeries.first(where: { $0.name.localizedStandardContains(query) }) {
                    let loaded = try? await model.loadEpisodes(for: show)
                    print("[debug] series \(show.name): \(loaded?.seasons.count ?? -1) seasons, \(loaded?.episodeCount ?? -1) episodes")
                    all = loaded?.allEpisodes ?? []
                }
                guard let item = all.first(where: { $0.name.localizedStandardContains(query) }) ?? (all.count < 50 ? all.first : nil) else {
                    print("[debug] autoplay: no match for \(query)")
                    return
                }
                print("[debug] autoplay: \(item.name) [\(item.type)] \(item.url)")
                player.open(item, queue: [item])
                openWindow(id: "player")
                var last: PlayerController.State?
                for _ in 0..<60 {
                    if player.state != last {
                        print("[debug] \(Date().timeIntervalSince1970) state=\(player.state) engine=\(player.engine) t=\(player.time)")
                        last = player.state
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                }
                print("[debug] time=\(player.time) duration=\(player.duration) audio=\(player.audioTracks.map(\.name))")
            }
        }
        if env["HSP_PERF"] != nil {
            Task {
                let start = Date()
                while model.library == nil { try? await Task.sleep(for: .milliseconds(20)) }
                let lib = model.library!
                print(String(format: "[debug] library ready after %.2fs: live %d, vod %d, series %d, footprint %.0f MB",
                             Date().timeIntervalSince(start), lib.allLive.count, lib.allMovies.count, lib.allSeries.count, footprintMB()))
                // Main-thread responsiveness: how late do 50 ms ticks fire while the UI renders the lists?
                var worst = 0.0
                for _ in 0..<60 {
                    let t = Date()
                    try? await Task.sleep(for: .milliseconds(50))
                    worst = max(worst, Date().timeIntervalSince(t) - 0.05)
                }
                print(String(format: "[debug] worst main-thread stall: %.0f ms, footprint %.0f MB", worst * 1000, footprintMB()))
            }
        }
        if let route = env["HSP_ROUTE"] {
            Task {
                while model.library == nil { try? await Task.sleep(for: .milliseconds(100)) }
                let lib = model.library!
                switch route {
                case "series": if let s = lib.series.first?.series.first(where: { $0.backdrop != nil }) ?? lib.allSeries.first { navigate(.series(s)) }
                case "movie": if let m = lib.allMovies.first { navigate(.movie(m)) }
                case "moviecat": if let c = lib.movies.first { navigate(.movieCategory(c.name)) }
                default: break
                }
            }
        }
        if env["HSP_PLAYER_UI"] != nil {
            // Exercises the player chrome: opens the channel list, then full screen, and reports the window state.
            Task {
                try? await Task.sleep(for: .seconds(4))
                NotificationCenter.default.post(name: .debugToggleQueue, object: nil)
                try? await Task.sleep(for: .seconds(2))
                NotificationCenter.default.post(name: .debugToggleFullScreen, object: nil)
                try? await Task.sleep(for: .seconds(3))
                let playerWindow = NSApp.windows.first { $0.title == player.current?.name || $0.identifier?.rawValue.contains("player") == true }
                print("[debug] player window fullscreen: \(playerWindow?.styleMask.contains(.fullScreen) ?? false) frame=\(playerWindow.map { NSStringFromRect($0.frame) } ?? "-")")
                NotificationCenter.default.post(name: .debugToggleFullScreen, object: nil)
                try? await Task.sleep(for: .seconds(2))
                print("[debug] after second toggle fullscreen: \(playerWindow?.styleMask.contains(.fullScreen) ?? false)")
            }
        }
        if env["HSP_NEXT_DEMO"] != nil {
            Task {
                while model.library == nil { try? await Task.sleep(for: .milliseconds(200)) }
                guard let first = model.continueWatching.first else { print("[debug] next: nothing to continue"); return }
                @MainActor func log(_ step: String) {
                    let prompt = player.nextPrompt.map { "\($0.episode.episodeCode) \($0.countdown.map { String(Int($0)) } ?? "-")" } ?? "none"
                    print("[debug] next: \(step): \(player.current?.episodeCode ?? "-") \(player.state) t=\(Int(player.time)) queue=\(player.queue.count) prompt=\(prompt)")
                }
                @MainActor func playing(seek: Double) async {
                    for _ in 0..<60 where !(player.state == .playing && player.isSeekable && player.duration > 0) { try? await Task.sleep(for: .milliseconds(200)) }
                    try? await Task.sleep(for: .seconds(1))
                    player.seek(to: seek)
                    try? await Task.sleep(for: .seconds(2))
                }
                openWindow(id: "player")
                try? await Task.sleep(for: .seconds(2))
                player.open(first, queue: model.queue(for: first), startAt: model.resumePosition(for: first))
                await playing(seek: 20); log("middle")
                await playing(seek: 31); log("near the end")
                try? await Task.sleep(for: .seconds(1))
                player.playNext()
                print("[debug] next: skipped one finished=\(model.userState.history.first { $0.item.stateKey == first.stateKey }?.finished ?? false) resume=\(model.resumePosition(for: first) ?? -1)")
                await playing(seek: 33); log("season's last episode")
                try? await Task.sleep(for: .seconds(9)); log("after its end")
                await playing(seek: 34); log("final episode")
                try? await Task.sleep(for: .seconds(8)); log("after the final episode")
                player.open(first, queue: model.queue(for: first))
                await playing(seek: 33); log("again"); player.dismissNext(); log("dismissed")
                try? await Task.sleep(for: .seconds(10)); log("dismissed, after its end")
                player.open(first, queue: model.queue(for: first))
                player.sleepTimer = .endOfItem
                await playing(seek: 33); log("sleep timer")
                try? await Task.sleep(for: .seconds(9)); log("sleep timer, after its end")
            }
        }
        if env["HSP_CLOSE_PLAYER"] != nil {
            // Closes the player window mid-playback and reports whether playback really stopped.
            Task {
                try? await Task.sleep(for: .seconds(6))
                let playerWindow = NSApp.windows.first { $0.isVisible && $0.title == (player.current?.name ?? "") }
                print("[debug] before close: state=\(player.state) time=\(player.time) window=\(playerWindow != nil)")
                playerWindow?.performClose(nil)
                try? await Task.sleep(for: .seconds(3))
                print("[debug] after close: state=\(player.state) current=\(player.current?.name ?? "nil") engineTime=\(player.time)")
            }
        }
        if let steps = env["HSP_MAC_DEMO"] {
            // Mac extras walkthrough with a public Apple test stream: island, toast, palette, mini player, multiview.
            Task {
                let demo = (1...3).map { n in
                    PlaylistItem(id: "demo\(n)", name: "Demo Kanal \(n)",
                                 url: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!,
                                 logo: URL(string: "https://i.imgur.com/8FO41es.png"), group: "Test", type: .live)
                }
                let services = MacServices.shared
                if let limit = env["HSP_MAX_CONN"].flatMap(Int.init) { services.multiview.connectionLimit = { limit } }
                for step in steps.split(separator: ",") {
                    try? await Task.sleep(for: .seconds(3))
                    print("[debug] demo step \(step)")
                    switch step {
                    case "play": player.open(demo[1], queue: demo); openWindow(id: "player")
                    case "island": services.island.debugExpand()
                    case "collapse": services.island.collapse()
                    case "toast": services.island.toast(ToastMessage(icon: "sparkles.tv.fill", title: "Demo Dizi", subtitle: "2 yeni bölüm yayında"))
                    case "palette": services.palette.show()
                    case "hide": services.palette.hide()
                    case "mini": NotificationCenter.default.post(name: .toggleMiniPlayer, object: nil)
                    case "multi": services.multiview.add(demo[0]); services.multiview.add(demo[2]); services.showMultiview()
                    case "sleep": player.sleepTimer = .at(Date().addingTimeInterval(1800))
                    default: break
                    }
                }
            }
        }
        if env["HSP_SYNC_SELFTEST"] != nil {
            // Syncs the app with itself over Bonjour + TLS-PSK (merging identical data changes nothing).
            Task {
                let server = MacServices.shared.syncServer
                server.start()
                let client = LocalSyncClient()
                client.startBrowsing()
                for _ in 0..<40 where client.peers.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
                print("[debug] sync peers: \(client.peers.map(\.name))")
                guard let peer = client.peers.first else { return }
                await client.sync(with: peer, code: "000000", model: model)
                print("[debug] sync wrong code: \(client.status)")
                await client.sync(with: peer, code: server.code, model: model)
                print("[debug] sync client: \(client.status)")
                print("[debug] sync server: \(server.status)")
                server.stop()
            }
        }
        if env["HSP_TV_TRANSFER"] != nil {
            let transfer = MacServices.shared.tvTransfer
            transfer.start()
            print("[debug] TV transfer code: \(transfer.code)")
            fflush(stdout)
        }
        if env["HSP_SHOW_ADD"] != nil {
            NotificationCenter.default.post(name: .showAddPlaylist, object: nil)
        }
        if let dir = env["HSP_SNAPSHOT_DIR"] {
            Task {
                let delays = (env["HSP_SNAPSHOT_AT"] ?? "3,9").split(separator: ",").compactMap { Int($0) }
                var elapsed = 0
                for delay in delays {
                    try? await Task.sleep(for: .seconds(delay - elapsed))
                    elapsed = delay
                    for (i, window) in NSApp.windows.enumerated() where window.isVisible {
                        guard let view = window.contentView?.superview ?? window.contentView,
                              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                        view.cacheDisplay(in: view.bounds, to: rep)
                        let url = URL(fileURLWithPath: dir).appendingPathComponent("t\(delay)-w\(i).png")
                        try? rep.representation(using: .png, properties: [:])?.write(to: url)
                        print("[debug] snapshot \(url.path)")
                    }
                }
            }
        }
    }
}
extension Notification.Name {
    static let debugToggleFullScreen = Notification.Name("debugToggleFullScreen")
    static let debugToggleQueue = Notification.Name("debugToggleQueue")
}

private func footprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
}
#endif
