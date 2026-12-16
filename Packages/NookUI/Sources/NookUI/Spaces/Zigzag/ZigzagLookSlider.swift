#if os(macOS)
// Copied from Zigzag (https://github.com/ZigaoWang/zigzag), Copyright 2026 Zigao Wang,
// licensed under the Apache License 2.0 (docs/albor/licenses/Zigzag-LICENSE). Albor is GPL-3.0;
// Apache-2.0 code may be included in it. The source is Zigzag/Sidebar/SpaceEditor.swift, lines 542-572 (Checker, SwatchRing) and 661-857 (LookSlider).
// Changes from the original: none yet; its support types come from ZigzagSupport.swift.

import AppKit

/// A small checkerboard, the usual sign for see-through.
enum Checker {
    static let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
        NSColor(white: 0.97, alpha: 1).setFill()
        rect.fill()
        NSColor(white: 0.8, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        NSRect(x: 4, y: 4, width: 4, height: 4).fill()
        return true
    }
}

/// A round swatch's ring and dot, as the space editor's presets and Reader's colors draw them: a 2pt ring at the
/// edge, the dot 2pt inside it with a hairline so white reads on a light panel and black on a dark one. Chosen, the
/// dot draws in from the ring so a gap shows; under the pointer a faint ring, and nothing moves. Call it in the
/// view's drawing appearance.
enum SwatchRing {
    static let side: CGFloat = 24

    static func draw(ring: CALayer, fill: CALayer, in bounds: CGRect, selected: Bool, hovered: Bool, chosen: NSColor) {
        ring.frame = bounds
        ring.cornerRadius = bounds.width / 2
        ring.borderWidth = 2
        ring.borderColor = (selected ? chosen : hovered ? Tokens.Color.swatchHoverRing : .clear).cgColor
        let inset: CGFloat = selected ? 3.5 : 2
        fill.frame = bounds.insetBy(dx: inset, dy: inset)
        fill.cornerRadius = fill.frame.width / 2
        fill.borderWidth = Tokens.Metric.hairline
        fill.borderColor = Tokens.Color.textTertiary.withAlphaComponent(0.3).cgColor
    }
}

