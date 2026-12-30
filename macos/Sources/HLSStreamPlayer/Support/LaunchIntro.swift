import AppKit
import SwiftUI

/// The launch animation: the app icon pops up over the first window and flies towards the viewer (0.7 s).
///
/// It is made of Core Animation layers above the window's content, not of SwiftUI views: the render server plays
/// it, so it stays smooth while the main thread builds the library, and the app underneath loads as if it were
/// not there. Clicks go through it. Shown once per launch, not when the window is reopened.
struct LaunchIntro: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Anchor() }
    func updateNSView(_ view: NSView, context: Context) {}

    /// Finds the window before it is first drawn, so the app never flashes before the animation.
    private final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { IntroView.playOnce(in: window) }
        }
    }
}

private final class IntroView: NSView {
    private static var played = false

    private let backdrop = CALayer()
    private let ring = CAShapeLayer()
    private let icon = CALayer()
    private var observer: NSObjectProtocol?
    private var started = false

    static func playOnce(in window: NSWindow) {
        guard !played else { return }
        played = true
        // The frame view also covers the toolbar, which would otherwise show on top of the animation.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let frameView = window.contentView?.superview, let image = iconImage() else { return }
        let intro = IntroView(frame: frameView.bounds, image: image)
        frameView.addSubview(intro, positioned: .above, relativeTo: nil)
        intro.startWhenVisible(window)
    }

    /// The icon file itself: `applicationIconImage` may come with a system-drawn frame around it.
    private static func iconImage() -> CGImage? {
        let file = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:))
        var rect = CGRect(x: 0, y: 0, width: 512, height: 512)
        return (file ?? NSApp.applicationIconImage)?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private init(frame: NSRect, image: CGImage) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        backdrop.backgroundColor = CGColor(red: 0.031, green: 0.031, blue: 0.047, alpha: 1)

        let size: CGFloat = 168
        icon.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        icon.contents = image
        // The file's outer edge is white; cut it off and round the corners here.
        icon.contentsRect = CGRect(x: 0.026, y: 0.026, width: 0.948, height: 0.948)
        icon.cornerRadius = size * 0.253
        icon.cornerCurve = .continuous
        icon.masksToBounds = true

        ring.bounds = icon.bounds
        ring.path = CGPath(ellipseIn: icon.bounds, transform: nil)
        ring.fillColor = nil
        ring.strokeColor = CGColor(red: 0.59, green: 0.51, blue: 1, alpha: 0.8)
        ring.lineWidth = 2
        ring.opacity = 0

        backdrop.addSublayer(ring)
        backdrop.addSublayer(icon)
        layer?.addSublayer(backdrop)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        icon.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.position = icon.position
        CATransaction.commit()
    }

    /// Animations of a window that is not on screen yet would already run; wait until it is.
    private func startWhenVisible(_ window: NSWindow) {
        if window.occlusionState.contains(.visible) { start(); return }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.window?.occlusionState.contains(.visible) == true { self?.start() }
            }
        }
        // Opened behind other windows or on another Space: do not leave it covering the app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            if let self, !self.started { self.finish() }
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.finish() }

        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.6, 1.06, 0.94, 2.4]
        scale.keyTimes = [0, 0.3, 0.52, 1]
        scale.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
                                 CAMediaTimingFunction(name: .easeIn)]
        add(scale, to: icon, duration: 0.7)
        add(fade(from: 0, to: 1), to: icon, duration: 0.12)

        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.8
        grow.toValue = 3.2
        grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        add(grow, to: ring, duration: 0.5, delay: 0.2)
        add(fade(from: 0.9, to: 0), to: ring, duration: 0.5, delay: 0.2, fill: .forwards)

        add(fade(from: 1, to: 0), to: backdrop, duration: 0.28, delay: 0.42)
        CATransaction.commit()
    }

    private func fade(from: Float, to: Float) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        return animation
    }

    private func add(_ animation: CAAnimation, to layer: CALayer, duration: Double, delay: Double = 0, fill: CAMediaTimingFillMode = .both) {
        animation.duration = duration
        animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        animation.fillMode = fill
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: nil)
    }

    private func finish() {
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        removeFromSuperview()
    }
}
