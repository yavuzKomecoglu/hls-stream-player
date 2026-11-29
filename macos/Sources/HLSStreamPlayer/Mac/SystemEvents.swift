import AppKit

/// Pauses when the screen locks, the lid closes or the Mac sleeps, and picks up again afterwards
/// (movies continue where they were, live channels reconnect).
@MainActor
final class SystemEvents {
    private unowned let services: MacServices
    private var tokens: [NSObjectProtocol] = []

    init(services: MacServices) {
        self.services = services
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        observe(workspace, NSWorkspace.willSleepNotification, pause: true)
        observe(workspace, NSWorkspace.screensDidSleepNotification, pause: true)
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, pause: true)
        observe(distributed, Notification.Name("com.apple.screenIsLocked"), pause: true)
        observe(workspace, NSWorkspace.didWakeNotification, pause: false)
        observe(workspace, NSWorkspace.screensDidWakeNotification, pause: false)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, pause: false)
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked"), pause: false)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, pause: Bool) {
        tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handle(pause: pause) }
        })
    }

    private func handle(pause: Bool) {
        guard services.settings.pauseOnLock else { return }
        if pause {
            services.player.pauseForSystem()
            services.multiview.pauseAll()
        } else {
            // The screen wakes before it unlocks; wait for the session to be usable again.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if CGSessionCopyCurrentDictionary().flatMap({ ($0 as NSDictionary)["CGSSessionScreenIsLocked"] as? Bool }) == true { return }
                services.player.resumeAfterSystem()
                services.multiview.resumeAll()
            }
        }
    }
}
