// Adapted from Yab (Apache-2.0), Sources/Fast/ChatColumn.swift (Haze, haze, the New
// Project sheet's transition), a9cdf04. See ../NOTICE.
//
// The AI panel's own transitions, for what Albor shows beside or over it: Notes, the
// library's panel, a website in the panel. Under Reduce Motion they only fade, as Yab's do.

import AppKit
import SwiftUI
import YabDesign

@MainActor public enum YabPanelMotion {
    public static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// A panel coming in from its edge, or going back out, quicker.
    public static func panel(open: Bool) -> Animation? { still ? nil : open ? Motion.arrive : Motion.depart }
    /// A menu, a card, the second panel.
    public static var menu: Animation? { still ? nil : Motion.chatQuick }
    /// One screen of a panel giving way to another.
    public static var screen: Animation? { still ? nil : Motion.chatIn }
}

private struct YabGroundKey: EnvironmentKey { static let defaultValue: NSColor? = nil }
public extension EnvironmentValues {
    /// The colour the panel stands on, for what needs ground of its own over it: a note in flight, a form.
    var yabGround: NSColor? {
        get { self[YabGroundKey.self] }
        set { self[YabGroundKey.self] = newValue }
    }
}

private struct Haze: ViewModifier {
    var depth: CGFloat = 1
    var blur: CGFloat = 0
    var opacity: Double = 1

    func body(content: Content) -> some View {
        content
            .blur(radius: blur)
            .scaleEffect(depth)
            .opacity(opacity)
    }
}

@MainActor public extension AnyTransition {
    /// Two screens trading places: what goes is washed out in a strong blur within a few frames, so only what
    /// comes reads sharp. Behind, 0.97; in front, 1.03.
    static func yabHaze(depth: CGFloat) -> AnyTransition {
        if YabPanelMotion.still { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: Haze(depth: depth, blur: 8, opacity: 0), identity: Haze())
                .animation(Motion.chatIn.delay(0.05)),
            removal: .modifier(active: Haze(depth: depth, blur: 12, opacity: 0), identity: Haze())
                .animation(Motion.chatQuick)
        )
    }

    /// A menu hung from its button.
    static func yabMenu(anchor: UnitPoint) -> AnyTransition {
        if YabPanelMotion.still { return .opacity }
        return .opacity.combined(with: .offset(y: -4)).combined(with: .scale(scale: 0.98, anchor: anchor))
    }

    /// A form over the whole panel, out of its button in the head and back.
    static var yabSheet: AnyTransition {
        if YabPanelMotion.still { return .opacity }
        let button = UnitPoint(x: 0.8, y: 0.04)
        return .asymmetric(insertion: .scale(scale: 0.12, anchor: button).combined(with: .opacity),
                           removal: .scale(scale: 0.94, anchor: button).combined(with: .opacity))
    }
}

/// Yab's ChatCardPress (ChatZoom.swift): a card gives a little under the finger before what it holds flies out of it.
public struct YabCardPress: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !YabPanelMotion.still ? 0.97 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

/// A view kept there while another shows in its place (a website over the chat), with the same haze.
private struct Veil: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        let still = YabPanelMotion.still
        content
            .modifier(on ? Haze(depth: still ? 1 : 0.97, blur: still ? 0 : 12, opacity: 0) : Haze())
            .animation(on ? Motion.chatQuick : Motion.chatIn.delay(0.05), value: on)
            .allowsHitTesting(!on)
    }
}

public extension View {
    func yabVeiled(_ on: Bool) -> some View { modifier(Veil(on: on)) }
}
