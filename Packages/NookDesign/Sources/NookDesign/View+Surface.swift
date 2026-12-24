// Licensed under GPL-3.0. See LICENSE.
//
//  View+Surface.swift
//  Nook
//
//  The surface recipes every layer goes through. Nook draws no Liquid Glass: floating layers
//  are solid cards, sidebar chrome and rows are Surface fills.
//

import SwiftUI

private struct DefaultSpaceThemeKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// True while the chrome shows a space with no custom theme.
    var nookUsesDefaultSpaceTheme: Bool {
        get { self[DefaultSpaceThemeKey.self] }
        set { self[DefaultSpaceThemeKey.self] = newValue }
    }
}

public extension View {
    /// A soft page-frame shadow, drawn separately from live WebKit content.
    /// Removing the silhouette's fill keeps split gutters transparent to the window theme.
    func nookWebPageShadow<S: Shape>(in shape: S, enabled: Bool = true) -> some View {
        background {
            if enabled {
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 2)
                    .shadow(color: .black.opacity(0.08), radius: 1, x: 0, y: 0)
                    .overlay {
                        shape.fill(Color.black).blendMode(.destinationOut)
                    }
                    // Only the shadow is composited; the page and its video layers
                    // remain outside this group.
                    .compositingGroup()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A layer that floats over content. Albor (owner, 23 Dec 2026): regular Liquid Glass for
    /// anything that is up for a moment, as the toolbar panels; `thick` (frosted) for what is read
    /// with care: dialogs, password cards, tooltips.
    func nookFloatingSurface<S: InsettableShape>(in shape: S, thick: Bool = false) -> some View {
        modifier(AlborFloatingSurface(shape: shape, thick: thick))
    }

    /// Controls over video: a dark scrim, whatever the page or appearance.
    func nookMediaControl<S: Shape>(in shape: S) -> some View {
        background(shape.fill(NookDesign.Surface.mediaScrim))
    }

    /// Anything chosen from a set outside the tab list (Settings sidebar, library tabs, history):
    /// a solid raised fill and hairline, readable on plain backgrounds. Tab rows use
    /// `nookTabSurface`. Branch-free; the row applies its own `.raised` elevation.
    func nookRowSelection(_ isSelected: Bool, radius: CGFloat = NookDesign.Radius.md) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        return background(shape.fill(isSelected ? NookDesign.Surface.raised : .clear))
            .overlay(shape.strokeBorder(NookDesign.Surface.hairline.opacity(isSelected ? 1 : 0), lineWidth: NookDesign.Size.hairlineWidth))
    }

    /// A sidebar chrome control or group: history, sidebar and AI toggles, bottom bar buttons,
    /// search fields, filter chips. `tint` marks the chosen one of a set.
    /// Albor brand v2: a soft filled control in the space colour (see `AlborControlSurface`).
    func nookControlSurface<S: InsettableShape>(_ isOn: Bool = true, tint: Color? = nil, in shape: S) -> some View {
        modifier(AlborControlSurface(isOn: isOn, tint: tint, shape: shape))
    }
}

public extension NookDesign.Surface {
    /// Second-line text on `nookFloatingSurface`: the system's secondary grey is about 3.8:1 on light
    /// glass, under the brand's 4.5:1.
    static let glassSecondaryText = Color.primary.opacity(0.72)
}

/// A button's fill at rest. No button wears an outline (owner, 24 Dec 2026), so this alone has to set
/// it off from what it sits on.
public struct AlborButtonFill: ShapeStyle {
    public init() {}
    public func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        Color.primary.opacity(environment.colorScheme == .dark ? 0.14 : 0.09)
    }
}

public extension View {
    /// Frosted glass for a control that stays put: what lies behind it, blurred, with no edge line
    /// (owner, 24 Dec 2026: the new tab page's buttons and the empty favourites).
    /// `onChrome`: on the grey window chrome, where in light mode the frost has to be lighter, not darker.
    func nookFrostedControl<S: Shape>(onChrome: Bool = false, in shape: S) -> some View {
        modifier(AlborFrostedControl(onChrome: onChrome, shape: shape))
    }
}

private struct AlborFrostedControl<S: Shape>: ViewModifier {
    let onChrome: Bool
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background {
            if reduceTransparency {
                shape.fill(AlborButtonFill())
            } else {
                // The veil lifts it off flat ground, where a blur alone would not show.
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(scheme == .dark ? Color.white.opacity(0.1) : onChrome ? Color.white.opacity(0.5) : Color.black.opacity(0.07)))
            }
        }
    }
}

