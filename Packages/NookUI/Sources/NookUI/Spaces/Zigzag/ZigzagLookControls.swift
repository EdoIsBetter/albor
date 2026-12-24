#if os(macOS)
// Copied from Zigzag (https://github.com/ZigaoWang/zigzag), Copyright 2026 Zigao Wang,
// licensed under the Apache License 2.0 (docs/albor/licenses/Zigzag-LICENSE). Albor is GPL-3.0;
// Apache-2.0 code may be included in it. The source is Zigzag/Sidebar/SpaceEditor.swift (DirectionKnob, ColorChip, RemoveBadge, AddColorSlot).
// Changes from the original: none; its support types come from ZigzagSupport.swift.

import AppKit

/// Which way the gradient runs: a small knob you turn. A white thumb, the sliders' own, with a notch toward where the
/// gradient goes, set in a ring of the gradient itself that turns with it, inside a fine ring of ticks with the one
/// it points at lit. A soft click at each of the eight main directions. Drag around it, or click where it should point.
final class DirectionKnob: NSView {
    var angle: Double = 45 { didSet { needsLayout = true } }
    /// Off with one color: there's no gradient to turn.
    var isEnabled = true {
        didSet {
            alphaValue = isEnabled ? 1 : Tokens.Opacity.disabled
            setAccessibilityEnabled(isEnabled)
            window?.invalidateCursorRects(for: self)
        }
    }
    /// Where the gradient starts and ends, shown on the ring.
    var colors: (NSColor, NSColor) = (.white, .black) { didSet { needsLayout = true } }
    var onChange: ((Double, Bool) -> Void)?
    private let ticks = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let ring = CAGradientLayer()
    private let thumb = CALayer()
    private let notch = CALayer()
    private var lastDetent: Int?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(ticks)
        layer?.addSublayer(lit)
        ring.masksToBounds = true
        ring.borderWidth = Tokens.Metric.hairline
        layer?.addSublayer(ring)
        // The same white disc as a slider's knob.
        thumb.backgroundColor = .white
        thumb.shadowOpacity = 1
        thumb.shadowRadius = 3
        thumb.shadowOffset = CGSize(width: 0, height: 1)
        thumb.borderWidth = Tokens.Metric.hairline
        thumb.borderColor = NSColor.black.withAlphaComponent(0.08).cgColor
        layer?.addSublayer(thumb)
        notch.backgroundColor = NSColor(white: 0.32, alpha: 1).cgColor
        layer?.addSublayer(notch)
        toolTip = String(localized: "Gradient Direction", comment: "Tooltip and accessibility label of the dial that turns a space's gradient, in the space editor.")
        setAccessibilityRole(.slider)
        setAccessibilityLabel(String(localized: "Gradient Direction", comment: "Tooltip and accessibility label of the dial that turns a space's gradient, in the space editor."))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let outer = min(bounds.width, bounds.height) / 2
        let ringRadius = outer - 5
        let thumbRadius = ringRadius - 3.5
        let a = angle * .pi / 180
        Tokens.Motion.withoutAnimation {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                ticks.fillColor = Tokens.Color.textTertiary.withAlphaComponent(0.6).cgColor
                lit.fillColor = Tokens.Color.textPrimary.cgColor
                ring.borderColor = Tokens.Color.panelEdge.cgColor
                ring.colors = [colors.0.cgColor, colors.1.cgColor]
                thumb.shadowColor = NSColor.black.withAlphaComponent(0.25).cgColor
            }
            ring.frame = CGRect(x: c.x - ringRadius, y: c.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)
            ring.cornerRadius = ringRadius
            // The ring runs the way the window does: from the first color to the second, along the angle.
            let dx = cos(a) / 2, dy = sin(a) / 2
            ring.startPoint = CGPoint(x: 0.5 - dx, y: 0.5 - dy)
            ring.endPoint = CGPoint(x: 0.5 + dx, y: 0.5 + dy)
            thumb.frame = CGRect(x: c.x - thumbRadius, y: c.y - thumbRadius, width: thumbRadius * 2, height: thumbRadius * 2)
            thumb.cornerRadius = thumbRadius
            let ticksPath = CGMutablePath(), litPath = CGMutablePath()
            let nearest = Int((angle / 15).rounded()) % 24
            for i in 0..<24 {
                let t = Double(i) / 24 * 2 * .pi
                let size: CGFloat = i % 3 == 0 ? 1.1 : 0.7
                let p = CGPoint(x: c.x + cos(t) * (outer - 1.5), y: c.y + sin(t) * (outer - 1.5))
                let dot = CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)
                if i == nearest { litPath.addEllipse(in: dot.insetBy(dx: -0.5, dy: -0.5)) } else { ticksPath.addEllipse(in: dot) }
            }
            ticks.path = ticksPath
            ticks.frame = bounds
            lit.path = litPath
            lit.frame = bounds
            // The notch turns with the knob, from near the middle out toward the second color.
            let length = thumbRadius * 0.6
            notch.bounds = CGRect(x: 0, y: 0, width: length, height: 2)
            notch.cornerRadius = 1
            let reach = thumbRadius - 2.5 - length / 2
            notch.position = CGPoint(x: c.x + cos(a) * reach, y: c.y + sin(a) * reach)
            notch.setAffineTransform(CGAffineTransform(rotationAngle: a))
        }
        let degrees = Int(angle)
        setAccessibilityValue(String(localized: "\(degrees) degrees", comment: "VoiceOver, the gradient dial's angle in the space editor, like “90 degrees”."))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    private func angle(at event: NSEvent) -> Double {
        let p = convert(event.locationInWindow, from: nil)
        var a = atan2(p.y - bounds.midY, p.x - bounds.midX) * 180 / .pi
        if a < 0 { a += 360 }
        // Settles on the eight main directions when close.
        let nearest = (a / 45).rounded() * 45
        return abs(nearest - a) < 8 ? nearest.truncatingRemainder(dividingBy: 360) : a
    }

    /// A light tap under your finger at each main direction, as a detent would give.
    private func detent() {
        let step = Int((angle / 45).rounded()) % 8
        guard angle.truncatingRemainder(dividingBy: 45) == 0, step != lastDetent else { return }
        lastDetent = step
        Haptics.snap()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        NSCursor.closedHand.push()
        lastDetent = Int((angle / 45).rounded()) % 8
        angle = angle(at: event)
        detent()
        onChange?(angle, false)
        window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            Tokens.Motion.withoutAnimation {
                self.angle = self.angle(at: event)
                self.layoutSubtreeIfNeeded()
            }
            self.detent()
            if event.type == .leftMouseUp {
                stop.pointee = true
                NSCursor.pop()
                self.onChange?(self.angle, true)
            } else {
                self.onChange?(self.angle, false)
            }
        }
    }

    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .openHand) } }

    // MARK: Keyboard

    private lazy var focus = KeyboardFocus(self)
    override var acceptsFirstResponder: Bool { isEnabled && focus.accepts }
    override var canBecomeKeyView: Bool { isEnabled && focus.accepts && !isHiddenOrHasHiddenAncestor }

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

    private var focusShape: CGPath { CGPath(ellipseIn: bounds.insetBy(dx: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2), dy: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2)), transform: nil) }

    /// Any arrow turns it a step of 15°.
    override func keyDown(with event: NSEvent) {
        guard let arrow = KeyboardFocus.arrow(event) else { super.keyDown(with: event); return }
        angle = (angle + arrow.step * 15 + 360).truncatingRemainder(dividingBy: 360)
        onChange?(angle, true)
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard isEnabled else { return false }
        angle = (angle + 45).truncatingRemainder(dividingBy: 360); onChange?(angle, true); return true
    }
    override func accessibilityPerformDecrement() -> Bool {
        guard isEnabled else { return false }
        angle = (angle + 315).truncatingRemainder(dividingBy: 360); onChange?(angle, true); return true
    }
}

