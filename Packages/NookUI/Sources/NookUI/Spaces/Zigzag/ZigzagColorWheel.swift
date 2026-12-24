#if os(macOS)
// Copied from Zigzag (https://github.com/ZigaoWang/zigzag), Copyright 2026 Zigao Wang,
// licensed under the Apache License 2.0 (docs/albor/licenses/Zigzag-LICENSE). Albor is GPL-3.0;
// Apache-2.0 code may be included in it. The source is Zigzag/Sidebar/SpaceEditor.swift, lines 3-373 (ColorWheel, KnobElement, WheelKnob).
// Changes from the original: none yet; its support types come from ZigzagSupport.swift.

import AppKit

/// The space's color wheel: a disc of small dots, each painted the very color it gives. Around the disc picks the
/// hue, and out from the middle how much of it: the rim is the color at its fullest, the middle no color at all,
/// white, a gray or black. Every dot shows at the depth the Shade slider sets. Drag a knob, or click anywhere to bring
/// the selected knob there. With two colors there are two knobs; clicking one selects it.
final class ColorWheel: NSView {
    struct Spot: Equatable {
        var hue: Double
        /// How much color, from none in the middle (0) to all of it at the rim (1).
        var amount: Double
    }

    /// Its height in the space editor, and the least it shrinks to in a short window.
    static let fullHeight: CGFloat = 200, minimumHeight: CGFloat = 140

    /// One or two: the color, or where a gradient starts and ends.
    private(set) var spots: [Spot] = [Spot(hue: 0.6, amount: 1)]
    /// How deep each knob's color is, for its fill.
    private(set) var depths: [Double] = [0.3]
    /// The knob the wheel, the Shade slider and VoiceOver act on.
    private(set) var selected = 0
    /// Called while dragging (`final` false) and once on release (`final` true), with which knob moved.
    var onChange: ((Int, Spot, Bool) -> Void)?
    /// A knob was clicked and is now the selected one.
    var onSelect: ((Int) -> Void)?

    private let dots = CALayer()
    /// A faint disc behind the dots, so the wheel stays round where its deepest colors meet a dark panel.
    private let disc = CALayer()
    private let knobs = [WheelKnob(), WheelKnob()]
    /// With a gradient, a line from one knob to the other: the two are one gradient, from here to there.
    private let link = CAShapeLayer()
    private var paintedSize: CGSize = .zero
    private var paintedDepth: Double = -1
    private var pressed: Int?
    private var shownCount = 1
    private let elements = [KnobElement(), KnobElement()]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(disc)
        layer?.addSublayer(dots)
        link.fillColor = nil
        link.strokeColor = NSColor.white.cgColor
        link.lineWidth = 2
        link.lineCap = .round
        link.shadowColor = NSColor.black.cgColor
        link.shadowOpacity = 0.25
        link.shadowRadius = 1.5
        link.shadowOffset = .zero
        layer?.addSublayer(link)
        knobs.forEach { layer?.addSublayer($0.layer) }
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Colour", comment: "Accessibility label of the color wheel in the space editor."))
        for (i, element) in elements.enumerated() {
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.slider)
            element.setAccessibilityLabel(i == 0 ? String(localized: "Colour", comment: "VoiceOver, in the space editor's color wheel: the knob of the space's color.") : String(localized: "Second colour", comment: "VoiceOver, in the space editor's color wheel: the knob of a gradient's second color."))
            element.step = { [weak self] amount, hue in self?.nudge(i, amount: amount, hue: hue) }
            element.addHueActions()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    /// Shows these spots, the dots at the selected one's depth; `animated` glides the knobs there, as when a preset is
    /// picked, and a second knob comes out of the first.
    func show(_ spots: [Spot], depths: [Double], selected: Int, animated: Bool) {
        self.spots = spots
        self.depths = depths
        self.selected = min(selected, spots.count - 1)
        if abs(depths[self.selected] - paintedDepth) > 0.001 { paintDots() }
        placeKnobs(animated: animated && !Tokens.Motion.reduceMotion)
    }

    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    /// Room for a whole knob, and a little more, around the dots, so one at the rim never leaves the wheel's frame.
    private var radius: CGFloat { min(bounds.width, bounds.height) / 2 - 14 }

