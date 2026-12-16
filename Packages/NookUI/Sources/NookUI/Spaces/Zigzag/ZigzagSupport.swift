#if os(macOS)
// The small part of Zigzag's design system (https://github.com/ZigaoWang/zigzag, Copyright 2026 Zigao Wang,
// Apache License 2.0, docs/albor/licenses/Zigzag-LICENSE) that the copied space-look controls lean on:
// the same names and values, cut down to what they use. Where a value is Zigzag's own it is copied as it is
// (Tokens.swift, Controls.swift, Materials.swift); where it had to meet Albor (SpaceColor.paint, the focus ring,
// the haptic) the change is said beside it.

import AppKit

enum Tokens {
    enum Metric {
        static let hairline: CGFloat = 1
        static let focusRing: CGFloat = 2
        static let focusGap: CGFloat = 2
    }

    enum Motion {
        static let state: TimeInterval = 0.16
        static let easeOut = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        /// Zigzag also asks the app's own switches; here only the Mac's.
        static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        static func withoutAnimation(_ changes: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            changes()
            CATransaction.commit()
        }
    }

    enum Color {
        nonisolated static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            }
        }

        nonisolated static func hex(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                    green: CGFloat((value >> 8) & 0xFF) / 255,
                    blue: CGFloat(value & 0xFF) / 255,
                    alpha: alpha)
        }

        // Zigzag's values without its Increase Contrast variants.
        static let textPrimary = dynamic(light: hex(0x000000, alpha: 0.86), dark: hex(0xFFFFFF, alpha: 0.92))
        static let textTertiary = dynamic(light: hex(0x000000, alpha: 0.45), dark: hex(0xFFFFFF, alpha: 0.42))
        static let swatchHoverRing = dynamic(light: hex(0x000000, alpha: 0.2), dark: hex(0xFFFFFF, alpha: 0.28))
        static let fieldFill = dynamic(light: hex(0x000000, alpha: 0.045), dark: hex(0xFFFFFF, alpha: 0.06))
        static let panelEdge = dynamic(light: hex(0x000000, alpha: 0.09), dark: hex(0xFFFFFF, alpha: 0.10))
    }
}

/// Zigzag's `Haptics.snap`, spelled with Albor's own alignment tap.
extension Haptics {
    @MainActor static func snap() { alignment() }
}

/// Zigzag's keyboard focus for drawn controls: Tab reaches them with Full Keyboard Access on, and while one has
/// focus it is ringed. Zigzag colors the ring with its theme's accent; Albor's takes the system accent.
final class KeyboardFocus {
    private weak var view: NSView?
    private var ring: CAShapeLayer?

    init(_ view: NSView) { self.view = view }

    var accepts: Bool {
        guard NSApp.isFullKeyboardAccessEnabled else { return false }
        if let type = NSApp.currentEvent?.type, [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) { return false }
        return true
    }

    func show(_ focused: Bool, around shape: CGPath) {
        guard focused, let view, let layer = view.layer else {
            ring?.removeFromSuperlayer()
            ring = nil
            return
        }
        layer.masksToBounds = false
        let ring = self.ring ?? CAShapeLayer()
        Tokens.Motion.withoutAnimation {
            ring.path = shape
            ring.fillColor = nil
            ring.lineWidth = Tokens.Metric.focusRing
            ring.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
            ring.zPosition = 10
            if ring.superlayer == nil { layer.addSublayer(ring) }
        }
        self.ring = ring
    }

    /// Which arrow a key is, if any: -1 for left or down, 1 for right or up, with whether it was up or down.
    static func arrow(_ event: NSEvent) -> (step: Double, vertical: Bool)? {
        switch event.keyCode {
        case 123: (-1, false)
        case 124: (1, false)
        case 125: (-1, true)
        case 126: (1, true)
        default: nil
        }
    }
}

/// The names the editor's controls carry as their accessibility labels (Zigzag's `SpaceLookEditor`).
enum SpaceLookEditor {
    static let transparencyTitle = String(localized: "Transparency", comment: "A slider in the space editor: how much of the desktop shows through the window, from solid to the most see-through.")
    static let textureTitle = String(localized: "Texture", comment: "A slider in the space editor: how much grain the window's color has, from smooth to the most.")
}

enum MaterialImages {
    /// Fine, even grain with its own transparency: random light and dark specks, made once and tiled. The tile is
    /// large (256 points) so its repeat never shows as a pattern across a window. (Zigzag's, as it is; split so
    /// Albor's chrome can tile the same image: `FilmGrain` draws its `.grain` texture from `grainImage`.)
    nonisolated(unsafe) static let grainImage: CGImage? = {
        let side = 512
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        var state = UInt64.random(in: 1...UInt64.max)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            let v: UInt8 = state & 1 == 0 ? 255 : 0
            let a = UInt8(truncatingIfNeeded: state >> 8)
            let c = UInt8((Int(v) * Int(a)) / 255)
            bytes[i] = c; bytes[i + 1] = c; bytes[i + 2] = c; bytes[i + 3] = a
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    static let grain: NSColor = {
        guard let image = grainImage else { return .clear }
        return NSColor(patternImage: NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2)))
    }()
}