/// One of the space's own colors in the Colors row: a round swatch like a preset's, ringed when its knob is the
/// selected one on the wheel. The second carries a small × that takes it away.
final class ColorChip: InteractiveView {
    var color: NSColor = .white { didSet { stateDidChange(animated: false) } }
    /// Set for the second color: the × that removes it, and the same for VoiceOver.
    var onRemove: (() -> Void)? {
        didSet {
            setAccessibilityCustomActions(onRemove == nil ? nil : [
                NSAccessibilityCustomAction(name: String(localized: "Remove second colour", comment: "VoiceOver action on the second color's chip in the space editor: ends the gradient.")) { [weak self] in self?.onRemove?(); return true },
            ])
        }
    }
    private let fill = CALayer()
    private let ring = CALayer()
    private let badge = RemoveBadge()

    init(label: String) {
        super.init(frame: .zero)
        layer?.masksToBounds = false
        layer?.addSublayer(ring)
        layer?.addSublayer(fill)
        layer?.addSublayer(badge.layer)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        stateDidChange(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }

    /// Whether a click landed on the ×.
    func hitsBadge(_ event: NSEvent) -> Bool {
        onRemove != nil && badge.hits(convert(event.locationInWindow, from: nil))
    }

    override func stateDidChange(animated: Bool) {
        Tokens.Motion.withoutAnimation {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                ring.frame = bounds
                ring.cornerRadius = bounds.width / 2
                ring.borderWidth = 2
                ring.borderColor = (isSelected ? Tokens.Color.textPrimary : isHovered ? Tokens.Color.swatchHoverRing : .clear).cgColor
                let inset: CGFloat = isSelected ? 4 : 1.5
                fill.frame = bounds.insetBy(dx: inset, dy: inset)
                fill.cornerRadius = fill.frame.width / 2
                fill.backgroundColor = color.cgColor
                fill.borderWidth = Tokens.Metric.hairline
                fill.borderColor = Tokens.Color.textTertiary.withAlphaComponent(0.3).cgColor
            }
            badge.place(in: bounds)
            // Always there on the second color, so taking the gradient away is as plain as adding it.
            badge.isHidden = onRemove == nil
        }
        setAccessibilityValue(NSNumber(value: isSelected ? 1 : 0))
    }
}

