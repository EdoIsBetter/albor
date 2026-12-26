// Licensed under GPL-3.0. See LICENSE.
//
//  NookDesign.swift
//  Nook
//
//  Single source of truth for radii, spacing, sizes, type, motion,
//  surfaces, and elevation. No literal radius, font size, shadow, or
//  animation duration may appear in the UI layer outside this file.
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public enum NookDesign {

    // MARK: - Radius (all continuous / squircle)

    public enum Radius {
        public static let xs: CGFloat = 4      // favicon
        public static let sm: CGFloat = 6      // icon button, menu item, small chip
        public static let md: CGFloat = 12     // Albor (was 8): rows, as the tab row: 20 card − 8 inset
        public static let control: CGFloat = 14 // Albor brand v2: soft filled controls (fields, panel rows, tiles)
        public static let lg: CGFloat = 12     // essentials tile, card, settings group
        public static let xl: CGFloat = 16     // dialog, toast
        public static let xxl: CGFloat = 24    // command palette
        /// The website frame. Concentric with the macOS window corner (about 22) across the 8pt inset.
        public static let page: CGFloat = 20  // Albor: first-level card radius R (floating panels, dialogs)
        /// Albor (owner, 19 Dec 2026): the page card inside the window, concentric with the window's
        /// own corner: the window measures 17 (continuous), the card sits 6 inside it, 17 − 6 = 11.
        /// Checked: at 11 the gap stays 5.92–6.01 pt all round the bend; at 10 it thinned to 5.6.
        public static let card: CGFloat = 11

        public static func shape(_ radius: CGFloat) -> RoundedRectangle {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
        }
    }

    // MARK: - Spacing

    public enum Spacing {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 8
        public static let lg: CGFloat = 12
        public static let xl: CGFloat = 16
        public static let xxl: CGFloat = 20
        public static let xxxl: CGFloat = 24

        public static let sidebarInset: CGFloat = 6     // Albor (owner, 12 Dec 2026): Dia's, was 8
        public static let favoriteGap: CGFloat = 6     // between favorite tiles (Dia's, was 8)
        public static let rowGap: CGFloat = 2
        public static let sectionGap: CGFloat = 12  // Albor: tiles → title → tabs
        public static let rowPadding: CGFloat = 8
        #if os(iOS)
        // Depth 5 at 20 would eat 100 of a 390pt phone row.
        public static let folderIndent: CGFloat = 16
        #else
        public static let folderIndent: CGFloat = 20
        #endif
        public static let sidebarTop: CGFloat = 49     // Albor (owner, 12 Dec 2026): Dia's; 16 below the lights (19–33), which share the toolbar's centre line
        public static let trafficLights: CGFloat = 88  // leading space the traffic lights take in the title row
        public static let titleFade: CGFloat = 20      // trailing fade on long row titles
    }

    // MARK: - Browser Frame

    public enum Chrome {
        /// Window inset around web content (20px on Retina).
        public static let pageInset: CGFloat = 6  // Albor: window gap G (12 → 6 for the one-card layout, plan §9)
        public static let splitGap: CGFloat = pageInset
    }

    // MARK: - Size

    public enum Size {
        #if os(iOS)
        public static let row: CGFloat = 44
        #else
        public static let row: CGFloat = 32
        #endif
        public static let iconButton: CGFloat = 28
        public static let panelRow: CGFloat = 40   // Albor brand v2: a row in a panel (Create a Space, settings pop-ups)
        public static let favoriteTile: CGFloat = 41   // Albor (owner, 12 Dec 2026): Dia's tile height (was 44, 48 before that)
        public static let favoriteBorder: CGFloat = 2  // the selected favorite's edge
        public static let favoriteGlowScale: CGFloat = 2   // pixels per point of the blurred favicon behind a tile
        public static let favoriteGlowBlur: CGFloat = 0.25 // its blur radius as a fraction of the tile
        public static let themeKnob: CGFloat = 56      // the theme editor's noise knob
        public static let favicon: CGFloat = 16
        public static let essentialsTile: CGFloat = 44
        public static let essentialsFavicon: CGFloat = 20
        public static let navRow: CGFloat = 28
        #if os(iOS)
        // The floating bar's control row. 50 clears the 44pt touch minimum with
        // room for the field's own inset.
        public static let bottomBar: CGFloat = 50
        #else
        public static let bottomBar: CGFloat = 28  // Albor: one 28pt footer button tall
        #endif
        public static let spaceIcon: CGFloat = 14      // switcher and header symbol
        public static let rowGlyph: CGFloat = 13       // inline glyphs in a row: audio, lock, chevron
        public static let rowButton: CGFloat = 20      // hover-only close/unload button in a row
        public static let cornerButton: CGFloat = 14   // button tucked into a tile corner, kept off the tile's centre
        public static let hairlineWidth: CGFloat = 1   // 1pt rule
        public static let loadBar: CGFloat = 2         // page load progress along the top of Peek and the mini window
        public static let waveAmplitude: CGFloat = 3   // peak of the separator's working wave
        public static let waveLength: CGFloat = 56     // one full cycle of that wave
        public static let dropTail: CGFloat = 100      // empty drop target height below the last row
        public static let dialogMaxWidth: CGFloat = 500
        public static let chromeControl: CGFloat = 36  // title row, URL bar and search field height
        public static let pipSkip: CGFloat = 48        // PiP skip buttons, as in the system PiP window
        public static let pipPlay: CGFloat = 64        // PiP play/pause, as in the system PiP window
        public static let pipScrub: CGFloat = 4        // PiP scrubber track
        public static let spaceTarget: CGFloat = 32    // space switcher button
        public static let libraryList: CGFloat = 420   // preferred width of the library's History and Downloads
        public static let librarySpaces: CGFloat = 840 // ...and of its Spaces page
        public static let libraryMin: CGFloat = 417    // narrowest the library gets, whatever the window
        public static let libraryEdgeGap: CGFloat = 56 // window width the library leaves uncovered

        // Settings
        public static let settingsChip: CGFloat = 22           // tinted icon chip in the settings sidebar
        public static let settingsIcon: CGFloat = 32           // icon tile in a settings list row
        public static let statusDot: CGFloat = 8               // inline state dot in a settings row
        public static let fieldNarrow: CGFloat = 100           // numeric field, inline progress bar
        public static let textEditorHeight: CGFloat = 200      // multi-line editor, scrolling value box

        // Sheet scale, smallest to largest
        public static let sheetSmallWidth: CGFloat = 450       // single-record editor
        public static let sheetSmallHeight: CGFloat = 360
        public static let sheetMediumWidth: CGFloat = 600      // record detail
        public static let sheetMediumHeight: CGFloat = 500
        public static let sheetLargeWidth: CGFloat = 800       // data management browser
        public static let sheetLargeHeight: CGFloat = 600
    }

    /// Sidebar navigation/footer controls, sized independently of inline row actions.
    public enum SidebarChrome {
        /// Resize indicator colors for a space with no custom palette.
        public static let defaultResizeLight = Color(.sRGB, red: 130 / 255, green: 149 / 255, blue: 247 / 255)
        public static let defaultResizeDark = Color(.sRGB, red: 145 / 255, green: 153 / 255, blue: 172 / 255)
        public static let icon: CGFloat = 15
        public static let button: CGFloat = 28  // Albor (was 30)
        public static let gap: CGFloat = 2
        public static let trafficLightsInset: CGFloat = 84   // 12pt past the zoom button, as in Arc
        public static let footerSideReserve: CGFloat = 66
    }

    /// Sidebar tab cards. Keep these separate from general chrome/control sizing.
    public enum Tab {
        /// Albor: Settings › Appearance › Roomier tabs (38 pt rows, 14 pt titles) instead of 36 / 13.
        public static let roomierKey = "albor.roomierTabs"
        public static var isRoomier: Bool { UserDefaults.standard.bool(forKey: roomierKey) }
        public static var height: CGFloat { isRoomier ? 38 : 36 }  // Albor (owner, 12 Dec 2026): 36 like Dia (was 32)
        public static let verticalInset: CGFloat = 1  // Albor: rows 2 apart
        public static var stride: CGFloat { height + verticalInset * 2 }
        public static let radius: CGFloat = 12
        public static var font: SwiftUI.Font { isRoomier ? .system(size: 14) : NookDesign.Font.body }   // tab title
        public static let pressScale: CGFloat = 0.985
        public static let dragScale: CGFloat = 1.025
        public static let dragOpacity: Double = 0.96
        public static let previewPadding: CGFloat = 12
        public static let liftShadowRadius: CGFloat = 8
        public static let liftShadowY: CGFloat = 3
        public static let liftShadowOpacity: Double = 0.20
        public static let dropIndicatorHeight: CGFloat = 2
        public static let dropIndicatorDot: CGFloat = 6
    }

    // MARK: - Type

    public enum Font {
        public static let hero = SwiftUI.Font.system(size: 48, weight: .semibold)        // empty-state glyphs only
        public static let display = SwiftUI.Font.system(size: 28, weight: .semibold)     // empty-state titles
        public static let titleLarge = SwiftUI.Font.system(size: 20, weight: .semibold)  // panel titles
        public static let heading = SwiftUI.Font.system(size: 17, weight: .semibold)     // settings pane title, dialog title
        public static let serifTitle = SwiftUI.Font.system(size: 22, weight: .semibold, design: .serif) // load error page title
        public static let title = SwiftUI.Font.system(size: 15, weight: .semibold)       // palette input, toast title
        public static let label = SwiftUI.Font.system(size: 13, weight: .semibold)       // space name, folder name
        public static let body = SwiftUI.Font.system(size: 13, weight: .medium)          // tab title, menu item, settings row
        public static let bodyRegular = SwiftUI.Font.system(size: 13, weight: .regular)  // paragraphs, descriptions
        public static let secondary = SwiftUI.Font.system(size: 12, weight: .medium)     // URL bar, popup button
        public static let caption = SwiftUI.Font.system(size: 11, weight: .medium)       // counts, shortcuts, subtitles
        public static let captionStrong = SwiftUI.Font.system(size: 11, weight: .semibold) // section headers
        public static let micro = SwiftUI.Font.system(size: 9, weight: .semibold)        // badges only
        public static let mono = SwiftUI.Font.system(size: 12, weight: .regular, design: .monospaced) // developer bar address
    }

    // MARK: - Motion

    public enum Motion {
        public static var tabReorder: Animation { isReduced ? instant : .easeOut(duration: 0.10) }
        public static let tabCloseDuration: TimeInterval = 0.20
        public static var tabClose: Animation { isReduced ? instant : .easeOut(duration: tabCloseDuration) }
        public static let tabLandingDuration: TimeInterval = 0.10
        /// Albor: changes happen at once: the Mac's Reduce Motion, or Albor's own (owner, 25 Dec 2026).
        public static var isReduced: Bool {
            #if canImport(AppKit)
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return true }
            #endif
            return isReducedHere
        }
        /// Albor's own part: Settings › Appearance › Reduce animations, or Low Power Mode with "Save power" on.
        /// Read straight from UserDefaults (keys in AlborPrefs). It must not ask NSWorkspace: AlborCalm answers that with this.
        public static var isReducedHere: Bool {
            let d = UserDefaults.standard
            if d.bool(forKey: "albor.motion.reduce") { return true }
            let lowPowerSimple = d.object(forKey: "albor.motion.lowPower") as? Bool ?? true
            return lowPowerSimple && ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        private static let instant = Animation.linear(duration: 0)
        public static var quick: Animation { isReduced ? instant : .easeOut(duration: 0.12) }      // hover, press
        /// A highlight under the pointer shows at once; only leaving fades.
        /// Albor: `instant`, not nil. Without an animation SwiftUI adds the rest of a fade still running to the
        /// new value, so a pointer that left and came straight back lit the row twice as bright.
        public static func hover(_ isOn: Bool) -> Animation? { isOn ? instant : quick }
        public static let standardDuration: TimeInterval = 0.22          // `standard`, for AppKit animations
        public static var standard: Animation { isReduced ? instant : .smooth(duration: standardDuration) }    // selection, reveal, fold
        public static var settle: Animation { isReduced ? instant : .smooth(duration: 0.6) }       // the separator wave rising and flattening
        public static let pulseDuration: TimeInterval = 0.5              // one fade of `nookPulse`, down or back up
        public static var pulse: Animation { isReduced ? instant : .easeInOut(duration: pulseDuration).repeatForever(autoreverses: true) }
        public static let pulseDim: Double = 0.4                          // opacity at the bottom of a pulse
        public static let wavePeriod: TimeInterval = 1.6                 // seconds for the wave to travel one cycle
        public static var flight: Animation { isReduced ? instant : .easeIn(duration: 0.6) }      // a download flying from the page to its button
        public static var spring: Animation { isReduced ? instant : .snappy(duration: 0.3) }      // palette, dialog, toast, drag reorder, gesture-tracked motion
        /// Albor (owner, 22 Dec 2026): the one spring for anything small that appears: toolbar panels, toasts, downloads.
        public static var panel: Animation { isReduced ? instant : .interpolatingSpring(Spring(response: 0.3, dampingRatio: 0.86)) }
        /// Albor: a small panel leaving, quicker and calmer than `panel`.
        public static var panelOut: Animation { isReduced ? instant : .interpolatingSpring(Spring(response: 0.25, dampingRatio: 1)) }
        /// Albor: a toast leaving.
        public static var toastOut: Animation { isReduced ? instant : .interpolatingSpring(Spring(response: 0.26, dampingRatio: 0.96)) }
        public static var pageSettle: Animation { isReduced ? instant : .spring(response: 0.25, dampingFraction: 1) }  // the space pager's settle, so the dots land with the pages
        public static let librarySpring = Spring(response: 0.25, dampingRatio: 1)   // the pager's spring
        /// The library opening, closing, and let go of mid-swipe.
        public static func library(velocity: Double = 0) -> Animation { isReduced ? instant : .interpolatingSpring(librarySpring, initialVelocity: velocity) }
        public static let libraryRubberBand: CGFloat = 0.55              // resistance past fully open
        public static let libraryVelocityWindow: TimeInterval = 0.1      // swipe samples older than this are dropped from the velocity
        public static let swipeAxisLock: CGFloat = 10                    // points of travel before a swipe commits to an axis
        public static let swipeIdleTimeout: TimeInterval = 1             // a tracked swipe with no event this long is over
    }

    // MARK: - Surface

    public enum Surface {
        public static let fill = Color.primary.opacity(0.045)           // hover, idle tile
        public static let fillPressed = Color.primary.opacity(0.08)
        public static let tintOpacity: Double = 0.18                       // accent-tinted control: chosen chip, own chat message
        public static let mediaScrim = Color.black.opacity(0.35)           // controls over video
        public static let hairline = Color.primary.opacity(0.08)
        /// Albor: glass's edge, a touch stronger than a hairline so the blur reads as a pane.
        public static let glassEdge = Color.primary.opacity(0.12)
        public static let unloadedOpacity: Double = 0.55
        /// A selected favorite tile's fill: white, halved in an inactive window. Albor (owner,
        /// 19 Dec 2026): 30% in dark, Zen's selected essential (was Arc's 45%).
        public static func favoriteSelectedFill(dark: Bool, dimmed: Bool) -> Color {
            Color.white.opacity((dark ? 0.30 : 0.8) * (dimmed ? 0.5 : 1))
        }
        /// Albor (owner, 19 Dec 2026): Zen's faint lift under a selected tile in dark mode, 0 0.8 1.5 at 5% black.
        public static let favoriteSelectedShadowOpacity: Double = 0.05
        public static let favoriteSelectedShadowRadius: CGFloat = 0.75   // SwiftUI radius ≈ CSS blur / 2
        public static let favoriteSelectedShadowY: CGFloat = 0.8
        /// Opacity of the blurred favicon behind a favorite tile.
        public static func favoriteGlowOpacity(dark: Bool, hovered: Bool, dimmed: Bool) -> Double {
            if dimmed { return 0 }
            // Albor (owner, 12 Dec 2026): light mode shows the site's colour as dark mode does; a
            // touch stronger, since a pale tint reads weaker on the light fill.
            return dark ? (hovered ? 0.3 : 0.2) : (hovered ? 0.35 : 0.25)
        }
        public static let favoriteDimmedBorderOpacity: Double = 0.2
        public static let dropBorderIdle = Color.secondary.opacity(0.3)    // dashed empty-state drop target
        public static let dropBorderActive = Color.primary.opacity(0.4)    // dashed drop target while dragging
        /// Albor status colours (brand v2): warm-tuned to sit with the warm neutrals. Use them for
        /// meaning only (saved, check this, failed), never decoration, and never as the space colour.
        public static let good = Color(hex: "#4E9A6B")      // sage: done, safe, connected
        public static let caution = Color(hex: "#D9822B")   // amber, kept clear of Dawn gold #EEB048
        public static let bad = Color(hex: "#C9473C")       // brick: failed, destructive
        /// Destructive action fill: the brand's `bad`.
        /// Albor (owner, 22 Dec 2026): the unread count on a favourite. Its own coral, so `bad` only ever means something is wrong.
        public static let unread = Color(hex: "#ED544A")
        public static let danger = bad
        public static let scrim = Color.black.opacity(0.4)                 // modal dimming behind a dialog
        public static let privateTint = Color(red: 0.36, green: 0.22, blue: 0.62).opacity(0.38) // private window chrome
        /// The neutral accent a private window's chrome uses in place of a space's. Keep in step
        /// with `SpaceGradient.incognito`, which is the persisted form of the same color.
        public static let incognitoAccent = Color(hex: "#8E8E93")
        /// The Agent space's fixed identity, amber to magenta: its chrome, switcher icon, and the
        /// frame around its pages. No space accent comes close, so it never reads as a user space.
        public static let agentColors = [Color(hex: "#FFB000"), Color(hex: "#FF5A1F"), Color(hex: "#E5177E")]
        public static let agentGradient = LinearGradient(
            colors: agentColors, startPoint: .topLeading, endPoint: .bottomTrailing)
        public static let agentChromeOpacity: Double = 0.45   // over the sidebar's own background
        public static let agentIconInactiveOpacity: Double = 0.4  // switcher icon while another space is open
        /// Onboarding's fixed backdrop: the app icon's forest green as a soft mesh, lightest at the
        /// top left. The stages draw white text on it, so it stays dark in either appearance.
        public static let onboardingBackdrop = MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                Color(hex: "#6B8F72"), Color(hex: "#2C5242"), Color(hex: "#1D3A2F"),
                Color(hex: "#2F5A47"), Color(hex: "#23463A"), Color(hex: "#16302A"),
                Color(hex: "#13261E"), Color(hex: "#0F1F19"), Color(hex: "#0A1612"),
            ])
        public static let grainOpacity: Double = 0.08         // film grain over a fixed backdrop
        public static let themeGrainOpacity: Double = 0.4     // a space theme's noise at the knob's maximum
        /// A space theme's color over the blurred desktop: mostly see-through at the slider's
        /// left end, nearly solid at its right.
        public static func themeTintOpacity(intensity: Double) -> Double { 0.1 + 0.88 * intensity }   // Albor: clear glass to nearly solid
        public static let agentFrameWidth: CGFloat = 3        // frame around the Agent space's page

        #if os(macOS)
        /// Albor: plain neutral greys (owner, 12 Dec 2026: no warm tint anywhere). The window is
        /// #F2F2F2 / #1C1C1C and raised surfaces #FFFFFF / #262626. Neutrals carry the UI; the
        /// space colour tints them, and gold stays the one signature. (Were warm: #F3EFE8 / #1B1916,
        /// #FFFDF9 / #252220.)
        public static let alborWin = NSColor(name: "AlborWin") { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0x1C / 255, green: 0x1C / 255, blue: 0x1C / 255, alpha: 1)
                : NSColor(srgbRed: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF2 / 255, alpha: 1)
        }
        public static let alborSurface = NSColor(name: "AlborSurface") { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0x26 / 255, green: 0x26 / 255, blue: 0x26 / 255, alpha: 1)
                : NSColor(srgbRed: 0xFF / 255, green: 0xFF / 255, blue: 0xFF / 255, alpha: 1)
        }
        public static let windowBackground = Color(nsColor: alborWin)
        /// Albor: Sunrise gold, the brand's one warm signature (#EEB048; #F2B95A on dark). At most
        /// one gold element per region: the focused field, the loading light, the active space.
        public static let dawn = Color(nsColor: NSColor(name: "AlborDawn") { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0xF2 / 255, green: 0xB9 / 255, blue: 0x5A / 255, alpha: 1)
                : NSColor(srgbRed: 0xEE / 255, green: 0xB0 / 255, blue: 0x48 / 255, alpha: 1)
        })
        public static let raised = Color(nsColor: alborSurface) // floating cards, active tile (warm)
        /// Link preview cards: near black in dark appearance and white in light, as Arc's are, so
        /// the photo and text pop instead of sitting on a gray card.
        public static let previewCard = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.06, alpha: 1) : .white
        })
        /// The chosen row, as Arc draws it: white laid over the space's color, soft in dark
        /// appearance and near solid in light, so the tint still shows through.
        public static let selection = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.white.withAlphaComponent(0.72)
        })
        #else
        public static let windowBackground = Color(uiColor: .systemBackground)
        public static let raised = Color(uiColor: .secondarySystemBackground) // floating cards, active tile
        public static let selection = Color.primary.opacity(0.1)
        public static let previewCard = Color(uiColor: .systemBackground)
        #endif

        /// Albor brand v2: the window chrome, the space colour laid flat over the warm window
        /// neutral (16% light, 22% dark). Inactive windows take half the tint, the dimming the old
        /// behind-window blur gave for free. Kept as a gradient type so callers are unchanged.
        public static func containerGradient(accent: Color, isActive: Bool) -> LinearGradient {
            let color = chrome(tint: accent, active: isActive)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }

        #if os(macOS)
        /// The space colour when there is none: a plain grey (was warm #A89F93, owner 12 Dec 2026).
        public static let alborNeutralTint = NSColor(srgbRed: 0x9A / 255, green: 0x9A / 255, blue: 0x9A / 255, alpha: 1)

        /// Albor (owner, 12 Dec 2026): a colour drawn as an icon or mark, brightened (on dark) or
        /// darkened (on light) only as much as it takes to reach 4.5:1 against the window (as bright as the other icons), so a dark
        /// space colour still shows on a dark sidebar. Readable colours pass through unchanged.
        /// `minimum`: 4.5 for icons and text; 3 for lines and other graphics (WCAG non-text).
        public static func readable(_ color: Color, minimum: CGFloat = 4.5) -> Color {
            let source = NSColor(color)
            return Color(nsColor: NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                var resolved = source
                appearance.performAsCurrentDrawingAppearance {
                    resolved = source.usingColorSpace(.sRGB) ?? source
                }
                // The tinted sidebar sits a little off the window colour; measured against its lighter (dark) / darker (light) side.
                let backdrop: CGFloat = dark ? luminance(0x36, 0x36, 0x36) : luminance(0xE2, 0xE2, 0xE2)
                let target = dark ? NSColor.white : NSColor.black
                var out = resolved
                var step: CGFloat = 0
                while contrast(luminance(of: out), backdrop) < minimum, step < 1 {
                    step += 0.05
                    out = resolved.blended(withFraction: step, of: target) ?? out
                }
                return out
            })
        }

        private static func channel(_ c: CGFloat) -> CGFloat {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        private static func luminance(_ r: Int, _ g: Int, _ b: Int) -> CGFloat {
            0.2126 * channel(CGFloat(r) / 255) + 0.7152 * channel(CGFloat(g) / 255) + 0.0722 * channel(CGFloat(b) / 255)
        }
        private static func luminance(of c: NSColor) -> CGFloat {
            let s = c.usingColorSpace(.sRGB) ?? c
            return 0.2126 * channel(s.redComponent) + 0.7152 * channel(s.greenComponent) + 0.0722 * channel(s.blueComponent)
        }
        private static func contrast(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        /// `base` with `tint` mixed in, per appearance (light, dark).
        static func mix(_ base: NSColor, _ tint: Color?, light: CGFloat, dark: CGFloat) -> Color {
            let tintColor = tint.map { NSColor($0) } ?? alborNeutralTint
            return Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                var out = base
                appearance.performAsCurrentDrawingAppearance {
                    let b = base.usingColorSpace(.sRGB) ?? base
                    let t = tintColor.usingColorSpace(.sRGB) ?? tintColor
                    out = b.blended(withFraction: isDark ? dark : light, of: t) ?? b
                }
                return out
            })
        }

        /// Window chrome (sidebar, window background) for a space colour.
        public static func chrome(tint: Color?, active: Bool = true) -> Color {
            mix(alborWin, tint, light: active ? 0.16 : 0.08, dark: active ? 0.22 : 0.11)
        }
        /// A soft filled control (field, row, tile) on the warm surface.
        public static func control(tint: Color?) -> Color { mix(alborSurface, tint, light: 0.09, dark: 0.12) }
        /// The control's hairline: the space colour at 22%.
        public static func controlEdge(tint: Color?) -> Color {
            (tint ?? Color(nsColor: alborNeutralTint)).opacity(0.22)
        }
        /// The main action: the space colour, muted toward the window neutral.
        public static func primary(tint: Color?) -> Color { mix(alborWin, tint, light: 0.72, dark: 0.62) }
        /// Albor: the main action's fill (owner, 5 Dec 2026). `accent` is the space's action colour,
        /// already deep in light mode (SpaceTheme.alborActionColor), so light uses it as it is and
        /// dark mutes it toward the window as `primary` does. Nil is the deep warm grey.
        public static func action(accent: Color?) -> Color {
            // Owner, 12 Dec 2026: a black space in dark mode made a black button on a dark card;
            // the colour is first made to show (3:1, as other graphics).
            mix(alborWin, accent.map { readable($0, minimum: 3) } ?? Color(nsColor: alborActionNeutral), light: 1, dark: 0.62)
        }
        /// The label on a main action: white, unless black reads better on that fill (a pale
        /// space colour). Owner, 12 Dec 2026: text must always be readable on the space colour.
        public static func onAction(accent: Color?) -> Color {
            let fill = NSColor(action(accent: accent))
            return Color(nsColor: NSColor(name: nil) { appearance in
                var resolved = fill
                appearance.performAsCurrentDrawingAppearance { resolved = fill.usingColorSpace(.sRGB) ?? fill }
                let l = luminance(of: resolved)
                let white = contrast(1, l), black = contrast(0, l)
                return white >= 4.5 || white >= black ? .white : .black
            })
        }
        /// The neutral grey as a main action: #6E6E6E in light (white text 5.1:1), the plain tint in dark (owner, 13 Dec 2026; was warm #797065).
        static let alborActionNeutral = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? alborNeutralTint
                : NSColor(srgbRed: 0x6E / 255, green: 0x6E / 255, blue: 0x6E / 255, alpha: 1)
        }
        /// A status colour as a button fill: muted toward the window neutral, as `primary` is.
        public static func status(_ color: Color) -> Color { mix(alborWin, color, light: 0.82, dark: 0.72) }
        #endif
    }

    // MARK: - Elevation

    public enum Elevation {
        case raised    // hairline + tight shadow: active row, tile, settings group
        case floating  // menu, palette, toast, dialog, popover
        case flat      // no shadow; for conditional elevation
    }
}

// MARK: - View helpers

private struct NookElevationModifier: ViewModifier {
    let level: NookDesign.Elevation

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(level == .floating ? 0.16 : 0), radius: level == .floating ? 32 : 0, y: level == .floating ? 12 : 0)
            // Raised only. A 2pt shadow hugs the shape and reads as a dark stroke, which a
            // floating card does not want: `nookFloatingSurface` draws its own hairline.
            .shadow(color: .black.opacity(level == .raised ? 0.05 : 0), radius: level == .raised ? 2 : 0, y: level == .raised ? 1 : 0)
    }
}

public extension View {
    func nookElevation(_ level: NookDesign.Elevation) -> some View {
        modifier(NookElevationModifier(level: level))
    }
}
