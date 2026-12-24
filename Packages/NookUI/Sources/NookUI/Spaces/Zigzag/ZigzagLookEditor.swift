#if os(macOS)
// Albor's space look editor, built from Zigzag's controls (https://github.com/ZigaoWang/zigzag, Copyright 2026
// Zigao Wang, Apache License 2.0, docs/albor/licenses/Zigzag-LICENSE): the dot color wheel, the sliders, the
// color chips with the add-a-second-color slot and the direction dial, the sliding switch, and the preset
// swatches, all copied from its SpaceEditor.swift and Controls.swift. The layout follows Zigzag's `SpaceLookEditor`
// (presets, the wheel, Shade, Colors, then how the window is finished); the mapping onto `SpaceTheme` is Albor's.

import SwiftUI
import AppKit
import NookDesign
import NookTabsCore
import NookWeb

/// A preset: a round swatch of the look, ringed when it's the one in use. A see-through one is a piece of its glass:
/// the color over a faint checkerboard, lit along its top. A grainy one shows its grain. (Zigzag's `LookSwatch`,
/// drawn from an Albor theme; its tooltip is the look's name.)
final class AlborLookSwatch: NSView {
    let preset: ZigzagPreset
    var onPick: (() -> Void)?
    var isSelected = false { didSet { if oldValue != isSelected { needsLayout = true } } }
    private var isHovered = false { didSet { if oldValue != isHovered { needsLayout = true } } }
    private let fill = CAGradientLayer()
    private let checker = CALayer()
    private let grain = CALayer()
    private let ring = CALayer()
    private let shine = CAGradientLayer()

    init(_ preset: ZigzagPreset) {
        self.preset = preset
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(ring)
        layer?.addSublayer(checker)
        layer?.addSublayer(fill)
        fill.masksToBounds = true
        checker.masksToBounds = true
        let glass = preset.theme.intensity < 0.995
        checker.isHidden = !glass
        checker.backgroundColor = NSColor(patternImage: Checker.image).cgColor
        checker.opacity = 0.45
        shine.isHidden = !glass
        shine.colors = [NSColor.white.withAlphaComponent(0.55).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
        shine.startPoint = CGPoint(x: 0.5, y: 0)
        shine.endPoint = CGPoint(x: 0.5, y: 0.55)
        grain.isHidden = preset.theme.grain == 0
        grain.backgroundColor = MaterialImages.grain.cgColor
        grain.opacity = Float(min(1, preset.theme.grain * 0.3))
        if preset.theme.overlay.isAlborMaterial, let tile = FilmGrain.image(preset.theme.overlay) {
            // A material shows as itself, stronger than on the sidebar so it reads at this size.
            grain.backgroundColor = NSColor(patternImage: NSImage(cgImage: tile, size: NSSize(width: tile.width / 2, height: tile.height / 2))).cgColor
            grain.opacity = 0.2
        }
        fill.addSublayer(grain)
        fill.addSublayer(shine)
        toolTip = preset.name
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(preset.name)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeInKeyWindow], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { onPick?() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsLayout = true }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                SwatchRing.draw(ring: ring, fill: fill, in: bounds, selected: isSelected, hovered: isHovered,
                                chosen: Tokens.Color.textPrimary.withAlphaComponent(0.85))
                checker.frame = fill.frame
                checker.cornerRadius = fill.cornerRadius
                // The look as the chrome draws it, in light.
                let resolved = preset.theme.resolve(systemDark: false)
                let glass = preset.theme.intensity < 0.995
                let colors = resolved.stops.map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: glass ? 0.92 : 1).cgColor }
                fill.colors = colors.count > 1 ? [colors.first!, colors.last!] : colors
                grain.frame = fill.bounds
                shine.frame = fill.bounds
                let ends = preset.theme.second == nil
                    ? (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
                    : (CGPoint(x: 0.2, y: 0.1), CGPoint(x: 0.8, y: 0.9))
                fill.startPoint = ends.0
                fill.endPoint = ends.1
            }
        }
        setAccessibilityValue(NSNumber(value: isSelected ? 1 : 0))
    }
}

