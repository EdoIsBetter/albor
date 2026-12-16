// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceThemeBackground.swift
//  NookUI
//
//  The window and sidebar fill for a space: its theme when it has one, else the accent gradient.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore

public struct SpaceChromeBackground: View {
    let theme: SpaceTheme?
    let accent: Color
    let isActive: Bool
    /// Off for small previews: each live behind-window blur is a WindowServer layer of its own.
    var blursBehind = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nookSettings) private var settings
    // Legacy defaults for spaces that have not chosen their own glass style.
    @AppStorage("albor.glass.style") private var glassStyle = "frosted"
    @AppStorage("albor.glass.clear") private var glassClear = 0.4
    @AppStorage("albor.glass.grain") private var glassGrain = 0.0

    public init(theme: SpaceTheme?, accent: Color, isActive: Bool, blursBehind: Bool = true) {
        self.theme = theme
        self.accent = accent
        self.isActive = isActive
        self.blursBehind = blursBehind
    }

    /// Zigzag's grain at the slider's end: 0.18, "as much as reads as texture without becoming noise" (its
    /// `SpaceFrameView.setGrain`). Its tile is harder than Arc's, which `themeGrainOpacity` was set for.
    static let zigzagGrainStrength = 0.18

    private var translucent: Bool { blursBehind && (theme?.glassEnabled ?? settings.themeTranslucency) && !reduceTransparency }

    /// Where the gradient starts and ends: along `angle` (0 left to right, 90 top to bottom) through the
    /// middle, or the old defaults when there is none.
    static func gradientEnds(angle: Double?, twoTone: Bool) -> (start: UnitPoint, end: UnitPoint) {
        guard let angle else { return twoTone ? (.topLeading, .bottomTrailing) : (.top, .bottom) }
        let a = angle * .pi / 180
        let dx = cos(a) / 2, dy = sin(a) / 2
        return (UnitPoint(x: 0.5 - dx, y: 0.5 - dy), UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
    }

    public var body: some View {
        if let theme {
            let resolved = theme.resolve(systemDark: colorScheme == .dark, dimmed: !isActive)
            let twoTone = theme.hasSecondColor
            // Albor (15 Dec 2026, after Zigzag): the gradient runs along the theme's angle when it has one.
            let ends = Self.gradientEnds(angle: theme.angle, twoTone: twoTone)
            LinearGradient(
                colors: resolved.stops.map(Color.init),
                startPoint: ends.start,
                endPoint: ends.end)
                // Intensity is how much of the desktop shows through, as in Arc.
                .opacity(!translucent ? 1 : NookDesign.Surface.themeTintOpacity(intensity: theme.intensity))
                .background {
                    #if os(macOS)
                    if translucent { BehindWindowBlur(isDark: resolved.isDark, liquid: theme.liquidGlass ?? (glassStyle == "liquid")) }
                    #endif
                }
                .overlay {
                    // Only when there is grain: an overlay blend is its own compositing pass every
                    // frame the window redraws, invisible or not.
                    if resolved.grain > 0.001 {
                        FilmGrain(opacity: resolved.grain * (resolved.overlay == .grain ? Self.zigzagGrainStrength : NookDesign.Surface.themeGrainOpacity), overlay: resolved.overlay, blend: .normal)
                    }
                }
        } else if translucent {
            // Albor: liquid glass for plain spaces too (EBrowse): the space colour at 62% over the
            // desktop, blurred by WindowServer.
            // Albor: the Transparency slider, from the space's colour on the glass to clear glass.
            NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
                .opacity(0.92 - 0.82 * glassClear)
                #if os(macOS)
                .background { BehindWindowBlur(isDark: colorScheme == .dark, liquid: glassStyle == "liquid") }
                #endif
                .overlay {
                    if glassGrain > 0.001 {
                        FilmGrain(opacity: glassGrain * NookDesign.Surface.themeGrainOpacity, overlay: .grain, blend: .normal)
                    }
                }
        } else {
            NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
        }
    }
}

#if os(macOS)
/// The desktop, blurred, behind a themed space's chrome. WindowServer does the blur, and only
/// themed spaces pay for it; a space without a theme keeps the flat gradient.
private struct BehindWindowBlur: View {
    let isDark: Bool
    /// Albor: Glass style › Liquid Glass (macOS 26's NSGlassEffectView); frosted otherwise.
    var liquid = false

    var body: some View {
        if liquid, #available(macOS 26, *) {
            LiquidGlassFill(isDark: isDark)
        } else {
            FrostedFill(isDark: isDark)
        }
    }
}

private struct FrostedFill: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        // Inactive windows go flat gray, which is the dimming the chrome wants anyway.
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        // A theme's forced light or dark mode has to reach the material too.
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

@available(macOS 26, *)
private struct LiquidGlassFill: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .clear
        view.cornerRadius = 0
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}
#endif

extension Color {
    init(_ rgb: ThemeRGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

extension View {
    /// Forces the theme's light or dark appearance on the chrome it wraps. Pages are not
    /// wrapped: a site keeps following the system, as in Arc.
    public func spaceThemeAppearance(_ theme: SpaceTheme?) -> some View {
        transformEnvironment(\.colorScheme) { scheme in
            switch theme?.mode {
            case .light?: scheme = .light
            case .dark?: scheme = .dark
            case .auto?, nil: break
            }
        }
    }
}