/// Zigzag's `SpaceColor`, cut to what the controls paint with: `paint` is its own, as it is (Design/SpaceColor.swift),
/// so the wheel's dots and the sliders' tracks are the colors Zigzag shows. Albor maps a theme onto them in
/// `ZigzagLookEditor`.
struct SpaceColor {
    let background: NSColor

    /// A neutral to start a slider's track from, before the editor gives it the space's own colors.
    static let sky = SpaceColor(background: SpaceColor.paint(hue: 0.58, depth: 0.2, tint: 0.5))

    static let maxTint = 1.5

    static func paint(hue: Double, depth: Double, tint: Double = 1) -> NSColor {
        let d = min(max(depth, 0), 1)
        // Soft through the middle; the very ends of the range run out to pure white and true black, so the lightest
        // and darkest a space can be are exactly that.
        let lightness: Double
        if d < 0.04 { lightness = 1 - (1 - 0.94740) * d / 0.04 }
        else if d > 0.9 { lightness = 0.354 * (1 - d) / 0.1 }
        else { lightness = 0.975 - 0.69 * d }
        // A whisper of color when pale, richest around halfway, a little quieter again in the deep.
        let rise = min(d / 0.5, 1)
        let most = 0.02 + 0.13 * rise * rise * (3 - 2 * rise) - 0.03 * max(0, d - 0.65) / 0.35
        // The color fades out into true black at the very end, as it does into white at the other.
        var chroma = most * min(max(tint, 0), maxTint) * min(1, lightness / 0.12) * min(1, (1 - lightness) / 0.04)
        let angle = okHue(hue)
        // Some hues can't be that rich at that lightness on a screen: back off until it fits.
        var rgb = OKLab.rgb(l: lightness, a: chroma * cos(angle), b: chroma * sin(angle))
        while !OKLab.inGamut(rgb), chroma > 0.002 {
            chroma *= 0.94
            rgb = OKLab.rgb(l: lightness, a: chroma * cos(angle), b: chroma * sin(angle))
        }
        let c = rgb.map { OKLab.encode(min(max($0, 0), 1)) }
        return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
    }

    static func okHue(_ hue: Double) -> Double {
        let pure = NSColor(hue: CGFloat(hue.truncatingRemainder(dividingBy: 1) + (hue < 0 ? 1 : 0)), saturation: 1, brightness: 1, alpha: 1)
            .usingColorSpace(.sRGB) ?? .red
        let lab = OKLab.lab(r: OKLab.decode(pure.redComponent), g: OKLab.decode(pure.greenComponent), b: OKLab.decode(pure.blueComponent))
        return atan2(lab.b, lab.a)
    }

    /// The wheel hue (0...1) whose OKLCH hue is nearest `degrees`: the way back from `okHue`, for showing an
    /// Albor theme's color on the wheel. `okHue` winds once round the circle, so a table of it inverts exactly enough.
    static func wheelHue(okDegrees degrees: Double) -> Double {
        let target = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var best = 0.0, bestGap = Double.infinity
        for i in 0..<720 {
            let hue = Double(i) / 720
            var deg = okHue(hue) * 180 / .pi
            if deg < 0 { deg += 360 }
            let gap = min(abs(deg - target), 360 - abs(deg - target))
            if gap < bestGap { bestGap = gap; best = hue }
        }
        return best
    }

    /// The OKLCH hue, in degrees 0..<360, of a wheel hue: what `SpaceTheme.Point` keeps.
    static func okDegrees(wheelHue hue: Double) -> Double {
        var deg = okHue(hue) * 180 / .pi
        if deg < 0 { deg += 360 }
        return deg
    }
}

enum OKLab {
    static func rgb(l: Double, a: Double, b: Double) -> [Double] {
        let l1 = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m1 = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s1 = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [4.0767416621 * l1 - 3.3077115913 * m1 + 0.2309699292 * s1,
                -1.2684380046 * l1 + 2.6097574011 * m1 - 0.3413193965 * s1,
                -0.0041960863 * l1 - 0.7034186147 * m1 + 1.7076147010 * s1]
    }

