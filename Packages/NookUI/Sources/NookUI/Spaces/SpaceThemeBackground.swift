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
    /// Albor (owner, 22 Dec 2026): the auto-open sidebar floats over the page, so its glass frosts the page
    /// under it, not the desktop behind the window.
    var overPage = false
    /// Albor (owner, 23 Dec 2026): the hidden row of tabs comes out over the toolbar, one flat colour with
    /// nothing in it to frost, so its card frosts the desktop, as the row itself does.
    var overBar = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.alborSystemScheme) private var systemScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nookSettings) private var settings
    // Legacy defaults for spaces that have not chosen their own glass style.
    @AppStorage("albor.glass.style") private var glassStyle = "frosted"
    @AppStorage("albor.glass.clear") private var glassClear = 0.4
    @AppStorage("albor.glass.grain") private var glassGrain = 0.0

    public init(theme: SpaceTheme?, accent: Color, isActive: Bool, blursBehind: Bool = true, overPage: Bool = false, overBar: Bool = false) {
        self.theme = theme
        self.accent = accent
        self.isActive = isActive
        self.blursBehind = blursBehind
        self.overPage = overPage
        self.overBar = overBar
    }

    /// Zigzag's grain at the slider's end: 0.18, "as much as reads as texture without becoming noise" (its
    /// `SpaceFrameView.setGrain`). Its tile is harder than Arc's, which `themeGrainOpacity` was set for.
    static let zigzagGrainStrength = 0.18
    /// The colourways' materials at the slider's end (owner, 22 Dec 2026): a clear weave, quiet behind titles.
    static let materialStrength = 0.2

    /// How strongly a theme's texture shows. A material is a little softer on a dark sidebar, unless the
    /// colourway is deep in both and was tuned that way.
    static func textureOpacity(_ theme: SpaceTheme, resolved: SpaceTheme.Resolved) -> Double {
        let most = resolved.overlay == .grain ? zigzagGrainStrength
            : resolved.overlay.isAlborMaterial ? materialStrength : NookDesign.Surface.themeGrainOpacity
        let soften = theme.alborColorway.map { !$0.whiteText && resolved.isDark } ?? false
        return resolved.grain * most * (soften ? 0.75 : 1)
    }

    private var translucent: Bool {
        blursBehind && Self.isGlass(theme, translucency: settings.themeTranslucency, reduceTransparency: reduceTransparency)
    }

    /// The most of the space's colour that lies on glass over a page (owner, 22 Dec 2026: always lighter there,
    /// so it reads as frosted whatever the Transparency slider says). The docked sidebar follows the slider.
    static let overPageTint = 0.32
    private func tint(_ opacity: Double) -> Double { overPage ? min(opacity, Self.overPageTint) : opacity }

    /// Whether a space's chrome is glass: its own choice, else the app's.
    public static func isGlass(_ theme: SpaceTheme?, translucency: Bool, reduceTransparency: Bool) -> Bool {
        (theme?.glassEnabled ?? translucency) && !reduceTransparency
    }

    /// Where the gradient starts and ends: along `angle` (0 left to right, 90 top to bottom) through the
    /// middle, or the old defaults when there is none.
    static func gradientEnds(angle: Double?, twoTone: Bool) -> (start: UnitPoint, end: UnitPoint) {
        guard let angle else { return twoTone ? (.topLeading, .bottomTrailing) : (.top, .bottom) }
        let a = angle * .pi / 180
        let dx = cos(a) / 2, dy = sin(a) / 2
        return (UnitPoint(x: 0.5 - dx, y: 0.5 - dy), UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
    }

    #if os(macOS)
    /// This fill as one flat colour, at its trailing side where the panels stand: what moves over a panel needs
    /// ground of its own for a moment (AlborSidePanelGround). On glass the desktop is only guessed at, as a
    /// middling one behind the frost.
    public static func flat(theme: SpaceTheme?, accent: Color, isActive: Bool, dark: Bool, systemDark: Bool, glass: Bool) -> NSColor {
        let defaults = UserDefaults.standard
        let liquidApp = defaults.string(forKey: "albor.glass.style") == "liquid"
        let frost = NSColor(white: dark ? 0.1 : 0.95, alpha: 1)
        guard let theme else {
            let clear = defaults.object(forKey: "albor.glass.clear") as? Double ?? 0.4
            var fill = NSColor.clear
            (NSAppearance(named: dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
                fill = NSColor(NookDesign.Surface.chrome(tint: accent, active: isActive)).usingColorSpace(.sRGB) ?? .windowBackgroundColor
            }
            return glass ? frost.usingColorSpace(.sRGB)?.blended(withFraction: 0.92 - 0.82 * clear, of: fill) ?? fill : fill
        }
        let resolved = theme.resolve(systemDark: systemDark, dimmed: !isActive)
        let ends = gradientEnds(angle: theme.angle, twoTone: theme.hasSecondColor)
        // How far along the gradient the middle of the trailing side lies.
        let dx = ends.end.x - ends.start.x, dy = ends.end.y - ends.start.y
        let along = min(1, max(0, ((0.9 - ends.start.x) * dx + (0.5 - ends.start.y) * dy) / max(0.001, dx * dx + dy * dy)))
        let stops = resolved.stops.map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
        guard let last = stops.last else { return frost }
        let place = along * Double(stops.count - 1), first = min(stops.count - 1, Int(place))
        let fill = first + 1 < stops.count ? stops[first].blended(withFraction: place - Double(first), of: stops[first + 1]) ?? last : last
        guard glass else { return fill }
        let coat = theme.alborTint(NookDesign.Surface.themeTintOpacity(intensity: theme.intensity), liquid: theme.liquidGlass ?? liquidApp, systemDark: systemDark)
        return NSColor(white: resolved.isDark ? 0.1 : 0.95, alpha: 1).usingColorSpace(.sRGB)?.blended(withFraction: coat, of: fill) ?? fill
    }
    #endif

    public var body: some View {
        if let theme {
            let systemDark = (systemScheme ?? colorScheme) == .dark
            let resolved = theme.resolve(systemDark: systemDark, dimmed: !isActive)
            let liquid = theme.liquidGlass ?? (glassStyle == "liquid")
            let twoTone = theme.hasSecondColor
            // Albor (15 Dec 2026, after Zigzag): the gradient runs along the theme's angle when it has one.
            let ends = Self.gradientEnds(angle: theme.angle, twoTone: twoTone)
            let coat = !translucent ? 1 : tint(theme.alborTint(NookDesign.Surface.themeTintOpacity(intensity: theme.intensity), liquid: liquid, systemDark: systemDark))
            LinearGradient(
                colors: resolved.stops.map(Color.init),
                startPoint: ends.start,
                endPoint: ends.end)
                // Intensity is how much of the desktop shows through, as in Arc.
                .opacity(coat)
                .background {
                    #if os(macOS)
                    if translucent { BehindWindowBlur(isDark: resolved.isDark, liquid: liquid, regular: theme.alborColorway != nil, overPage: overPage, overBar: overBar) }
                    #endif
                }
                .overlay {
                    // Only when there is grain: an overlay blend is its own compositing pass every
                    // frame the window redraws, invisible or not.
                    if resolved.grain > 0.001 {
                        // On frosted glass film grain thins with the colour it lies in, as Yab's does, so the frost
                        // stays clean. A woven material is the look itself and keeps its strength.
                        let thin = translucent && !liquid && !resolved.overlay.isAlborMaterial ? coat : 1
                        FilmGrain(opacity: Self.textureOpacity(theme, resolved: resolved) * thin, overlay: resolved.overlay, blend: .normal)
                    }
                }
        } else if translucent {
            // Albor: liquid glass for plain spaces too (EBrowse): the space colour at 62% over the
            // desktop, blurred by WindowServer.
            // Albor: the Transparency slider, from the space's colour on the glass to clear glass.
            NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
                .opacity(tint(0.92 - 0.82 * glassClear))
                #if os(macOS)
                .background { BehindWindowBlur(isDark: colorScheme == .dark, liquid: glassStyle == "liquid", overPage: overPage, overBar: overBar) }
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
    /// Regular rather than clear Liquid Glass: Apple's choice for a sidebar with text, and the colourways'.
    var regular = false
    var overPage = false
    var overBar = false

    var body: some View {
        if overBar {
            AlborFrost(isDark: isDark, veil: AlborFrost.cardVeil)
        } else if liquid, #available(macOS 26, *) {
            LiquidGlassFill(isDark: isDark, regular: regular || overPage)
        } else if overPage {
            // Regular: thinner ones wash out light titles over a white page, the sidebar material hides the page.
            Rectangle().fill(.regularMaterial).environment(\.colorScheme, isDark ? .dark : .light)
        } else {
            AlborFrost(isDark: isDark)
        }
    }
}

@available(macOS 26, *)
private struct LiquidGlassFill: NSViewRepresentable {
    let isDark: Bool
    let regular: Bool

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = regular ? .regular : .clear
        view.cornerRadius = 0
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        // Over a page, regular glass: clear glass leaves the page as sharp as the tab titles on it.
        let style: NSGlassEffectView.Style = regular ? .regular : .clear
        if view.style != style { view.style = style }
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
        modifier(SpaceThemeAppearance(theme: theme))
    }
}

extension EnvironmentValues {
    /// The appearance outside a space's chrome. A deep colourway forces light text in both appearances but is
    /// drawn deeper in dark, so it still has to know which one the Mac is in.
    @Entry public var alborSystemScheme: ColorScheme?
}

private struct SpaceThemeAppearance: ViewModifier {
    let theme: SpaceTheme?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.alborSystemScheme) private var systemScheme

    func body(content: Content) -> some View {
        content
            .transformEnvironment(\.colorScheme) { scheme in
                if theme?.alborColorway?.whiteText == true { scheme = .dark; return }
                switch theme?.mode {
                case .light?: scheme = .light
                case .dark?: scheme = .dark
                case .auto?, nil: break
                }
            }
            .environment(\.alborSystemScheme, systemScheme ?? colorScheme)
    }
}
