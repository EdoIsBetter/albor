#if os(macOS)
// Copied from Zigzag (https://github.com/ZigaoWang/zigzag), Copyright 2026 Zigao Wang,
// licensed under the Apache License 2.0 (docs/albor/licenses/Zigzag-LICENSE). Albor is GPL-3.0;
// Apache-2.0 code may be included in it. The source is Zigzag/Design/Controls.swift (SlidingSwitch, SegmentElement).
// Changes from the original: `Label` is `ZigzagLabel`, so it does not hide SwiftUI's; its support types come from
// ZigzagSupport.swift.

import AlborYabPanel
import AppKit

/// A few choices on one soft track, the chosen one on a raised pill that slides to it. Words or icons; every
/// two- or three-way choice in Zigzag uses this, so they all look and move the same.
final class SlidingSwitch: NSView {
    /// `styled` shows its title in its own font (the Reader's "Serif" in a serif).
    enum Item { case text(String), styled(String, NSFont), symbol(String, toolTip: String) }
    var selectedIndex = 0 { didSet { if oldValue != selectedIndex { layoutPill(animated: window != nil) } } }
    var onChange: ((Int) -> Void)?
    /// One choice that's on or off (a file's Wrap): a click turns it off, -1, and on again; the pill shows while on.
    var toggles = false {
        didSet {
            setAccessibilityRole(toggles ? .checkBox : .radioGroup)
            setAccessibilityChildren(toggles ? [] : segments)
            if toggles, case .text(let title) = items.first { setAccessibilityLabel(title) }
        }
    }
    /// Off: faded, and clicks and VoiceOver presses do nothing; it keeps showing what's chosen.
    var isEnabled = true {
        didSet {
            alphaValue = isEnabled ? 1 : Tokens.Opacity.disabled
            setAccessibilityEnabled(isEnabled)
        }
    }
    private let items: [Item]
    private let track = ColorView(color: Tokens.Color.fieldFill)
    private let pill = ColorView(color: Tokens.Color.panelBackground)
    private var labels: [ZigzagLabel] = []
    private var icons: [NSImageView] = []
    private let inset: CGFloat = 3

    init(_ items: [Item]) {
        self.items = items
        super.init(frame: .zero)
        for view in [track, pill] {
            view.wantsLayer = true
            view.layer?.cornerCurve = .continuous
            addSubview(view)
        }
        pill.layer?.shadowOpacity = 1
        pill.layer?.shadowRadius = 1.5
        pill.layer?.shadowOffset = CGSize(width: 0, height: -0.5)
        for item in items {
            switch item {
            case .text(let title), .styled(let title, _):
                var font = Tokens.Font.body(.medium)
                if case .styled(_, let own) = item { font = own }
                let label = ZigzagLabel(title, font: font, color: Tokens.Color.textSecondary)
                labels.append(label)
                addSubview(label)
            case .symbol(let name, let tip):
                let icon = NSImageView(image: Tokens.Symbol.image(name))
                icon.imageScaling = .scaleNone
                icon.yabTip(tip)   // Albor: its own tooltip
                icons.append(icon)
                addSubview(icon)
            }
        }
        // One VoiceOver group with radio-button segments.
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        // One radio button per choice for VoiceOver, each chosen with a press.
        segments = items.enumerated().map { i, item in
            let element = SegmentElement()
            element.setAccessibilityParent(self)
            switch item {
            case .text(let title), .styled(let title, _): element.setAccessibilityLabel(title)
            case .symbol(_, let tip): element.setAccessibilityLabel(tip)
            }
            element.press = { [weak self] in self?.choose(i) }
            return element
        }
        setAccessibilityChildren(segments)
    }

    private var segments: [SegmentElement] = []

