// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSpacePicker.swift
//  NookUI
//
//  A space's look (owner, 22 Dec 2026: Yab's picker is better than ours, then: make it our own). From Yab
//  (SpaceLook.swift and LookCard.swift, Copyright 2026 Serafim Korablev, Apache-2.0): a printed field with the
//  colour's dot dragged across it, the paged row, and their motion. Albor's: the controls sit in containers over the field, clear of the dot;
//  the row holds the 20 colourways, a family to a page; a strip gives the colour's five shades; every part is
//  named; up to five colours, each moved on its own; the texture's slider wears the texture; the
//  gradient turns on a dial; and Glass and Reset are in ⋯.
//

#if os(macOS)
import AppKit
import SwiftUI
import NookDesign
import NookTabsCore

struct AlborSpacePicker: View {
    @Binding var theme: SpaceTheme
    /// Two columns, for the first-run setup.
    var wide = false
    /// Opened out over a whole card, for Settings: every colour in view, and as wide as its place.
    var open = false

    static let width: CGFloat = 276
    static let columnGap: CGFloat = 24

    @Environment(\.colorScheme) private var scheme
    /// What it opened on: Reset, and where a double click puts a slider.
    @State private var opened: SpaceTheme
    @State private var page: Int

    init(theme: Binding<SpaceTheme>, wide: Bool = false, open: Bool = false) {
        _theme = theme
        self.wide = wide
        self.open = open
        _opened = State(initialValue: theme.wrappedValue)
        _page = State(initialValue: Self.page(of: theme.wrappedValue) ?? 0)
    }

    private static func page(of theme: SpaceTheme) -> Int? {
        theme.alborColorway.flatMap { AlborColorway.Family.allCases.firstIndex(of: $0.family) }
    }

    private var look: AlborColorway? { theme.alborColorway }
    private var isDark: Bool { theme.isDark(systemDark: scheme == .dark) }
    /// A colourway's own two ends are one colour here.
    private var others: [SpaceTheme.Point] { look == nil ? Array(theme.ownColors.dropFirst()) : [] }