/// The editor, every control always in its place (Zigzag's rule), so nothing moves as you change it.
final class AlborLookEditor: NSView {
    static let width: CGFloat = 268
    private static let columnGap: CGFloat = 24
    private static let wideWheelHeight: CGFloat = 164
    static let wideWidth = width * 2 + columnGap
    /// Ten: two families of five to a row.
    private static let columns = 10
    private static let sliderHeight: CGFloat = 30
    private static let dialSize: CGFloat = 40
    private static let chipSize: CGFloat = 26
    private static let gap = Tokens.Space.x3
    private static let labelWidth: CGFloat = 100
    private static let presetCount = ZigzagPreset.all.count
    private static var presetRows: Int { (presetCount + columns - 1) / columns }
    private static var dividerHeight: CGFloat { gap + Tokens.Metric.hairline + gap }

    private static var hasClearGlass: Bool { if #available(macOS 26.0, *) { true } else { false } }

    static var height: CGFloat {
        var h = CGFloat(presetRows) * SwatchRing.side + CGFloat(presetRows - 1) * Tokens.Space.x2 + gap
        h += ColorWheel.fullHeight + gap
        h += sliderHeight + gap                          // Shade
        h += dialSize + dividerHeight                    // Colors
        h += (sliderHeight + gap) * 3                    // Appearance, Transparency, Texture
        h += sliderHeight + gap                          // Glass
        h += sliderHeight + gap                          // Pattern
        h += 22                                          // Reset
        return h
    }

    private static var colorsHeight: CGFloat {
        CGFloat(presetRows) * SwatchRing.side + CGFloat(presetRows - 1) * Tokens.Space.x2
            + wideWheelHeight + sliderHeight + gap * 3
    }

    static var wideHeight: CGFloat {
        max(colorsHeight, dialSize + dividerHeight + (sliderHeight + gap) * 5 + 22)
    }

    private let wide: Bool


    private let swatches = ZigzagPreset.all.map(AlborLookSwatch.init)
    private let wheel = ColorWheel()
    private let shadeLabel = AlborLookEditor.rowLabel(String(localized: "Shade", comment: "A slider in the space editor: how light or deep the color is."))
    private let shadeSlider = LookSlider(.shade)
    private let colorsLabel = AlborLookEditor.rowLabel(String(localized: "Colours", comment: "A row's label in the space editor: the space's one or two colors."))
    private let chips = [ColorChip(label: String(localized: "Colour")), ColorChip(label: String(localized: "Second colour"))]
    private let addSlot = AddColorSlot()
    private let dial = DirectionKnob()
    private let divider = ColorView(color: Tokens.Color.fieldFill)
    private let modeLabel = AlborLookEditor.rowLabel(String(localized: "Appearance"))
    private let modeSwitch = SlidingSwitch([.text(String(localized: "Auto")), .text(String(localized: "Light")), .text(String(localized: "Dark"))])
    private let clearLabel = AlborLookEditor.rowLabel(SpaceLookEditor.transparencyTitle)
    private let clearSlider = LookSlider(.seeThrough)
    private let glassLabel = AlborLookEditor.rowLabel(String(localized: "Glass", comment: "A row in the space editor, under Transparency: choose clear glass, frosted glass or a solid window."))
    private static let glassStyles = hasClearGlass
        ? [String(localized: "Clear"), String(localized: "Frosted"), String(localized: "No Glass")]
        : [String(localized: "Frosted"), String(localized: "No Glass")]
    private let glassSwitch = SlidingSwitch(glassStyles.map { .text($0) })
    private var legacyGlassEnabled: Bool {
        UserDefaults.standard.object(forKey: "settings.themeTranslucency") as? Bool ?? true
    }
    private let grainLabel = AlborLookEditor.rowLabel(SpaceLookEditor.textureTitle)
    private let grainSlider = LookSlider(.grain)
    private let patternLabel = AlborLookEditor.rowLabel(String(localized: "Pattern"))
    private let patternMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let resetButton = NSButton(title: String(localized: "Use Default Colours"), target: nil, action: nil)

    /// Called as the person drags (`final` false) and once on release or pick.
    var onChange: ((SpaceTheme, Bool) -> Void)?
    private var theme: SpaceTheme
    /// As it was when the editor opened: what Use Default Colors puts back.
    private let original: SpaceTheme
    /// Which knob the wheel and the chips have selected: 0 the first color, 1 the second.
    private var selected = 0
    /// The wheel hue each knob last had, kept for when it sits in the middle, where every hue is the same grey.
    private var lastHue = [0.0, 0.0]

    init(theme: SpaceTheme, wide: Bool = false) {
        self.wide = wide
        self.theme = theme
        self.original = theme
        super.init(frame: NSRect(x: 0, y: 0, width: wide ? Self.wideWidth : Self.width, height: wide ? Self.wideHeight : Self.height))
        let views: [NSView] = swatches + [wheel, shadeLabel, shadeSlider, colorsLabel, addSlot, dial, divider, modeLabel, modeSwitch,
                                           clearLabel, clearSlider, grainLabel, grainSlider, patternLabel, patternMenu, resetButton, glassLabel, glassSwitch]
        (views + chips).forEach(addSubview)

        patternMenu.addItems(withTitles: SpaceTheme.Overlay.allCases.map { $0.rawValue.capitalized })
        patternMenu.target = self
        patternMenu.action = #selector(patternPicked)
        patternMenu.controlSize = .small
        resetButton.isBordered = false
        resetButton.font = Tokens.Font.body()
        resetButton.contentTintColor = Tokens.Color.textTertiary
        resetButton.target = self
        resetButton.action = #selector(resetPicked)

        for swatch in swatches {
            swatch.onPick = { [weak self, weak swatch] in
                guard let self, let swatch else { return }
                // A preset is the whole look: its glass and grain come with it. The window's own appearance
                // and the pattern stay the person's unless the look forces one.
                var next = swatch.preset.theme
                next.colorCount = 1
                self.theme = next
                self.selected = 0
                self.refresh(animated: true)
                self.emit(true)
            }
        }
        wheel.onChange = { [weak self] index, spot, final in
            guard let self else { return }
            if spot.amount > 0.005 { self.lastHue[index] = spot.hue }
            let point = SpaceTheme.Point(hue: SpaceColor.okDegrees(wheelHue: spot.hue), saturation: spot.amount)
            if index == 0 { self.theme.points[0] = point } else { self.setSecond(point) }
            self.refresh(animated: false)
            self.emit(final)
        }
        wheel.onSelect = { [weak self] index in
            self?.selected = index
            self?.refresh(animated: false)
        }
        shadeSlider.onChange = { [weak self] value, final in
            guard let self else { return }
            // Shade runs light (0) to dark (1); the theme's tone runs the other way.
            self.theme.tone = 1 - value
            self.refresh(animated: false)
            self.emit(final)
        }
        clearSlider.onChange = { [weak self] value, final in
            guard let self else { return }
            // Transparency is the inverse of the theme's intensity (Glass to Tinted).
            self.theme.intensity = 1 - value
            self.refresh(animated: false)
            self.emit(final)
        }
        grainSlider.onChange = { [weak self] value, final in
            guard let self else { return }
            self.theme.grain = value
            self.refresh(animated: false)
            self.emit(final)
        }
        modeSwitch.onChange = { [weak self] index in
            guard let self else { return }
            self.theme.mode = [.auto, .light, .dark][index]
            self.refresh(animated: false)
            self.emit(true)
        }
        glassSwitch.onChange = { [weak self] index in
            guard let self else { return }
            let enabled = index != Self.glassStyles.count - 1
            if enabled { self.theme.wearGlass(liquid: Self.hasClearGlass && index == 0) } else { self.theme.glassEnabled = false }
            self.refresh(animated: false)
            self.emit(true)
        }
        dial.onChange = { [weak self] angle, final in
            guard let self else { return }
            self.theme.angle = angle
            self.refresh(animated: false)
            self.emit(final)
        }
        chips[0].onClick = { [weak self] _ in self?.selectKnob(0) }
        chips[1].onClick = { [weak self] event in
            guard let self else { return }
            if self.chips[1].hitsBadge(event) { self.removeSecond() } else { self.selectKnob(1) }
        }
        chips[1].onRemove = { [weak self] in self?.removeSecond() }
        addSlot.onClick = { [weak self] _ in self?.addSecond() }
        refresh(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: wide ? Self.wideWidth : Self.width, height: wide ? Self.wideHeight : Self.height) }

    #if DEBUG
    func debugPick(_ index: Int) { swatches[index].onPick?() }

    /// A drag across the wheel, fed through the event queue so the wheel's own tracking loop runs (`cmd look-drag`).
    func debugDragWheel() {
        guard let window else { return }
        func event(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        func inWindow(_ dx: CGFloat, _ dy: CGFloat) -> NSPoint {
            // dx, dy: fractions of the wheel's radius from its center (y down, the wheel's view is flipped).
            let r = min(wheel.bounds.width, wheel.bounds.height) / 2 - 14
            return wheel.convert(NSPoint(x: wheel.bounds.midX + dx * r, y: wheel.bounds.midY + dy * r), to: nil)
        }
        let path: [NSPoint] = [inWindow(0.2, 0), inWindow(0.4, 0.2), inWindow(0.6, 0.4), inWindow(0.8, 0.5)]
        ZigzagLookDebug.log("drag: start")
        // Posted from a background queue: the wheel's tracking loop holds the main thread until the button is up.
        let first = event(.leftMouseDown, path[0])
        DispatchQueue.global().async {
            for (i, p) in path.enumerated().dropFirst() {
                Thread.sleep(forTimeInterval: 0.3)
                if let e = event(.leftMouseDragged, p) { NSApp.postEvent(e, atStart: false) }
                _ = i
            }
            Thread.sleep(forTimeInterval: 0.3)
            if let e = event(.leftMouseUp, path.last!) { NSApp.postEvent(e, atStart: false) }
        }
        if let first { window.sendEvent(first) }
        ZigzagLookDebug.log("drag: released")
    }

    /// A real click on swatch `index`, through the window's own event path (hit testing included).
    func debugClick(_ index: Int) {
        guard let window else { ZigzagLookDebug.log("click: no window"); return }
        let swatch = swatches[index]
        let inWindow = swatch.convert(NSPoint(x: swatch.bounds.midX, y: swatch.bounds.midY), to: nil)
        let hit = window.contentView?.hitTest(window.contentView!.convert(inWindow, from: nil))
        ZigzagLookDebug.log("click: hit \(hit.map { String(describing: type(of: $0)) } ?? "nil") at \(inWindow)")
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(event)
            }
        }
    }
    #endif