    func point(_ spot: Spot) -> CGPoint {
        let a = spot.hue * 2 * .pi - .pi / 2
        let r = radius * CGFloat(spot.amount)
        return CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
    }

    private func spot(at p: CGPoint, keeping hue: Double) -> Spot {
        let dx = p.x - center.x, dy = p.y - center.y
        let amount = min(Double(hypot(dx, dy) / radius), 1)
        // Right in the middle every hue is the same gray: keep the one it had.
        guard amount > 0.03 else { return Spot(hue: hue, amount: amount) }
        var h = (atan2(dy, dx) + .pi / 2) / (2 * .pi)
        if h < 0 { h += 1 }
        return Spot(hue: Double(h), amount: amount)
    }

    override func layout() {
        super.layout()
        if bounds.size != paintedSize { paintDots() }
        Tokens.Motion.withoutAnimation {
            let r = radius + 6
            disc.frame = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            disc.cornerRadius = r
            effectiveAppearance.performAsCurrentDrawingAppearance { disc.backgroundColor = Tokens.Color.fieldFill.cgColor }
        }
        placeKnobs(animated: false)
    }

    /// The dots on a honeycomb, so the disc's edge reads round, painted again whenever the depth changes.
    private func paintDots() {
        paintedSize = bounds.size
        let depth = depths[min(selected, depths.count - 1)]
        paintedDepth = depth
        let scale = window?.backingScaleFactor ?? 2
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        let step: CGFloat = 9.6, size: CGFloat = 6
        let rowStep = step * 0.866
        let rows = Int(radius / rowStep)
        for row in -rows...rows {
            let y = center.y + CGFloat(row) * rowStep
            let offset = row % 2 == 0 ? 0 : step / 2
            let columns = Int(radius / step) + 1
            for column in -columns...columns {
                let x = center.x + CGFloat(column) * step + offset
                guard hypot(x - center.x, y - center.y) <= radius - size / 2 + 0.5 else { continue }
                let spot = spot(at: CGPoint(x: x, y: y), keeping: 0)
                context.setFillColor(SpaceColor.paint(hue: spot.hue, depth: depth, tint: spot.amount).cgColor)
                context.fillEllipse(in: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
            }
        }
        Tokens.Motion.withoutAnimation {
            dots.frame = bounds
            dots.contentsScale = scale
            dots.contents = context.makeImage()
        }
    }

    private func placeKnobs(animated: Bool) {
        // A second knob just added starts on the first and slides out from it.
        if animated, spots.count > shownCount, spots.count > 1 {
            Tokens.Motion.withoutAnimation {
                knobs[1].layer.position = point(spots[0])
                knobs[1].layer.isHidden = false
            }
        }
        shownCount = spots.count
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Tokens.Motion.state)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        for (i, knob) in knobs.enumerated() {
            knob.layer.isHidden = i >= spots.count
            guard i < spots.count else { continue }
            knob.layer.position = point(spots[i])
            knob.fill = SpaceColor.paint(hue: spots[i].hue, depth: depths[i], tint: spots[i].amount)
            // With two, the one not selected sits a little smaller and lower.
            knob.isSelected = spots.count == 1 || i == selected
            knob.layer.zPosition = pressed == i ? 3 : i == selected ? 2 : 1
        }
        if spots.count > 1 {
            let path = CGMutablePath()
            path.move(to: point(spots[0]))
            path.addLine(to: point(spots[1]))
            link.frame = bounds
            link.path = path
            link.isHidden = false
        } else {
            link.isHidden = true
        }
        CATransaction.commit()
        for (i, element) in elements.enumerated() where i < spots.count {
            let p = point(spots[i])
            element.setAccessibilityFrameInParentSpace(NSRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24))
            element.setAccessibilityValue(Self.describe(spots[i]))
        }
        setAccessibilityChildren(Array(elements.prefix(spots.count)))
    }

    /// What VoiceOver says for a knob: the color's family, and how much of it.
    static func describe(_ spot: Spot) -> String {
        guard spot.amount > 0.005 else { return String(localized: "No colour", comment: "VoiceOver, in the space editor's color wheel: the knob sits in the middle, white.") }
        let red = String(localized: "Red", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
        let names: [(Double, String)] = [(0.04, red), (0.11, String(localized: "Orange", comment: "VoiceOver, in the space editor's color wheel: a color's family.")),
                                         (0.18, String(localized: "Yellow", comment: "VoiceOver, in the space editor's color wheel: a color's family.")), (0.43, String(localized: "Green", comment: "VoiceOver, in the space editor's color wheel: a color's family.")),
                                         (0.53, String(localized: "Teal", comment: "VoiceOver, in the space editor's color wheel: a color's family.")), (0.7, String(localized: "Blue", comment: "VoiceOver, in the space editor's color wheel: a color's family.")),
                                         (0.83, String(localized: "Purple", comment: "VoiceOver, in the space editor's color wheel: a color's family.")), (0.96, String(localized: "Pink", comment: "VoiceOver, in the space editor's color wheel: a color's family.")), (1.01, red)]
        let name = names.first { spot.hue < $0.0 }?.1 ?? red
        let amount = Int((spot.amount * 100).rounded())
        return String(localized: "\(name), \(amount) percent colour", comment: "VoiceOver, in the space editor's color wheel: a knob's color family, then how much color, like “Blue, 40 percent color”.")
    }

    /// Within a knob's reach, clicking takes hold of it without moving it.
    private func knob(at p: CGPoint) -> Int? {
        let distances = spots.indices.map { (index: $0, distance: hypot(point(spots[$0]).x - p.x, point(spots[$0]).y - p.y)) }
        // Over both, the nearer one wins; the selected one only when they sit on the same spot.
        let hits = distances.filter { $0.distance <= 14 }
        guard let nearest = hits.min(by: { $0.distance < $1.distance }) else { return nil }
        return hits.first { $0.index == selected && $0.distance - nearest.distance < 1 }?.index ?? nearest.index
    }

    /// A press on the wheel: the knob it holds, how far off that knob's center, and whether it has moved it yet.
    struct Grab: Equatable {
        let index: Int
        let grip: CGPoint
        var moved: Bool
    }

    /// On a knob it takes hold of it; anywhere else the selected knob comes there.
    func press(at p: CGPoint) -> Grab {
        let held = knob(at: p)
        let index = held ?? selected
        // Grabbed off-center, a knob keeps that offset rather than jumping under the pointer.
        let grip = held.map { CGPoint(x: point(spots[$0]).x - p.x, y: point(spots[$0]).y - p.y) } ?? .zero
        if index != selected {
            selected = index
            onSelect?(index)
        }
        pressed = index
        let grab = Grab(index: index, grip: grip, moved: held == nil)
        if grab.moved { move(index, to: p, final: false) } else { placeKnobs(animated: false) }
        return grab
    }

    func drag(_ grab: inout Grab, to p: CGPoint) {
        grab.moved = true
        move(grab.index, to: CGPoint(x: p.x + grab.grip.x, y: p.y + grab.grip.y), final: false)
    }

    func release(_ grab: Grab, at p: CGPoint) {
        pressed = nil
        if grab.moved { move(grab.index, to: CGPoint(x: p.x + grab.grip.x, y: p.y + grab.grip.y), final: true) } else { placeKnobs(animated: false) }
    }

    override func mouseDown(with event: NSEvent) {
        var grab = press(at: convert(event.locationInWindow, from: nil))
        window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            let q = self.convert(event.locationInWindow, from: nil)
            if event.type == .leftMouseUp {
                stop.pointee = true
                self.release(grab, at: q)
            } else {
                self.drag(&grab, to: q)
            }
        }
    }

    private func move(_ index: Int, to p: CGPoint, final: Bool) {
        guard index < spots.count else { return }
        var spot = spot(at: p, keeping: spots[index].hue)
        // The middle holds on a little, with a tap, so no color at all is easy to land on.
        if spot.amount < 0.07 {
            if spots[index].amount > 0 { Haptics.snap() }
            spot.amount = 0
        }
        spots[index] = spot
        placeKnobs(animated: false)
        onChange?(index, spot, final)
    }

    #if DEBUG
    func debugKnobs() -> [CGPoint] { spots.map(point) }
    #endif

    /// VoiceOver: more or less color, or the next hue around.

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

    /// Around the disc itself, not the room the view gives it.
    private var focusShape: CGPath { CGPath(ellipseIn: disc.frame.insetBy(dx: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2), dy: -(Tokens.Metric.focusGap + Tokens.Metric.focusRing / 2)), transform: nil) }

    /// Left and right turn the selected knob's hue; up and down give it more color or less.
    override func keyDown(with event: NSEvent) {
        guard let arrow = KeyboardFocus.arrow(event) else { super.keyDown(with: event); return }
        nudge(selected, amount: arrow.vertical ? arrow.step * 0.05 : 0, hue: arrow.vertical ? 0 : arrow.step / 36)
    }

    private func nudge(_ index: Int, amount: Double, hue: Double) {
        guard index < spots.count else { return }
        var spot = spots[index]
        spot.amount = min(max(spot.amount + amount, 0), 1)
        spot.hue = (spot.hue + hue + 1).truncatingRemainder(dividingBy: 1)
        spots[index] = spot
        placeKnobs(animated: false)
        onChange?(index, spot, true)
    }
}