    var body: some View {
        if open {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Self.columnGap) {
                    // The field is as tall as what stands beside it.
                    VStack(spacing: NookDesign.Spacing.md) { controls; field }.column()
                    VStack(spacing: NookDesign.Spacing.xl) { all; shades; sliders }.column()
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: NookDesign.Spacing.xl) {
                    VStack(spacing: NookDesign.Spacing.md) { controls; field.frame(height: 172) }
                    all
                    shades
                    sliders
                }
            }
        } else if wide {
            HStack(alignment: .top, spacing: Self.columnGap) {
                VStack(spacing: NookDesign.Spacing.md) { controls; field.frame(height: 172) }.frame(width: Self.width)
                VStack(spacing: NookDesign.Spacing.lg) { row; shades; sliders }.frame(width: Self.width)
            }
        } else {
            VStack(spacing: NookDesign.Spacing.lg) {
                VStack(spacing: NookDesign.Spacing.md) { controls; field.frame(height: 172); row }
                shades
                sliders
            }
            .frame(width: Self.width)
        }
    }

    // MARK: Controls and field

    /// Light or dark, the gradient's direction, more or fewer colours, and the rest: each group in its container.
    private var controls: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            HStack(spacing: NookDesign.Spacing.xxs) {
                mode(.auto, .sparkle, "Light or dark with your Mac")
                mode(.light, .sun, "Always light")
                mode(.dark, .moonStar, "Always dark")
            }
            .pickerContainer()
            Spacer(minLength: 0)
            dial
            HStack(spacing: NookDesign.Spacing.xxs) {
                step(.minus, "Remove the last colour", on: !others.isEmpty) { theme.removeColor() }
                step(.plus, others.count + 1 < SpaceTheme.maxColors ? "Add a colour" : "Five colours is the most",
                     on: others.count + 1 < SpaceTheme.maxColors) { addColour() }
            }
            .pickerContainer()
            // Glass has its own row in Settings, which leaves one thing to do.
            if open {
                step(.undo, "Put back how it was", on: theme != opened) { theme = opened }.pickerContainer()
            } else {
                more
            }
        }
    }

    private func step(_ icon: AlborIconName, _ name: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { AlborIcon(icon, size: 14).opacity(on ? 1 : 0.35) }
            .buttonStyle(PickerButtonStyle())
            .disabled(!on)
            .help(name)
            .accessibilityLabel(name)
    }

    private var field: some View {
        AlborColorField(
            main: theme.points[0], others: others, fills: fills, pick: look?.id,
            move: { index, point in
                if look != nil { theme.pickOwn(point) } else { theme.moveColor(index, to: point) }
            })
    }

    /// Each dot's colour, the main one first.
    private var fills: [Color] {
        let stops = theme.resolve(systemDark: scheme == .dark).stops
        return others.isEmpty ? [Color(stops[stops.count / 2])] : stops.map(Color.init)
    }

    private func addColour() {
        if look != nil { theme.pickOwn(theme.points[0]) }
        theme.addColor()
    }

    private func mode(_ mode: SpaceTheme.Mode, _ icon: AlborIconName, _ name: String) -> some View {
        let on = theme.mode == mode
        return Button { theme.mode = mode } label: { AlborIcon(icon, size: 14, filled: on) }
            .buttonStyle(PickerButtonStyle(on: on))
            .help(name)
            .accessibilityLabel(name)
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: More

    private enum Glass: Hashable { case liquid, frosted, none }

    private var glass: Binding<Glass> {
        Binding {
            guard theme.glassEnabled ?? (UserDefaults.standard.object(forKey: "settings.themeTranslucency") as? Bool ?? true) else { return .none }
            let liquid = theme.liquidGlass ?? (UserDefaults.standard.string(forKey: "albor.glass.style") == "liquid")
            if liquid, #available(macOS 26.0, *) { return .liquid }
            return .frosted
        } set: { choice in
            if choice == .none { theme.glassEnabled = false } else { theme.wearGlass(liquid: choice == .liquid) }
        }
    }

    private var pattern: Binding<SpaceTheme.Overlay> {
        Binding { theme.overlay } set: {
            theme.overlay = $0
            // A pattern with no grain would show nothing: give it some.
            if theme.grain < 0.05 { theme.grain = 0.6 }
        }
    }

    private static let overlays = SpaceTheme.Overlay.allCases

    /// The texture on the slider, in this space's colour, and the strength the space itself draws it at.
    private var worn: AlborWornTexture {
        var full = theme
        full.grain = 1
        let resolved = full.resolve(systemDark: scheme == .dark)
        return AlborWornTexture(colors: resolved.stops.map(Color.init), overlay: theme.overlay,
                                opacity: SpaceChromeBackground.textureOpacity(full, resolved: resolved))
    }

    private func turnTexture(_ way: Int) {
        let at = Self.overlays.firstIndex(of: theme.overlay) ?? 0
        pattern.wrappedValue = Self.overlays[(at + way + Self.overlays.count) % Self.overlays.count]
    }

    private var dial: some View {
        let stops = theme.resolve(systemDark: scheme == .dark).stops, end = stops[stops.count - 1]
        return AlborDirectionDial(angle: theme.angle ?? 45, colors: stops.map(Color.init),
                           knob: 0.3 * end.r + 0.59 * end.g + 0.11 * end.b > 0.55 ? .black.opacity(0.75) : .white, on: theme.hasSecondColor) { theme.angle = $0 }
    }

    private var more: some View {
        Menu {
            Picker("Glass", selection: glass) {
                if #available(macOS 26.0, *) { Text("Liquid Glass").tag(Glass.liquid) }
                Text("Frosted").tag(Glass.frosted)
                Text("No glass").tag(Glass.none)
            }
            .pickerStyle(.menu)
            Divider()
            Button("Reset") { theme = opened }.disabled(theme == opened)
        } label: {
            AlborIcon(.more, size: 14)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PickerButtonStyle())
        .fixedSize()
        .help("Glass and reset")
        .accessibilityLabel("Glass and reset")
        .pickerContainer()
    }

    // MARK: Colours and shades

    private var row: some View {
        AlborColourRow(page: page, chosen: look?.id, dark: isDark, turn: { page = $0 }, pick: wear)
        .equatable()
        .onChange(of: theme.colorway) { _, _ in
            if let own = Self.page(of: theme), own != page { withAnimation(NookDesign.Motion.isReduced ? nil : AlborColourRow.slide) { page = own } }
        }
    }

    private func wear(_ picked: AlborColorway) {
        var next = picked.theme
        // Light or dark is the person's own choice, not the colour's.
        next.mode = theme.mode
        theme = next
    }

    /// All 21, seven to a line, so every column lines up (owner, 25 Dec 2026). A family to a line put six over five.
    private var all: some View {
        let looks = AlborColorway.all, columns = 7
        return VStack(spacing: NookDesign.Spacing.lg) {
            ForEach(Array(stride(from: 0, to: looks.count, by: columns)), id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(start..<(start + columns), id: \.self) { index in
                        if index != start { Spacer(minLength: 0) }
                        if looks.indices.contains(index) {
                            let each = looks[index]
                            AlborColourDot(look: each, chosen: each.id == look?.id, dark: isDark) { wear(each) }
                        } else {
                            Color.clear.frame(width: AlborColourRow.dot, height: AlborColourRow.dot)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 5)   // room for the chosen one's ring
        .padding(.top, 4)
    }

    private static let shadeNames = ["Lightest", "Lighter", "Original", "Deeper", "Deepest"]
    private static let ownShadeNames = ["Lightest", "Lighter", "Medium", "Deeper", "Deepest"]

    private var shades: some View {
        let dark = isDark
        let names = look == nil ? Self.ownShadeNames : Self.shadeNames
        let chosen: Int? = look != nil ? (theme.shade ?? 0) + 2
            : theme.tone.flatMap { tone in SpaceTheme.ownShades.firstIndex { abs($0 - tone) <= 0.1 } }
        return VStack(spacing: NookDesign.Spacing.md) {
            HStack(spacing: NookDesign.Spacing.md) {
                Text(look?.name ?? (others.isEmpty ? "Your own colour" : "Your own colours"))
                Spacer(minLength: 0)
                if let chosen { Text(names[chosen]).foregroundStyle(.secondary) }
            }
            .font(NookDesign.Font.label)
            .lineLimit(1)
            HStack(spacing: NookDesign.Spacing.md) {
                ForEach(0..<5, id: \.self) { index in
                    let color: ThemeRGB = if let look { look.swatch(shade: index - 2, dark: dark) } else { own(shade: index, dark: dark) }
                    Button {
                        if look != nil { theme.shade = index == 2 ? nil : index - 2 } else { theme.tone = SpaceTheme.ownShades[index] }
                    } label: {
                        NookDesign.Radius.shape(NookDesign.Radius.sm)
                            .fill(Color(color))
                            .overlay(NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                            .overlay(NookDesign.Radius.shape(NookDesign.Radius.sm + 3)
                                .strokeBorder(Color.primary.opacity(chosen == index ? 0.85 : 0), lineWidth: 1.5)
                                .padding(-3))
                            .frame(height: NookDesign.Spacing.xxxl)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PickerPressStyle())
                    .help(names[index])
                    .accessibilityLabel("\(names[index]) shade")
                    .accessibilityAddTraits(chosen == index ? .isSelected : [])
                }
            }
        }
    }

    private func own(shade index: Int, dark: Bool) -> ThemeRGB {
        var next = theme
        next.tone = SpaceTheme.ownShades[index]
        return next.resolve(systemDark: dark).stops[0]
    }

    // MARK: Sliders

    private var sliders: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            AlborLookSlider(track: .wave, value: 1 - theme.intensity, step: 0.2, reset: 1 - opened.intensity,
                            name: "Transparency", says: { "\(Int(($0 * 100).rounded()))%" }) { theme.intensity = 1 - Double($0) }
            AlborLookSlider(track: .texture(worn), value: theme.grain, step: 0.1, reset: opened.grain, stops: 20,
                            name: "Texture", kind: .init(name: theme.overlay.rawValue.capitalized, turn: turnTexture), says: { $0 == 0 ? "None" : "\(Int(($0 * 100).rounded()))%" }) { theme.grain = Double($0) }
        }
    }
}

// MARK: - The row

/// ‹ a family of five ›, sliding across a page at a time on a spring with no give, fading at the ends.
private struct AlborColourRow: View, Equatable {
    let page: Int
    let chosen: String?
    let dark: Bool
    let turn: (Int) -> Void
    let pick: (AlborColorway) -> Void

    /// Drawn again only when it looks different, not at every step of a drag.
    nonisolated static func == (a: Self, b: Self) -> Bool { a.page == b.page && a.chosen == b.chosen && a.dark == b.dark }

    static let dot: CGFloat = 28
    static let gap: CGFloat = 12
    /// Six between the arrows, clear of the fade at both ends.
    static let gapOfSix: CGFloat = 6
    static let slide = Animation.spring(response: 0.32, dampingFraction: 1)
    private static let families = AlborColorway.Family.allCases

    var body: some View {
        let track = AlborSpacePicker.width - 28 * 2
        let fade: CGFloat = 8
        HStack(spacing: 0) {
            chevron(-1)
            HStack(spacing: 0) {
                ForEach(Self.families.indices, id: \.self) { index in
                    let looks = AlborColorway.all.filter { $0.family == Self.families[index] }
                    HStack(spacing: looks.count > 5 ? Self.gapOfSix : Self.gap) {
                        ForEach(looks, id: \.id) { each in
                            AlborColourDot(look: each, chosen: each.id == chosen, dark: dark) { pick(each) }
                        }
                    }
                    .frame(width: track)
                    .allowsHitTesting(index == page)
                    .accessibilityHidden(index != page)
                }
            }
            .fixedSize()
            .offset(x: -CGFloat(page) * track)
            .frame(width: track, height: Self.dot + 10, alignment: .leading)   // room for the chosen one's ring
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: fade / track),
                                       .init(color: .black, location: 1 - fade / track), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            chevron(1)
        }
        .frame(width: AlborSpacePicker.width, height: Self.dot + 10)
    }

    private func chevron(_ way: Int) -> some View {
        let room = Self.families.indices.contains(page + way)
        return Button {
            withAnimation(NookDesign.Motion.isReduced ? nil : Self.slide) { turn(page + way) }
        } label: {
            AlborIcon(.chevronDown, size: 14).rotationEffect(.degrees(way < 0 ? 90 : -90)).opacity(room ? 1 : 0.35)
        }
        .buttonStyle(PickerButtonStyle())
        .disabled(!room)
        .pickerContainer()
        .zIndex(1)
        .accessibilityLabel(way < 0 ? "Previous colours" : "More colours")
    }

}

/// One colourway in its own colour and texture; the one worn has a ring.
private struct AlborColourDot: View {
    let look: AlborColorway
    let chosen: Bool
    let dark: Bool
    let pick: () -> Void

    var body: some View {
        let resolved = look.theme.resolve(systemDark: dark)
        Button(action: pick) {
            Circle()
                .fill(LinearGradient(colors: resolved.stops.map(Color.init), startPoint: .top, endPoint: .bottom))
                .overlay {
                    if resolved.grain > 0.001 {
                        FilmGrain(opacity: resolved.overlay.isAlborMaterial ? 0.2 : 0.1, overlay: resolved.overlay, blend: .normal)
                            .clipShape(Circle())
                    }
                }
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                .frame(width: AlborColourRow.dot, height: AlborColourRow.dot)
                .overlay(Circle().strokeBorder(Color.primary.opacity(chosen ? 0.85 : 0), lineWidth: 1.5).padding(-4))
                .contentShape(Circle())
        }
        .buttonStyle(PickerPressStyle(scale: 0.92))
        .help(look.name)
        .accessibilityLabel(look.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// MARK: - The field

/// A rounded ground printed with a fine grid of dots, each in the colour the handle would give there; and the colour's
/// own dot, ringed in white, dragged across it. The grid's dots swell near it, as under a lens.
private struct AlborColorField: View {
    let main: SpaceTheme.Point
    /// The colours after it, in the gradient's order.
    let others: [SpaceTheme.Point]
    /// Each one's colour, the main one's first.
    let fills: [Color]
    /// The colourway worn: its dot springs into place when one is picked.
    let pick: String?
    /// Which one, 0 the main, and where to.
    let move: (Int, SpaceTheme.Point) -> Void

    @State private var grab: (index: Int, offset: CGSize)?

    static let dot: CGFloat = 36
    static let small: CGFloat = 24
    /// 0.27 s, a little past and back, as Yab's.
    static let settle = Animation.spring(response: 0.27, dampingFraction: 0.65)
    static let part = Animation.spring(response: 0.2, dampingFraction: 0.75)

    /// Where the wheel lies: its rim keeps the dot 4 inside the field.
    static func wheel(_ size: CGSize) -> CGSize {
        CGSize(width: max(1, size.width - dot - NookDesign.Spacing.md), height: max(1, size.height - dot - NookDesign.Spacing.md))
    }

    static func place(_ p: SpaceTheme.Point, in size: CGSize) -> CGPoint {
        let wheel = wheel(size)
        return CGPoint(x: size.width / 2 + (p.x - 0.5) * wheel.width, y: size.height / 2 + (p.y - 0.5) * wheel.height)
    }

    static func point(at place: CGPoint, in size: CGSize) -> SpaceTheme.Point {
        let wheel = wheel(size)
        let x = (place.x - size.width / 2) / wheel.width, y = (place.y - size.height / 2) / wheel.height
        // Past the wheel's rim, the rim.
        let k = min(1, 0.5 / max(0.0001, hypot(x, y)))
        return SpaceTheme.Point(x: 0.5 + x * k, y: 0.5 + y * k)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = Self.place(main, in: size), places = [center] + others.map { Self.place($0, in: size) }
            let spring = grab == nil && !NookDesign.Motion.isReduced ? Self.settle : nil
            ZStack(alignment: .topLeading) {
                FieldDots(lens: center)
                    .animation(spring, value: pick)
                ForEach(Array(places.enumerated().dropFirst()), id: \.offset) { index, place in
                    let from = places[index - 1]
                    ring(fills[index], size: Self.small, held: grab?.index == index)
                        .position(place)
                        // Out of the dot before it; gone at once.
                        .transition(.asymmetric(
                            insertion: .modifier(active: Emerge(offset: CGSize(width: from.x - place.x, height: from.y - place.y), scale: 0.75),
                                                 identity: Emerge(offset: .zero, scale: 1)),
                            removal: .opacity.animation(nil)))
                }
                ring(fills[0], size: Self.dot, held: grab?.index == 0)
                    .position(center)
                    .animation(spring, value: pick)
            }
            .animation(NookDesign.Motion.isReduced ? nil : Self.part, value: others.count)
            .overlay {
                AlborPadInput(
                    began: { at, _ in
                        // The dot pressed is held, and nothing changes until it moves: a colourway stays itself.
                        // Empty space brings the main one there.
                        if let taken = hit(at, places) {
                            let from = places[taken]
                            grab = (taken, CGSize(width: at.x - from.x, height: at.y - from.y))
                        } else {
                            grab = (0, .zero)
                            move(0, Self.point(at: at, in: size))
                        }
                    },
                    moved: { at in
                        guard let grab else { return }
                        let point = Self.point(at: CGPoint(x: at.x - grab.offset.width, y: at.y - grab.offset.height), in: size)
                        move(grab.index, point)
                    },
                    ended: { grab = nil },
                    grabs: { grab != nil || hit($0, places) != nil })
            }
        }
        .background(Color.primary.opacity(0.05), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
        .accessibilityElement()
        .accessibilityLabel("Colour")
        .accessibilityHint("Drag the dot around for another colour, and out for a stronger one.")
        .accessibilityAdjustableAction { direction in
            move(0, SpaceTheme.Point(hue: main.hue + (direction == .increment ? 15 : -15), saturation: max(main.saturation, 0.1)))
        }
    }

    private func ring(_ fill: Color, size: CGFloat, held: Bool) -> some View {
        Circle()
            .fill(fill)
            .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            .overlay(Circle().strokeBorder(.black.opacity(0.14), lineWidth: 0.5).padding(-0.5))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .scaleEffect(held ? 1.1 : 1)
            .animation(NookDesign.Motion.isReduced ? nil : .snappy(duration: 0.14), value: held)
    }

    /// The one on top is taken: the main dot, then the later ones over the earlier.
    private func hit(_ at: CGPoint, _ places: [CGPoint]) -> Int? {
        func on(_ index: Int, _ size: CGFloat) -> Bool { hypot(at.x - places[index].x, at.y - places[index].y) <= size / 2 }
        if on(0, Self.dot) { return 0 }
        return places.indices.dropFirst().last { on($0, Self.small) }
    }
}

/// A new dot coming out of the one before it: from its place and a little smaller, to its own.
private struct Emerge: ViewModifier {
    let offset: CGSize
    let scale: CGFloat
    func body(content: Content) -> some View { content.scaleEffect(scale).offset(offset) }
}

/// The field's print. The dots and their colours are worked out once for a size; only the lens moves.
private struct FieldDots: View, Animatable {
    var lens: CGPoint
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(lens.x, lens.y) }
        set { lens = CGPoint(x: newValue.first, y: newValue.second) }
    }

    private struct Dot { let at: CGPoint; let color: Color }
    @MainActor private static var printed: (size: CGSize, dots: [Dot])?

    @MainActor private static func dots(_ size: CGSize) -> [Dot] {
        if let printed, printed.size == size { return printed.dots }
        // Every 10 points, as many whole dots as fit, centred, so none is cut at an edge.
        let pitch: CGFloat = 10
        func start(_ length: CGFloat) -> CGFloat { (length - ((length / pitch).rounded(.down) - 1) * pitch) / 2 }
        var dots: [Dot] = []
        for x in stride(from: start(size.width), to: size.width, by: pitch) {
            for y in stride(from: start(size.height), to: size.height, by: pitch) {
                let at = CGPoint(x: x, y: y)
                dots.append(Dot(at: at, color: Color(SpaceTheme.accentColor(AlborColorField.point(at: at, in: size)))))
            }
        }
        printed = (size, dots)
        return dots
    }

    var body: some View {
        GeometryReader { geo in
            let dots = Self.dots(geo.size)
            Canvas { context, _ in
                for dot in dots {
                    let near = hypot(dot.at.x - lens.x, dot.at.y - lens.y)
                    let radius = 1.6 + 2.2 * exp(-(near * near) / (2 * 24 * 24))
                    context.fill(Path(ellipseIn: CGRect(x: dot.at.x - radius, y: dot.at.y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(dot.color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// 24 square inside its container, lit under the pointer; `on` is the one worn.
private struct PickerButtonStyle: ButtonStyle {
    var on = false
    var side: CGFloat = 24
    var radius = NookDesign.Radius.sm
    func makeBody(configuration: Configuration) -> some View { Face(on: on, side: side, radius: radius, configuration: configuration) }

    private struct Face: View {
        let on: Bool
        let side: CGFloat
        let radius: CGFloat
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let lit = hovering && enabled
            configuration.label
                .foregroundStyle(on || lit ? .primary : .secondary)
                .frame(width: side, height: side)
                .background(Color.primary.opacity(configuration.isPressed ? 0.18 : on ? 0.14 : lit ? 0.07 : 0),
                            in: NookDesign.Radius.shape(radius))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(NookDesign.Motion.hover(lit), value: lit)
        }
    }
}

/// ‹ Linen ›, or a press on the name for the next: the track changes under it at each step.
struct AlborKindStepper: View {
    let name: String
    let turn: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            step(-1, "Previous texture")
            Button { turn(1) } label: {
                Text(name).font(NookDesign.Font.label).lineLimit(1).frame(width: 60, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Next texture")
            .accessibilityLabel("Texture: \(name)")
            step(1, "Next texture")
        }
        .padding(NookDesign.Spacing.xxs)
        .background(Color.primary.opacity(0.06), in: NookDesign.Radius.shape(NookDesign.Radius.xs + NookDesign.Spacing.xxs))
    }

    private func step(_ way: Int, _ name: String) -> some View {
        Button { turn(way) } label: { AlborIcon(.chevronDown, size: 12).rotationEffect(.degrees(way < 0 ? 90 : -90)) }
            .buttonStyle(PickerButtonStyle(side: 20, radius: NookDesign.Radius.xs))
            .help(name)
            .accessibilityLabel(name)
    }
}

/// The way the gradient runs, on a disc that shows it: the knob is where it ends. It catches on the straight and
/// the diagonal ways, and can be held from outside the disc for a finer turn.
private struct AlborDirectionDial: View {
    /// 0 left to right, 90 top to bottom.
    let angle: Double
    let colors: [Color]
    /// Dark on a pale colour, white on a deep one.
    let knob: Color
    /// Off with one colour, which has no way to run.
    let on: Bool
    let turn: (Double) -> Void
    @State private var held = false

    private static let side: CGFloat = 28
    private static let ways = ["Right", "Down and right", "Down", "Down and left", "Left", "Up and left", "Up", "Up and right"]

    var body: some View {
        let a = angle * .pi / 180, ends = SpaceChromeBackground.gradientEnds(angle: angle, twoTone: true)
        Circle()
            .fill(LinearGradient(colors: colors, startPoint: ends.start, endPoint: ends.end))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            .overlay {
                Circle().fill(knob)
                    .frame(width: 8, height: 8)
                    .offset(x: cos(a) * 8, y: sin(a) * 8)
                    .opacity(on ? 1 : 0)
            }
            .frame(width: Self.side, height: Self.side)
            .scaleEffect(held ? 1.1 : 1)
            .animation(NookDesign.Motion.isReduced ? nil : .snappy(duration: 0.14), value: held)
            .opacity(on ? 1 : 0.35)
            .overlay {
                AlborPadInput(began: { at, _ in
                    guard on else { return }
                    held = true
                    // A press on the knob holds it as it is.
                    if hypot(at.x - 14 - cos(a) * 8, at.y - 14 - sin(a) * 8) > 5 { aim(at) }
                }, moved: { if on { aim($0) } }, ended: { held = false }, grabs: { _ in on })
            }
            .help(on ? "Direction of the colours" : "Add a colour to choose a direction")
            .accessibilityElement()
            .accessibilityLabel("Direction of the colours")
            .accessibilityValue(Self.ways[Int((angle / 45).rounded()) % 8])
            .accessibilityAdjustableAction { if on { turn(Self.whole((angle / 45).rounded() * 45 + ($0 == .increment ? 45 : -45))) } }
    }

    private static func whole(_ angle: Double) -> Double { (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }

    private func aim(_ at: CGPoint) {
        let x = at.x - Self.side / 2, y = at.y - Self.side / 2
        guard hypot(x, y) > 2 else { return }
        let raw = Self.whole(atan2(y, x) * 180 / .pi), near = (raw / 45).rounded() * 45
        let next = abs(raw - near) <= 6 ? Self.whole(near) : raw.rounded()
        guard next != angle else { return }
        if next == Self.whole(near) { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        turn(next)
    }
}

private struct PickerPressStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !NookDesign.Motion.isReduced ? scale : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}

private extension View {
    /// One of the two columns in Settings: half of what there is, and never too narrow for its controls.
    func column() -> some View {
        frame(minWidth: 244, idealWidth: 244, maxWidth: .infinity)
    }

    /// What the symbols stand in: 2 round their 24 buttons, 28 in all, the corner 6 + 2.
    func pickerContainer() -> some View {
        padding(NookDesign.Spacing.xxs)
            .background(Color.primary.opacity(0.06), in: NookDesign.Radius.shape(NookDesign.Radius.sm + NookDesign.Spacing.xxs))
    }
}
#endif