    // MARK: The second color

    /// The second color as it shows: a free one, or the first companion of the old rule (a theme saved before).
    private var secondPoint: SpaceTheme.Point? { theme.second ?? (theme.points.count > 1 ? theme.points[1] : nil) }

    private func setSecond(_ point: SpaceTheme.Point) {
        // A theme from the old rule takes the free second over its companions.
        theme.colorCount = 1
        theme.second = point
    }

    private func addSecond() {
        let key = theme.points[0]
        // Next to the first around the wheel, so it reads as a gradient at once.
        setSecond(SpaceTheme.Point(hue: key.hue + 40, saturation: max(key.saturation, 0.5)))
        selected = 1
        refresh(animated: true)
        emit(true)
    }

    private func removeSecond() {
        theme.colorCount = 1
        theme.second = nil
        theme.angle = nil
        selected = 0
        refresh(animated: true)
        emit(true)
    }

    private func selectKnob(_ index: Int) {
        selected = index
        refresh(animated: false)
    }

    @objc private func patternPicked() {
        theme.overlay = SpaceTheme.Overlay.allCases[patternMenu.indexOfSelectedItem]
        // A pattern with no grain would show nothing: give it some.
        if theme.grain < 0.05 { theme.grain = 0.6 }
        refresh(animated: false)
        emit(true)
    }

