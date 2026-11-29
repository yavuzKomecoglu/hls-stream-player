import Foundation
import StreamCore

/// Advertises what is playing as a Handoff activity, so the iPhone app can continue it at the same second
/// (and the other way round; the receiving side is in `AppDelegate`). The item travels in the activity, so the
/// other device does not need the same playlist selected — only the same account.
@MainActor
final class HandoffPublisher {
    static let activityType = "com.hlsstreamplayer.watch"

    private let player: PlayerController
    private var activity: NSUserActivity?
    private var itemID: String?
    private var lastPush = Date.distantPast

    init(player: PlayerController) {
        self.player = player
    }

    func start() {
        player.observers.append { [weak self] in self?.update() }
    }

    private func update() {
        guard let item = player.current, player.state != .idle else {
            if activity != nil {
                activity?.invalidate()
                activity = nil
                itemID = nil
            }
            return
        }
        if item.id != itemID {
            activity?.invalidate()
            let activity = NSUserActivity(activityType: Self.activityType)
            activity.title = item.type == .series ? (item.seriesName ?? item.name) : item.name
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            activity.userInfo = Self.userInfo(item, position: player.isLive ? nil : player.time)
            activity.becomeCurrent()
            self.activity = activity
            itemID = item.id
            lastPush = Date()
        } else if !player.isLive, Date().timeIntervalSince(lastPush) > 10 {
            // Updated directly on the main actor (the save delegate callback runs on a background queue).
            activity?.addUserInfoEntries(from: Self.userInfo(item, position: player.time))
            lastPush = Date()
        }
    }

    static func userInfo(_ item: PlaylistItem, position: Double?) -> [String: Any] {
        var info: [String: Any] = ["item": ItemLink.encode(item)]
        if let position { info["position"] = position }
        return info
    }

    static func parse(_ activity: NSUserActivity) -> (PlaylistItem, Double?)? {
        guard activity.activityType == activityType, let text = activity.userInfo?["item"] as? String,
              let item = ItemLink.decode(text) else { return nil }
        return (item, activity.userInfo?["position"] as? Double)
    }
}