    static func lab(r: Double, g: Double, b: Double) -> (l: Double, a: Double, b: Double) {
        let l1 = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m1 = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s1 = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l1 + 0.7936177850 * m1 - 0.0040720468 * s1,
                1.9779984951 * l1 - 2.4285922050 * m1 + 0.4505937099 * s1,
                0.0259040371 * l1 + 0.7827717662 * m1 - 0.8086757660 * s1)
    }

    static func inGamut(_ rgb: [Double]) -> Bool { rgb.allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 } }

    /// Linear light to sRGB, and back.
    static func encode(_ x: Double) -> Double { x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055 }
    static func decode(_ x: CGFloat) -> Double { let x = Double(x); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
}

// MARK: - The rest of Zigzag's design system the switch, chips and dial lean on

extension Tokens {
    enum Space {
        static let x1: CGFloat = 4
        static let x2: CGFloat = 8
        static let x3: CGFloat = 12
        static let x4: CGFloat = 16
        static let x12: CGFloat = 48
    }
    enum Opacity { static let disabled: CGFloat = 0.5 }
    enum Radius { static let field: CGFloat = 8 }
    enum Font {
        static func body(_ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: 13, weight: weight) }
    }
    enum Symbol {
        static let pointSize: CGFloat = 13
        static func image(_ name: String, size: CGFloat = pointSize) -> NSImage {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .regular)) ?? NSImage()
        }
    }
}

extension Tokens.Color {
    static let textSecondary = dynamic(light: hex(0x000000, alpha: 0.54), dark: hex(0xFFFFFF, alpha: 0.56))
    static let icon = dynamic(light: hex(0x000000, alpha: 0.62), dark: hex(0xFFFFFF, alpha: 0.66))
    static let panelBackground = dynamic(light: hex(0xFCFCFC), dark: hex(0x2A2A2D))
}

extension Tokens.Motion {
    static let quick: TimeInterval = 0.14
    static let standard: TimeInterval = 0.24
    static let highlightGlide: TimeInterval = state
    static var isFromKey: Bool { NSApp.currentEvent?.type == .keyDown }

    /// Zigzag glides a selection pill's layer; here the view's frame eases there.
    static func glide(_ view: NSView, to frame: NSRect, duration: TimeInterval, timing: CAMediaTimingFunction) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = timing
            view.animator().frame = frame
        }
    }
}

/// Zigzag's base for small drawn controls, cut down to what the chips and the add slot use: hover, selection,
/// a click on release, and `stateDidChange` to redraw (Controls.swift has the full one, with touch, drag and menus).
class InteractiveView: NSView {
    var isHovered = false {
        didSet { if oldValue != isHovered { stateDidChange(animated: false); hoverChanged?(isHovered) } }
    }
    var hoverChanged: ((Bool) -> Void)?
    var isSelected = false {
        didSet { if oldValue != isSelected { setAccessibilitySelected(isSelected); stateDidChange(animated: false) } }
    }
    var isEnabled = true {
        didSet { if oldValue != isEnabled { setAccessibilityEnabled(isEnabled); stateDidChange(animated: false) } }
    }
    var onClick: ((NSEvent) -> Void)?
    private var pressed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Redraw for the new hover, selection or enabled state.
    func stateDidChange(animated: Bool) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeInKeyWindow], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { if isEnabled { isHovered = true } }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { pressed = isEnabled }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        guard pressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?(event)
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick?(NSEvent())
        return true
    }
}

/// Zigzag's `Label` (renamed so it does not hide SwiftUI's) for a switch's titles and a row's name: a plain, single-line, non-editable text field.
/// `inset`, `inkWidth`, `lineHeight` and `centeredY` are its own (Controls.swift), simplified: Zigzag measures the
/// capitals to center a line optically; this centers the line box.
final class ZigzagLabel: NSTextField {
    static let inset: CGFloat = 2

    init(_ text: String = "", font: NSFont = Tokens.Font.body(), color: NSColor = Tokens.Color.textPrimary) {
        super.init(frame: .zero)
        stringValue = text
        self.font = font
        textColor = color
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        lineBreakMode = .byTruncatingTail
        maximumNumberOfLines = 1
        usesSingleLineMode = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var inkWidth: CGFloat { ceil((stringValue as NSString).size(withAttributes: [.font: font ?? Tokens.Font.body()]).width) }
    var lineHeight: CGFloat { ceil(intrinsicContentSize.height) }
    func centeredY(in height: CGFloat) -> CGFloat { (height - lineHeight) / 2 }
}

/// Zigzag's flat colored view, with an optional hairline edge.
class ColorView: NSView {
    var color: NSColor? { didSet { refresh() } }
    var edgeColor: NSColor? { didSet { refresh() } }

    init(color: NSColor? = nil) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func refresh() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = color?.cgColor
            if let edgeColor { layer?.borderColor = edgeColor.cgColor }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }
}
#endif