/// One of the editor's sliders: a pill whose track shows what each point gives, with a white knob riding in it.
/// Shade runs light to dark in the space's own color; see-through runs from solid to clear over a checkerboard;
/// grain builds texture from smooth on the left.
final class LookSlider: NSView {
    enum Kind { case shade, seeThrough, grain }
    let kind: Kind
    var value: Double = 0 { didSet { needsLayout = true } }
    /// The colors along the track: light to dark for shade; the space's one or two colors otherwise.
    var colors: [NSColor] = [SpaceColor.sky.background] { didSet { needsLayout = true } }
    /// Called while dragging (`final` false) and once on release (`final` true).
    var onChange: ((Double, Bool) -> Void)?
    private let checker = CALayer()
    private let track = CAGradientLayer()
    private let texture = CALayer()
    private let texture2 = CALayer()
    private let ramp = CAGradientLayer()
    private let ramp2 = CAGradientLayer()
    private let knob = CALayer()
    private let stopDots = CAShapeLayer()

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        wantsLayer = true
        track.masksToBounds = true
        track.cornerCurve = .continuous
        track.borderWidth = Tokens.Metric.hairline
        track.startPoint = CGPoint(x: 0, y: 0.5)
        track.endPoint = CGPoint(x: 1, y: 0.5)
        // The texture builds from the left, clearly: smooth at 0, heavy grain at the far end.
        // Light and dark specks, as in the window, so it shows on black as well as white.
        for (layer, mask) in [(texture, ramp), (texture2, ramp2)] where kind == .grain {
            layer.backgroundColor = MaterialImages.grain.cgColor
            mask.startPoint = CGPoint(x: 0, y: 0.5)
            mask.endPoint = CGPoint(x: 1, y: 0.5)
            mask.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.35).cgColor, NSColor.black.cgColor]
            layer.mask = mask
            track.addSublayer(layer)
        }
        checker.masksToBounds = true
        checker.isHidden = kind != .seeThrough
        checker.backgroundColor = NSColor(patternImage: Checker.image).cgColor
        layer?.addSublayer(checker)
        layer?.addSublayer(track)
        track.addSublayer(stopDots)
        // A white disc riding inside the track.
        knob.backgroundColor = .white
        knob.shadowOpacity = 1
        knob.shadowRadius = 3
        knob.shadowOffset = CGSize(width: 0, height: 1)
        knob.borderWidth = Tokens.Metric.hairline
        knob.borderColor = NSColor.black.withAlphaComponent(0.08).cgColor
        layer?.addSublayer(knob)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(kind == .shade ? String(localized: "Shade", comment: "A slider in the space editor: how light or deep the color is.")
                              : kind == .seeThrough ? SpaceLookEditor.transparencyTitle : SpaceLookEditor.textureTitle)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var knobWidth: CGFloat { bounds.height - 8 }
    private var inset: CGFloat { 4 + knobWidth / 2 }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            track.frame = bounds
            track.cornerRadius = track.frame.height / 2
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let first = colors.first ?? .white
                switch kind {
                case .shade: track.colors = colors.map(\.cgColor)
                // Solid on the left, and as thin as the frame gets on the right.
                case .seeThrough: track.colors = [first.withAlphaComponent(1).cgColor, first.withAlphaComponent(0.2).cgColor]
                case .grain: track.colors = [first.cgColor, (colors.last ?? first).cgColor]
                }
                track.borderColor = Tokens.Color.panelEdge.cgColor
                knob.shadowColor = NSColor.black.withAlphaComponent(0.25).cgColor
            }
            checker.frame = track.frame
            checker.cornerRadius = track.cornerRadius
            for (layer, mask) in [(texture, ramp), (texture2, ramp2)] {
                layer.frame = track.bounds
                mask.frame = layer.bounds
            }
            let x = inset + CGFloat(value) * (bounds.width - inset * 2)
            knob.bounds = CGRect(x: 0, y: 0, width: knobWidth, height: knobWidth)
            knob.position = CGPoint(x: x, y: bounds.height / 2)
            knob.cornerRadius = knobWidth / 2
            stopDots.frame = track.bounds
            let path = CGMutablePath()
            for stop in stops.dropFirst().dropLast() {
                let sx = inset + CGFloat(stop) * (bounds.width - inset * 2)
                path.addEllipse(in: CGRect(x: sx - 1.5, y: bounds.height / 2 - 1.5, width: 3, height: 3))
            }
            stopDots.path = path
            stopDots.fillColor = NSColor.black.withAlphaComponent(0.18).cgColor
        }
        // Held, the knob swells a little under your finger.
        knob.setAffineTransform(pressed ? CGAffineTransform(scaleX: 1.12, y: 1.12) : .identity)
        let amount = Int((value * 100).rounded())
        let percent = String(localized: "\(amount) percent", comment: "VoiceOver, a slider's value in the space editor, like “40 percent”.")
        switch kind {
        case .shade: setAccessibilityValue(value < 0.01 ? String(localized: "Lightest", comment: "VoiceOver, the Shade slider's value at its lightest.") : value > 0.99 ? String(localized: "Darkest", comment: "VoiceOver, the Shade slider's value at its deepest.")
                                           : String(localized: "\(amount) percent dark", comment: "VoiceOver, the Shade slider's value, like “40 percent dark”."))
        case .seeThrough: setAccessibilityValue(value < 0.01 ? String(localized: "Solid", comment: "VoiceOver, the Transparency slider's value when nothing shows through.") : percent)
        case .grain: setAccessibilityValue(value < 0.01 ? String(localized: "Smooth", comment: "VoiceOver, the Texture slider's value with no grain.") : percent)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    /// Stops it settles into, with a tap at each, so it feels like a real control with some resistance. Shade runs
    /// smooth: every depth is as good as the next.
    private var stops: [Double] { kind == .shade ? [] : [0, 0.25, 0.5, 0.75, 1] }
    private var lastStop: Double?

    private func value(at event: NSEvent) -> Double {
        let x = convert(event.locationInWindow, from: nil).x
        let v = Double(min(max((x - inset) / (bounds.width - inset * 2), 0), 1))
        if let stop = stops.first(where: { abs($0 - v) < 0.045 }) {
            if stop != lastStop { Haptics.snap() }
            lastStop = stop
            return stop
        }
        lastStop = nil
        return v
    }

    private var pressed = false { didSet { needsLayout = true } }

    override func mouseDown(with event: NSEvent) {
        lastStop = stops.first { abs($0 - value) < 0.001 }
        pressed = true
        value = value(at: event)
        layoutSubtreeIfNeeded()
        onChange?(value, false)
        window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            self.value = self.value(at: event)
            self.layoutSubtreeIfNeeded()
            if event.type == .leftMouseUp {
                stop.pointee = true
                self.pressed = false
                self.onChange?(self.value, true)
            } else {
                self.onChange?(self.value, false)
            }
        }
    }

    override func accessibilityPerformIncrement() -> Bool { step(0.1) }
    override func accessibilityPerformDecrement() -> Bool { step(-0.1) }


    // MARK: Keyboard

    private lazy var focus = KeyboardFocus(self)
    override var acceptsFirstResponder: Bool { focus.accepts }
    override var canBecomeKeyView: Bool { focus.accepts && !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        focus.show(true, around: focusShape)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        focus.show(false, around: focusShape)
        return true
    }

    private var focusShape: CGPath {
        let rect = bounds.insetBy(dx: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2), dy: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2))
        return CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
    }

    /// Any arrow moves it a twentieth of the way.
    override func keyDown(with event: NSEvent) {
        guard let arrow = KeyboardFocus.arrow(event) else { super.keyDown(with: event); return }
        _ = step(arrow.step * 0.05)
    }

    private func step(_ delta: Double) -> Bool {
        value = min(max(value + delta, 0), 1)
        onChange?(value, true)
        return true
    }
}
#endif
