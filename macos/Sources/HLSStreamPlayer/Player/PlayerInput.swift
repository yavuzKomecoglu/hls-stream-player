import AppKit
import AVKit
import SwiftUI

/// Transparent layer over the video that turns raw mouse / trackpad events into player gestures.
/// SwiftUI tap gestures cannot see scroll phases or pinches, and VLC's view swallows clicks otherwise.
struct PlayerInputCatcher: NSViewRepresentable {
    var onClick: () -> Void
    var onDoubleClick: () -> Void
    var onMouseMove: () -> Void
    var onScroll: (_ event: NSEvent) -> Void
    var onMagnify: (_ event: NSEvent) -> Void
    /// When true a drag moves the window (mini player).
    var dragsWindow: Bool
    var onWindowDragEnded: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.configure(self)
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.configure(self) }

    final class CatcherView: NSView {
        private var config: PlayerInputCatcher?
        private var pendingClick: DispatchWorkItem?
        private var downEvent: NSEvent?

        func configure(_ config: PlayerInputCatcher) { self.config = config }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        override func mouseMoved(with event: NSEvent) { config?.onMouseMove() }

        override func mouseDown(with event: NSEvent) {
            downEvent = event
        }

        override func mouseDragged(with event: NSEvent) {
            guard let config, config.dragsWindow, let window, let down = downEvent else { return }
            downEvent = nil
            pendingClick?.cancel()
            window.performDrag(with: down)
            config.onWindowDragEnded()
        }

        override func mouseUp(with event: NSEvent) {
            guard downEvent != nil else { return }
            downEvent = nil
            pendingClick?.cancel()
            if event.clickCount >= 2 {
                config?.onDoubleClick()
                return
            }
            // Wait for a possible second click so a double click does not also pause.
            let work = DispatchWorkItem { [weak self] in self?.config?.onClick() }
            pendingClick = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval * 0.8, execute: work)
        }

        override func scrollWheel(with event: NSEvent) { config?.onScroll(event) }
        override func magnify(with event: NSEvent) { config?.onMagnify(event) }
    }
}

/// Accumulates one trackpad gesture into discrete player actions.
struct ScrollGestureState {
    private var dx: CGFloat = 0
    private var dy: CGFloat = 0
    private var axis: Axis?
    private var firedChannel = false
    private var magnification: CGFloat = 0
    private var firedMagnify = false

    enum Axis { case horizontal, vertical }

    enum Action {
        case channel(next: Bool)
        case seek(Double)
        case volume(Int)
        case enterFullScreen, exitFullScreen
    }

    mutating func scroll(_ event: NSEvent, isLive: Bool) -> [Action] {
        if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty && !event.hasPreciseScrollingDeltas) {
            dx = 0; dy = 0; axis = nil; firedChannel = false
        }
        // Momentum after the fingers lift would zap through several channels.
        guard event.momentumPhase.isEmpty else { return [] }
        var deltaX = event.scrollingDeltaX, deltaY = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            // Mouse wheel: each notch is a volume step.
            return deltaY == 0 ? [] : [.volume(deltaY > 0 ? 5 : -5)]
        }
        if event.isDirectionInvertedFromDevice { deltaX = -deltaX; deltaY = -deltaY }
        dx += deltaX
        dy += deltaY
        if axis == nil, max(abs(dx), abs(dy)) > 6 { axis = abs(dx) > abs(dy) ? .horizontal : .vertical }

        switch axis {
        case .horizontal:
            if isLive {
                guard !firedChannel, abs(dx) > 70 else { return [] }
                firedChannel = true
                return [.channel(next: dx < 0)]
            }
            // 10 s per ~40 pt of travel.
            let steps = Int(dx / 40)
            guard steps != 0 else { return [] }
            dx -= CGFloat(steps) * 40
            return [.seek(Double(-steps) * 10)]
        case .vertical:
            let steps = Int(dy / 12)
            guard steps != 0 else { return [] }
            dy -= CGFloat(steps) * 12
            return [.volume(-steps * 2)]
        case nil:
            return []
        }
    }

    mutating func magnify(_ event: NSEvent) -> Action? {
        if event.phase == .began { magnification = 0; firedMagnify = false }
        magnification += event.magnification
        guard !firedMagnify, abs(magnification) > 0.18 else { return nil }
        firedMagnify = true
        return magnification > 0 ? .enterFullScreen : .exitFullScreen
    }
}

/// System AirPlay picker. Video can only go out through AVPlayer, so the stream is moved there just
/// before the route list opens.
struct AirPlayButton: NSViewRepresentable {
    let player: PlayerController

    func makeCoordinator() -> Coordinator { Coordinator(player: player) }

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = player.avPlayer
        picker.delegate = context.coordinator
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.white, for: .normal)
        picker.setRoutePickerButtonColor(.white, for: .active)
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        let player: PlayerController
        init(player: PlayerController) { self.player = player }

        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            MainActor.assumeIsolated { player.prepareForExternalPlayback() }
        }
    }
}