    private func choose(_ index: Int) {
        guard isEnabled else { return }
        if toggles {
            selectedIndex = selectedIndex == index ? -1 : index
            onChange?(selectedIndex)
            return
        }
        guard index != selectedIndex else { return }
        selectedIndex = index
        onChange?(index)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Equal segments; when a title is wider than its equal share (a longer language), each segment gets its
    /// title's width and the room left over is shared equally.
    private var segmentWidths: [CGFloat] {
        let count = max(items.count, 1)
        let total = bounds.width - inset * 2
        let equal = Array(repeating: total / CGFloat(count), count: count)
        guard labels.count == items.count else { return equal }
        let needs = labels.map { $0.inkWidth + ZigzagLabel.inset * 2 }
        let sum = needs.reduce(0, +)
        guard needs.contains(where: { $0 > equal[0] }), sum > 0 else { return equal }
        // Too long for the switch even so: each gives up the same share of its title.
        guard sum <= total else { return needs.map { $0 * total / sum } }
        let spare = (total - sum) / CGFloat(count)
        return needs.map { $0 + spare }
    }

    /// Each segment as wide as the longest title needs, with room either side.
    var fittingWidth: CGFloat {
        let widest = max(labels.map(\.inkWidth).max() ?? 0, icons.isEmpty ? 0 : Tokens.Space.x4)
        return ceil(inset * 2 + CGFloat(items.count) * max(widest + Tokens.Space.x3 * 2, Tokens.Space.x12))
    }

    override func accessibilityValue() -> Any? { toggles ? (selectedIndex == 0 ? 1 : 0) : super.accessibilityValue() }
    override func accessibilityPerformPress() -> Bool {
        guard toggles else { return super.accessibilityPerformPress() }
        choose(0)
        return true
    }

    private func segment(_ i: Int) -> NSRect {
        let widths = segmentWidths
        return NSRect(x: inset + widths.prefix(i).reduce(0, +), y: inset, width: widths[i], height: bounds.height - inset * 2)
    }

    override func layout() {
        super.layout()
        track.frame = bounds
        track.layer?.cornerRadius = min(bounds.height / 2, Tokens.Radius.field + inset)
        // Each title spans its whole segment, centered, so bold or not it sits in the middle.
        for (i, label) in labels.enumerated() {
            let r = segment(i)
            label.alignment = .center
            label.frame = NSRect(x: r.minX, y: r.minY + label.centeredY(in: r.height), width: r.width, height: label.lineHeight)
        }
        for (i, icon) in icons.enumerated() { icon.frame = segment(i) }
        for (i, element) in segments.enumerated() { element.setAccessibilityFrameInParentSpace(segment(i)) }
        layoutPill(animated: false)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            pill.layer?.shadowColor = NSColor.black.withAlphaComponent(0.14).cgColor
        }
    }

    private func layoutPill(animated: Bool) {
        let target = segment(max(selectedIndex, 0))
        pill.isHidden = selectedIndex < 0
        // Concentric with the track: the pill's corners follow the track's at the same inset.
        pill.layer?.cornerRadius = max((track.layer?.cornerRadius ?? 0) - inset, 0)
        // The same glide as every moving selection: from where it's drawn, eased out; from the keyboard or with
        // Reduce Motion it simply lands (`Motion.glide` skips the movement then).
        if animated && !Tokens.Motion.isFromKey && pill.frame.width > 0 {
            Tokens.Motion.glide(pill, to: target, duration: Tokens.Motion.highlightGlide, timing: Tokens.Motion.easeOut)
        } else {
            pill.layer?.removeAnimation(forKey: "glide")
            Tokens.Motion.withoutAnimation { pill.frame = target }
        }
        for (i, label) in labels.enumerated() {
            label.textColor = i == selectedIndex ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
        }
        for (i, icon) in icons.enumerated() { icon.contentTintColor = i == selectedIndex ? Tokens.Color.textPrimary : Tokens.Color.icon }
        for (i, element) in segments.enumerated() { element.setAccessibilityValue(i == selectedIndex ? 1 : 0) }
    }

    /// The labels span whole segments, so a click anywhere lands on the switch, not on a label.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        choose((0..<items.count).first { x < segment($0).maxX } ?? items.count - 1)
    }
}

/// One choice of a sliding switch, for VoiceOver: a radio button that a press chooses.
nonisolated private final class SegmentElement: NSAccessibilityElement {
    var press: (@MainActor () -> Void)?

    override init() {
        super.init()
        setAccessibilityRole(.radioButton)
    }

    override func accessibilityPerformPress() -> Bool {
        let press = press
        MainActor.assumeIsolated { press?() }
        return true
    }
}
#endif
