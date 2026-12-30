import SwiftUI

/// In-app animations (Settings › Genel, on by default). macOS "Reduce Motion" switches them off as well.
/// Pages only fade and slide in; nothing waits for them and the old page is dropped at once, so a heavy page is
/// never drawn twice. The launch animation is separate, see `LaunchIntro`.
extension MacSettings {
    var motionEnabled: Bool { animations && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Fades and slides a page in when it appears.
private struct PageEntrance: ViewModifier {
    @State private var shown = !MacSettings.shared.motionEnabled

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(.easeOut(duration: 0.22)) { shown = true }
            }
    }
}

/// A short fade when `value` changes, for content that is replaced in place (another category).
private struct ChangeFade<Value: Equatable>: ViewModifier {
    let value: Value

    func body(content: Content) -> some View {
        if MacSettings.shared.motionEnabled {
            content.keyframeAnimator(initialValue: 1.0, trigger: value) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                MoveKeyframe(0.15)
                CubicKeyframe(1, duration: 0.2)
            }
        } else {
            content
        }
    }
}

/// Stops every SwiftUI animation below it (hover, player bars, lists…) while animations are switched off.
private struct MotionSetting: ViewModifier {
    func body(content: Content) -> some View {
        let enabled = MacSettings.shared.motionEnabled
        content.transaction { transaction in
            guard !enabled else { return }
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

extension View {
    func pageEntrance() -> some View { modifier(PageEntrance()) }
    func fadeOnChange(of value: some Equatable) -> some View { modifier(ChangeFade(value: value)) }
    func followsMotionSetting() -> some View { modifier(MotionSetting()) }
}