private struct AlborFloatingSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let thick: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var liquid: Bool {
        if #available(macOS 26, iOS 26, *) { !thick && !reduceTransparency } else { false }
    }

    func body(content: Content) -> some View {
        // The glass lies behind the content, not around it (see AlborTabSurface). It draws its own
        // edge and shadow.
        content
            .clipShape(shape)
            .background {
                if liquid, #available(macOS 26, iOS 26, *) {
                    // The toasts' scrim (AlborToastMetrics): bare glass turns mid-grey over a white page in
                    // dark, and the second line fell under 4.5:1.
                    shape.fill(scheme == .dark ? Color.black.opacity(0.6) : Color.white.opacity(0.62))
                        .glassEffect(.regular, in: shape)
                } else {
                    shape.fill(thick ? Material.thickMaterial : Material.regularMaterial)
                }
            }
            .overlay(shape.strokeBorder(NookDesign.Surface.glassEdge.opacity(liquid ? 0 : 1), lineWidth: NookDesign.Size.hairlineWidth)
                .allowsHitTesting(false))
            // Clear glass takes no clicks of its own: without this they'd fall through to the page.
            .contentShape(shape)
            .nookElevation(liquid ? .flat : .floating)
    }
}

/// Native tab interaction; Reduce Motion keeps the pressed card at its original scale.
public struct NookTabButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let onPress: (() -> Void)?

    /// `onPress` runs as the button goes down, ahead of the action on release.
    public init(onPress: (() -> Void)? = nil) { self.onPress = onPress }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? NookDesign.Tab.pressScale : 1)
            .animation(reduceMotion ? nil : NookDesign.Motion.quick, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { onPress?() } }
    }
}

/// A plain button that reports the press, so a favorite selects before the click ends.
public struct NookPressButtonStyle: ButtonStyle {
    private let onPress: () -> Void

    public init(onPress: @escaping () -> Void) { self.onPress = onPress }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { onPress() } }
    }
}

public extension View {
    /// Tab card shared by sidebar rows, split rows and native drag previews: the theme-tinted
    /// selection fill, a hover fill, and a continuous `Tab.radius` shape.
    func nookTabSurface(selected: Bool, hovered: Bool = false) -> some View {
        modifier(AlborTabSurface(selected: selected, hovered: hovered))
    }
}

/// The tab row's fill. Albor: Settings › Appearance › Liquid Glass tab puts the tab you're on
/// under a pane of Liquid Glass (macOS 26) that reacts to the pointer; otherwise the soft fill.
struct AlborTabSurface: ViewModifier {
    let selected: Bool
    let hovered: Bool
    @AppStorage("albor.tabs.liquid") private var liquid = true
    @Environment(\.alborTabSurfaceHidden) private var hidden

    func body(content: Content) -> some View {
        let selected = selected && !hidden
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        // The glass lies behind the row, not around it (as AlborToastStyle does): inside a glass effect
        // `.primary` and `.secondary` turn vibrant, and an AlborIcon drawn in them came out dark on dark.
        // Only the background changes with the choice. Two versions of the whole row made SwiftUI rebuild it on
        // the click that chose it, and the icon's click motion was thrown away after its first frame.
        content
            .clipShape(shape)
            .background {
                if liquid, selected, #available(macOS 26, iOS 26, *) {
                    Color.clear.glassEffect(.regular.interactive(), in: shape)
                } else {
                    shape.fill(selected ? NookDesign.Surface.selection : hovered ? NookDesign.Surface.fill : .clear)
                }
            }
            .contentShape(shape)
    }
}

extension EnvironmentValues {
    /// Albor brand v2: the current space's colour, for soft controls and the main action.
    /// Nil is a neutral space (the warm grey) or a private window.
    @Entry public var alborSpaceTint: Color? = nil
    /// Albor: the current space's main-action colour (its accent, deepened in light mode), for
    /// `Surface.action(accent:)`. The tint above is the chrome colour, which is pale in light mode
    /// and left white labels unreadable. Nil is a private window (the deep warm grey).
    @Entry public var alborSpaceAccent: Color? = nil
}

/// A soft filled control: the space colour 9% / 12% over the warm surface, a 22% hairline.
public struct AlborControlSurface<S: InsettableShape>: ViewModifier {
    let isOn: Bool
    let tint: Color?
    let shape: S
    @Environment(\.alborSpaceTint) private var spaceTint

    public init(isOn: Bool = true, tint: Color? = nil, shape: S) {
        self.isOn = isOn; self.tint = tint; self.shape = shape
    }

    public func body(content: Content) -> some View {
        #if os(macOS)
        let t = tint ?? spaceTint
        content.background {
            if isOn {
                shape.fill(NookDesign.Surface.control(tint: t))
                    .overlay(shape.strokeBorder(NookDesign.Surface.controlEdge(tint: t), lineWidth: NookDesign.Size.hairlineWidth))
            }
        }
        #else
        content.background(shape.fill(isOn ? NookDesign.Surface.fill : .clear))
        #endif
    }
}

extension EnvironmentValues {
    /// Albor: the sidebar is the narrow strip of site icons (Settings: drag it narrow).
    @Entry public var alborCompactSidebar = false
    /// Albor (top-tabs plan): the tabs sit in a row across the top, not in the sidebar.
    @Entry public var alborTabsAcross = false
    /// The open tab's surface is drawn by the row for now, while it reshapes into another space's tabs.
    @Entry public var alborTabSurfaceHidden = false
}