    @objc private func resetPicked() {
        theme = original
        selected = 0
        refresh(animated: true)
        emit(true)
    }

    /// Every theme this editor has handed out lately. SwiftUI answers each with an `apply` of its own, in its own
    /// time: while a knob is dragged those answers arrive late, and taking an old one back would undo the drag
    /// (the dragged color jumping back, and the space left on a stale look when the button comes up).
    private var sent: [SpaceTheme] = []

    private func emit(_ final: Bool) {
        sent.append(theme)
        if sent.count > 128 { sent.removeFirst(sent.count - 128) }
        onChange?(theme, final)
    }

    /// A theme changed from outside (another editor, a Create a Space preset): show it, without answering back.
    /// An echo of what this editor sent is not a change from outside.
    func apply(_ theme: SpaceTheme) {
        guard theme != self.theme, !sent.contains(theme) else { return }
        sent.removeAll()
        self.theme = theme
        refresh(animated: false)
    }

    private static func rowLabel(_ text: String) -> ZigzagLabel {
        ZigzagLabel(text, font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    }

    // MARK: Showing it

    /// Puts every control where the theme says.
    private func refresh(animated: Bool) {
        let key = theme.points[0]
        let second = secondPoint
        if key.saturation > 0.005 { lastHue[0] = SpaceColor.wheelHue(okDegrees: key.hue) }
        if let second, second.saturation > 0.005 { lastHue[1] = SpaceColor.wheelHue(okDegrees: second.hue) }
        if second == nil { selected = 0 }
        let depth = 1 - (theme.tone ?? 0.65)
        var spots = [ColorWheel.Spot(hue: lastHue[0], amount: key.saturation)]
        if let second { spots.append(ColorWheel.Spot(hue: lastHue[1], amount: second.saturation)) }
        wheel.show(spots, depths: Array(repeating: depth, count: spots.count), selected: min(selected, spots.count - 1), animated: animated)

        let current = spots[min(selected, spots.count - 1)]
        shadeSlider.value = depth
        shadeSlider.colors = [SpaceColor.paint(hue: current.hue, depth: 0, tint: current.amount),
                              SpaceColor.paint(hue: current.hue, depth: 1, tint: current.amount)]
        let first = SpaceColor.paint(hue: spots[0].hue, depth: depth, tint: spots[0].amount)
        let other = spots.count > 1 ? SpaceColor.paint(hue: spots[1].hue, depth: depth, tint: spots[1].amount) : first
        chips[0].color = first
        chips[0].isSelected = selected == 0
        chips[1].color = other
        chips[1].isSelected = selected == 1
        chips[1].isHidden = second == nil
        chips[1].onRemove = second == nil ? nil : { [weak self] in self?.removeSecond() }
        addSlot.isHidden = second != nil
        dial.colors = (first, other)
        dial.angle = theme.angle ?? 45
        dial.isEnabled = second != nil
        modeSwitch.selectedIndex = [SpaceTheme.Mode.auto, .light, .dark].firstIndex(of: theme.mode) ?? 0
        clearSlider.value = 1 - theme.intensity
        clearSlider.colors = [first]
        grainSlider.value = theme.grain
        grainSlider.colors = [NSColor(white: 0.55, alpha: 1), NSColor(white: 0.3, alpha: 1)]
        patternMenu.selectItem(at: SpaceTheme.Overlay.allCases.firstIndex(of: theme.overlay) ?? 0)
        let liquid = theme.liquidGlass ?? (UserDefaults.standard.string(forKey: "albor.glass.style") == "liquid")
        let enabled = theme.glassEnabled ?? legacyGlassEnabled
        glassSwitch.selectedIndex = enabled
            ? (Self.hasClearGlass && !liquid ? 1 : 0)
            : Self.glassStyles.count - 1
        for swatch in swatches { swatch.isSelected = swatch.preset.matches(theme) }
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        let width = wide ? Self.width : bounds.width
        let side = SwatchRing.side
        let cols = CGFloat(Self.columns)
        let gap = (width - cols * side) / (cols - 1)
        var y: CGFloat = 0
        for (i, swatch) in swatches.enumerated() {
            let column = CGFloat(i % Self.columns), row = CGFloat(i / Self.columns)
            swatch.frame = NSRect(x: (column * (side + gap)).rounded(), y: y + row * (side + Tokens.Space.x2), width: side, height: side)
        }
        y += CGFloat(Self.presetRows) * side + CGFloat(Self.presetRows - 1) * Tokens.Space.x2 + Self.gap
        let wheelHeight = wide ? Self.wideWheelHeight : ColorWheel.fullHeight
        wheel.frame = NSRect(x: 0, y: y, width: width, height: wheelHeight)
        y += wheelHeight + Self.gap
        y = row(shadeLabel, shadeSlider, x: 0, width: width, y: y, height: Self.sliderHeight) + Self.gap
        let optionsX = wide ? width + Self.columnGap : 0
        if wide { y = 0 }
        // Colors: the space's own, then the slot for a second or the second itself, then which way they run.
        y = name(colorsLabel, x: optionsX, y: y, height: Self.dialSize)
        var x = optionsX + Self.labelWidth
        let chipY = y + (Self.dialSize - Self.chipSize) / 2
        chips[0].frame = NSRect(x: x, y: chipY, width: Self.chipSize, height: Self.chipSize)
        x += Self.chipSize + Tokens.Space.x2
        chips[1].frame = NSRect(x: x, y: chipY, width: Self.chipSize, height: Self.chipSize)
        addSlot.frame = chips[1].frame
        dial.frame = NSRect(x: chips[1].frame.maxX + Tokens.Space.x3, y: y, width: Self.dialSize, height: Self.dialSize)
        y += Self.dialSize + Self.gap
        divider.frame = NSRect(x: optionsX, y: y, width: width, height: Tokens.Metric.hairline)
        y += Tokens.Metric.hairline + Self.gap
        y = row(modeLabel, modeSwitch, x: optionsX, width: width, y: y, height: Self.sliderHeight) + Self.gap
        y = row(clearLabel, clearSlider, x: optionsX, width: width, y: y, height: Self.sliderHeight) + Self.gap
        y = row(glassLabel, glassSwitch, x: optionsX, width: width, y: y, height: Self.sliderHeight) + Self.gap
        y = row(grainLabel, grainSlider, x: optionsX, width: width, y: y, height: Self.sliderHeight) + Self.gap
        y = row(patternLabel, patternMenu, x: optionsX, width: width, y: y, height: Self.sliderHeight) + Self.gap
        let size = resetButton.intrinsicContentSize
        resetButton.frame = NSRect(x: optionsX - 4, y: y, width: size.width, height: 22)
    }

    private func name(_ label: ZigzagLabel, x: CGFloat, y: CGFloat, height: CGFloat) -> CGFloat {
        label.frame = NSRect(x: x, y: y + label.centeredY(in: height), width: Self.labelWidth, height: label.lineHeight)
        return y
    }

    private func row(_ label: ZigzagLabel, _ control: NSView, x: CGFloat, width: CGFloat, y: CGFloat, height: CGFloat) -> CGFloat {
        let top = name(label, x: x, y: y, height: height)
        control.frame = NSRect(x: x + Self.labelWidth, y: top, width: width - Self.labelWidth, height: height)
        return top + height
    }
}

/// The editor in SwiftUI, over a theme it edits in place.
struct ZigzagLookControls: NSViewRepresentable {
    @Binding var theme: SpaceTheme
    var wide = false