/// A knob on the wheel, for VoiceOver: up and down is how much color, and two actions turn it to the next hue.
nonisolated private final class KnobElement: NSAccessibilityElement {
    var step: (@MainActor @Sendable (Double, Double) -> Void)?

    func addHueActions() {
        let step = step
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: String(localized: "Next hue", comment: "VoiceOver, in the space editor's color wheel: an action that turns the knob to the next hue.")) { MainActor.assumeIsolated { step?(0, 1 / 12) }; return true },
            NSAccessibilityCustomAction(name: String(localized: "Previous hue", comment: "VoiceOver, in the space editor's color wheel: an action that turns the knob to the previous hue.")) { MainActor.assumeIsolated { step?(0, -1 / 12) }; return true },
        ])
    }

    override func accessibilityPerformIncrement() -> Bool {
        let step = step
        MainActor.assumeIsolated { step?(0.1, 0) }
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        let step = step
        MainActor.assumeIsolated { step?(-0.1, 0) }
        return true
    }
}

/// A knob on the wheel: the chosen color in a white ring, lifted by a soft shadow.
private final class WheelKnob {
    let layer = CALayer()
    private let inner = CALayer()
    var fill: NSColor = .white { didSet { inner.backgroundColor = fill.cgColor } }
    var isSelected = true {
        didSet {
            layer.setAffineTransform(isSelected ? .identity : CGAffineTransform(scaleX: 0.8, y: 0.8))
            layer.shadowOpacity = isSelected ? 0.3 : 0.18
        }
    }

    init() {
        let size: CGFloat = 24
        layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        layer.cornerRadius = size / 2
        layer.backgroundColor = .white
        layer.shadowColor = .black
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
        inner.frame = layer.bounds.insetBy(dx: 3.5, dy: 3.5)
        inner.cornerRadius = inner.frame.width / 2
        inner.borderWidth = Tokens.Metric.hairline
        inner.borderColor = NSColor.black.withAlphaComponent(0.12).cgColor
        layer.addSublayer(inner)
    }
}
#endif