/// The × on a chip's corner that removes what the chip holds.
final class RemoveBadge {
    let layer = CALayer()
    private static let side: CGFloat = 14
    private let cross = CAShapeLayer()
    var isHidden: Bool {
        get { layer.isHidden }
        set { layer.isHidden = newValue }
    }

    init() {
        layer.backgroundColor = NSColor(white: 0.3, alpha: 1).cgColor
        layer.borderColor = NSColor.white.cgColor
        layer.borderWidth = 1.5
        layer.isHidden = true
        cross.strokeColor = NSColor.white.cgColor
        cross.lineWidth = 1.4
        cross.lineCap = .round
        layer.addSublayer(cross)
    }

    /// On the top right corner of `bounds`, a little past it.
    func place(in bounds: CGRect) {
        let side = Self.side, m = side / 2, r: CGFloat = 2.6
        layer.frame = CGRect(x: bounds.maxX - side + 3, y: -3, width: side, height: side)
        layer.cornerRadius = m
        let path = CGMutablePath()
        path.move(to: CGPoint(x: m - r, y: m - r))
        path.addLine(to: CGPoint(x: m + r, y: m + r))
        path.move(to: CGPoint(x: m + r, y: m - r))
        path.addLine(to: CGPoint(x: m - r, y: m + r))
        cross.path = path
        cross.frame = layer.bounds
    }

    /// Whether `point` (in the superview's coordinates) is on it or close by.
    func hits(_ point: CGPoint) -> Bool { !layer.isHidden && layer.frame.insetBy(dx: -2, dy: -2).contains(point) }
}

/// An empty round slot with a +, beside the space's color: click it for a second color and a gradient.
final class AddColorSlot: InteractiveView {
    private let outline = CAShapeLayer()
    private let plus = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        outline.fillColor = nil
        outline.lineWidth = 1.2
        outline.lineDashPattern = [3, 2.5]
        layer?.addSublayer(outline)
        plus.lineWidth = 1.5
        plus.lineCap = .round
        layer?.addSublayer(plus)
        toolTip = String(localized: "Add Second Colour", comment: "Tooltip and accessibility label of the slot that adds a gradient's second color, in the space editor.")
        setAccessibilityRole(.button)
        setAccessibilityLabel(String(localized: "Add Second Colour", comment: "Tooltip and accessibility label of the slot that adds a gradient's second color, in the space editor."))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        stateDidChange(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }

    override func stateDidChange(animated: Bool) {
        Tokens.Motion.withoutAnimation {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
                outline.frame = bounds
                outline.path = CGPath(ellipseIn: rect, transform: nil)
                outline.strokeColor = (isHovered ? Tokens.Color.textSecondary : Tokens.Color.textTertiary).cgColor
                outline.fillColor = isHovered ? Tokens.Color.fieldFill.cgColor : nil
                plus.strokeColor = (isHovered ? Tokens.Color.textPrimary : Tokens.Color.textSecondary).cgColor
            }
            let path = CGMutablePath()
            let c = CGPoint(x: bounds.midX, y: bounds.midY), r: CGFloat = 4.5
            path.move(to: CGPoint(x: c.x - r, y: c.y))
            path.addLine(to: CGPoint(x: c.x + r, y: c.y))
            path.move(to: CGPoint(x: c.x, y: c.y - r))
            path.addLine(to: CGPoint(x: c.x, y: c.y + r))
            plus.frame = bounds
            plus.path = path
        }
    }
}
#endif