    func makeNSView(context: Context) -> AlborLookEditor {
        let editor = AlborLookEditor(theme: theme, wide: wide)
        editor.onChange = { newTheme, _ in context.coordinator.set(newTheme) }
        return editor
    }

    func updateNSView(_ editor: AlborLookEditor, context: Context) {
        context.coordinator.binding = $theme
        editor.apply(theme)
    }

    func makeCoordinator() -> Coordinator { Coordinator($theme) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AlborLookEditor, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator {
        var binding: Binding<SpaceTheme>
        init(_ binding: Binding<SpaceTheme>) { self.binding = binding }
        @MainActor func set(_ theme: SpaceTheme) { binding.wrappedValue = theme }
    }
}

#if DEBUG
/// A window with the editor alone, for snapshots (`scripts/albor/cmd look-editor`): the real one sits in a pop-up.
public enum ZigzagLookDebug {
    @MainActor static var window: NSWindow?

    static func log(_ text: String) {
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        let path = dir + "/look-log.txt"
        let line = text + "\n"
        if let handle = FileHandle(forWritingAtPath: path) { handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close() }
        else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    }

    /// Picks preset `index` in the editor window, as a click on its swatch does: `cmd look-pick:<n>`.
    @MainActor public static func pick(_ index: Int) {
        func find(_ view: NSView) -> AlborLookEditor? {
            if let editor = view as? AlborLookEditor { return editor }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        guard let root = window?.contentView, let editor = find(root) else { log("pick: no editor"); return }
        editor.debugPick(index)
    }

    /// The real editor for a space, in a window of its own (`cmd look-editor-real`), to test the write to the store.
    @MainActor public static func showReal(space: SpaceRecord, tabs: TabsController) {
        let view = SpaceThemeEditor(space: space).environment(tabs).background(Color(nsColor: .windowBackgroundColor))
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Space look (real)"
        window.setFrameOrigin(NSPoint(x: 80, y: 80))
        window.makeKeyAndOrderFront(nil)
        Self.window = window
    }

    @MainActor public static func dragWheel() {
        func find(_ view: NSView) -> AlborLookEditor? {
            if let editor = view as? AlborLookEditor { return editor }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        guard let root = window?.contentView, let editor = find(root) else { log("drag: no editor"); return }
        editor.debugDragWheel()
    }

    /// Grain and sand at full strength on grey, side by side (`cmd grain-test`).
    @MainActor public static func grainTest() {
        struct Test: View {
            var body: some View {
                HStack(spacing: 0) {
                    ForEach([SpaceTheme.Overlay.grain, .sand], id: \.self) { overlay in
                        ZStack {
                            Color(white: 0.55)
                            FilmGrain(opacity: 0.4, overlay: overlay, blend: .normal)
                            Text(overlay.rawValue).font(.caption)
                        }
                        .frame(width: 200, height: 160)
                    }
                }
            }
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: Test()))
        window.title = "Grain test"
        window.setFrameOrigin(NSPoint(x: 80, y: 80))
        window.makeKeyAndOrderFront(nil)
        Self.window = window
    }

    /// `cmd look-click:<n>`: a real click on swatch n.
    @MainActor public static func click(_ index: Int) {
        func find(_ view: NSView) -> AlborLookEditor? {
            if let editor = view as? AlborLookEditor { return editor }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        guard let root = window?.contentView, let editor = find(root) else { log("click: no editor"); return }
        editor.debugClick(index)
    }

    /// The theme of preset `index`, for `cmd look-preset:<n>`.
    public static func preset(_ index: Int) -> SpaceTheme? {
        ZigzagPreset.all.indices.contains(index) ? ZigzagPreset.all[index].theme : nil
    }

    @MainActor public static func show() {
        struct Host: View {
            @State var theme = SpaceTheme(points: [SpaceTheme.Point(hue: 250, saturation: 0.6)], tone: 0.6)
            var body: some View {
                SpaceThemePanel(theme: $theme).background(Color(nsColor: .windowBackgroundColor))
                    .onChange(of: theme) { _, new in ZigzagLookDebug.log("host theme changed: key hue \(Int(new.points[0].hue)) intensity \(new.intensity) second \(new.second != nil)") }
            }
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: Host()))
        window.title = "Space look"
        window.setFrameOrigin(NSPoint(x: 80, y: 80))
        window.makeKeyAndOrderFront(nil)
        Self.window = window
    }
}
#endif
#endif
