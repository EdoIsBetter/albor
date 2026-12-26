// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTeachScenes.swift
//  Albor
//
//  Small looping pictures that teach a feature, ported from the approved sketch
//  (docs/albor/sketches/onboarding/flow-src.html, `TIP` and `USE`). Every motion is a pure
//  function of one loop position, so any moment can be rendered as a still.

import SwiftUI
import NookUI

enum AlborTeachSceneKind: String, CaseIterable {
    case splitDrag, splitGrip, favourites, spaceMake, spaces, pill, tabCard, wide, notes, ramble, peek, ai, recording, call
}

struct AlborTeachScene: View {

    private let kind: AlborTeachSceneKind
    private let still: Bool
    private let time: Double?
    private let held: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()
    @State private var wasActive = false
    @State private var rests = false

    /// `time` fixes the moment (0...1 of the loop); `still` shows the most telling one (Reduce Motion).
    /// `held` stops it where it is, once the lesson is over.
    init(_ kind: AlborTeachSceneKind, still: Bool = false, held: Bool = false, time: Double? = nil) {
        self.held = held
        self.kind = kind
        self.still = still
        self.time = time
    }

    var body: some View {
        GeometryReader { proxy in
            if let fixed = time ?? (still ? kind.telling : nil) {
                canvas(width: proxy.size.width, at: fixed)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused || rests)) { context in
                    let elapsed = context.date.timeIntervalSince(start)
                    canvas(width: proxy.size.width, at: (elapsed / kind.loop).truncatingRemainder(dividingBy: 1))
                }
            }
        }
        .frame(height: SceneCanvas.height)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onChange(of: held) { _, held in
            // Never on the empty picture between two chapters: there it plays on.
            let (_, moment) = kind.chapter(at: (Date().timeIntervalSince(start) / kind.loop).truncatingRemainder(dividingBy: 1))
            rests = held && moment > 0.12 && moment < 0.9
        }
        .onChange(of: scenePhase, initial: true) { if scenePhase == .active { wasActive = true } }
        .accessibilityHidden(true)
    }

    /// A bare NSHostingView reads `.background` for good, so that only counts once a scene has been active.
    private var paused: Bool { scenePhase == .inactive || (scenePhase == .background && wasActive) }

    private func canvas(width: CGFloat, at t: Double) -> some View {
        let (chapter, moment) = kind.chapter(at: t)
        return SceneCanvas(kind: kind, chapter: chapter, w: width, t: moment, dark: colorScheme == .dark)
    }
}

private extension AlborTeachSceneKind {
    /// Seconds for each chapter: a way to do it, or something more it does, told on its own.
    var seconds: [Double] {
        switch self {
        case .splitDrag: [7, 7.5]
        case .splitGrip: [6.5, 9, 7]
        case .spaceMake: [11]
        case .notes: [6.5, 9]
        case .ramble: [7, 7]
        case .peek: [6.5, 6.5]
        case .ai: [8.5, 6]
        case .recording: [10]
        case .call: [9]
        case .spaces, .tabCard, .wide: [7]
        case .favourites, .pill: [6]
        }
    }

    var loop: Double { seconds.reduce(0, +) }

    /// The chapter at a moment of the whole, and the moment in it.
    func chapter(at t: Double) -> (Int, Double) {
        var left = t * loop
        for (i, length) in seconds.enumerated() {
            if left < length || i == seconds.count - 1 { return (i, min(1, left / length)) }
            left -= length
        }
        return (0, 0)
    }

    /// The first chapter's most telling moment, for a still.
    var telling: Double {
        let moment = switch self {
        case .splitDrag: 0.6
        case .splitGrip: 0.42
        case .favourites: 0.46
        case .spaceMake: 0.6
        case .spaces: 0.25
        case .pill: 0.55
        case .peek: 0.6
        case .tabCard: 0.75
        case .wide: 0.38
        case .notes: 0.9
        case .ramble: 0.5
        case .ai: 0.92
        case .recording, .call: 0.6
        }
        return moment * seconds[0] / loop
    }

    var hue: Double {
        switch self {
        case .favourites, .notes: 60
        case .pill: 195
        case .ramble: 330
        case .peek, .wide: 145
        case .tabCard: 330
        case .recording, .call: 25
        case .splitDrag, .splitGrip, .spaceMake, .spaces, .ai: 250
        }
    }
}

// MARK: - Motion

/// The value at loop position `t`, each segment quick to leave and soft to land.
private func keyframes(_ t: Double, _ frames: [(Double, Double)]) -> Double {
    guard let next = frames.firstIndex(where: { $0.0 >= t }) else { return frames.last?.1 ?? 0 }
    guard next > 0 else { return frames[0].1 }
    let (p0, v0) = frames[next - 1], (p1, v1) = frames[next]
    return v0 + (v1 - v0) * ease((t - p0) / (p1 - p0))
}

private func ease(_ x: Double) -> Double {
    func bezier(_ s: Double, _ a: Double, _ b: Double) -> Double {
        3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s
    }
    var low = 0.0, high = 1.0
    for _ in 0..<20 {
        let mid = (low + high) / 2
        if bezier(mid, 0.32, 0.1) < x { low = mid } else { high = mid }
    }
    return bezier((low + high) / 2, 0, 1)
}

// MARK: - Colour

private func oklch(_ l: Double, _ c: Double, _ h: Double) -> Color {
    let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
    let long = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
    let medium = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
    let short = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
    return Color(
        .sRGBLinear,
        red: 4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
        green: -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
        blue: -0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short
    )
}

private func grey(_ value: Double) -> Color { Color(white: value / 255) }

// MARK: - Scenes

/// One frame of a small, true Albor window (owner, 26 Dec 2026: "make sure the animations are true to
/// the actual browser"): the window's buttons, favourites, the space's name, New Tab and the tabs
/// in the sidebar; one card with its toolbar over the page. Designed 300 wide; the right side
/// follows `w`. When a feature changes how it looks or works, its scene here changes with it.
///
/// Whatever is pressed shows (owner, 26 Dec 2026: "if there's an interaction with a button, show the
/// button"): the pointer rests beside its icon, it lights up, and it answers. What a lesson does not use
/// it leaves out (the same day: "include buttons that matter and reduce those that don't").
private struct SceneCanvas: View {
    static let height: CGFloat = 186

    let kind: AlborTeachSceneKind
    let chapter: Int
    let w: CGFloat
    let t: Double
    let dark: Bool

    private var h: CGFloat { Self.height }
    /// Where the footer, and the sidebar's own button, are part of the lesson.
    private var showsFooter: Bool { kind == .spaces || kind == .spaceMake }
    private var showsToggle: Bool { kind == .wide }
    /// The hues of the four sidebar tabs.
    private let tabHues: [Double] = [250, 60, 195, 330]
    private let left: CGFloat = 90, top: CGFloat = 6
    private var pageW: CGFloat { w - left - 6 }
    private var pageH: CGFloat { h - 12 }
    private var right: CGFloat { w - 6 }

    private var ink: Color { dark ? .white : .black }
    private var pageFill: Color { grey(dark ? 38 : 255) }
    private var raisedFill: Color { grey(dark ? 66 : 255) }
    private var menuFill: Color { grey(dark ? 60 : 250) }
    private var textGrey: Color { grey(dark ? 150 : 154) }
    private var blue: Color { oklch(dark ? 0.55 : 0.6, 0.13, 250) }

    /// 0 to 1 from one moment to another; and there and back.
    private func rise(_ from: Double, _ to: Double) -> Double { t <= from ? 0 : t >= to ? 1 : ease((t - from) / (to - from)) }
    private func spell(_ from: Double, _ full: Double, _ until: Double, _ gone: Double) -> Double { rise(from, full) - rise(until, gone) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ground(kind.hue)
            // It clears before it starts again: the end is never seen through the beginning.
            scene
                .frame(width: w, height: h, alignment: .topLeading)
                .compositingGroup()
                .opacity(spell(0, 0.03, 0.96, 0.99))
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    /// Each boxed on its own: as one type they are more than the compiler can carry.
    private var scene: AnyView {
        switch (kind, chapter) {
        case (.splitDrag, 0): AnyView(splitDrag)
        case (.splitDrag, _): AnyView(splitButton)
        case (.splitGrip, 0): AnyView(splitGrip)
        case (.splitGrip, 1): AnyView(splitName)
        case (.splitGrip, _): AnyView(splitAdd)
        case (.favourites, _): AnyView(favourites)
        case (.spaceMake, _): AnyView(spaceMake)
        case (.spaces, _): AnyView(spaces)
        case (.pill, _): AnyView(pill)
        case (.tabCard, _): AnyView(tabCard)
        case (.wide, _): AnyView(wide)
        case (.notes, 0): AnyView(notes)
        case (.notes, _): AnyView(notesSite)
        case (.ramble, _): AnyView(ramble(byKey: chapter == 0))
        case (.peek, _): AnyView(peek(splits: chapter == 1))
        case (.ai, 0): AnyView(ai)
        case (.ai, _): AnyView(aiAsks)
        case (.recording, _): AnyView(recording(call: false))
        case (.call, _): AnyView(recording(call: true))
        }
    }

    // MARK: Split View

    private var gap: CGFloat { 4 }
    private var half: CGFloat { (pageW - gap) / 2 }
    private var paneY: CGFloat { top + 17 }
    private var paneH: CGFloat { pageH - 17 }

    /// Over the page a tab in hand opens its place, at the side it is nearer to; let go, it fills it.
    @ViewBuilder private var splitDrag: some View {
        let atLeft = rise(0.29, 0.37) - rise(0.47, 0.55), atRight = rise(0.47, 0.55)
        let both = rise(0.66, 0.75), moves = half + gap
        sidebar(tabs: [])
        if both < 0.5 { row(0, hue: tabHues[0], fill: raisedFill) } else { splitRow([tabHues[0], tabHues[2]]) }
        row(1, hue: tabHues[1])
        row(3 - both, hue: tabHues[3])
        splitHead([tabHues[0], tabHues[2]]).opacity(both)
        place(x: left).opacity(atLeft)
        place(x: left + moves).opacity(atRight * (1 - both))
        card(x: left + moves * atLeft, y: top + 17 * both, w: pageW - moves * (atLeft + atRight), h: pageH - 17 * both, hue: tabHues[0], pane: both)

        let handX = keyframes(t, [(0, 0), (0.18, 0), (0.33, 1), (0.42, 1), (0.54, 2), (1, 2)])
        let stops: [CGFloat] = [7, left + half / 2 - 38, left + moves + half / 2 - 38]
        let x = handX < 1 ? stops[0] + (stops[1] - stops[0]) * handX : stops[1] + (stops[2] - stops[1]) * (handX - 1)
        let y = tabY(2) + (86 - tabY(2)) * min(1, handX)
        let grown = rise(0.64, 0.76)
        // From the tab in hand to its page.
        card(x: x + (left + moves - x) * grown, y: y + (paneY - y) * grown, w: 76 + (half - 76) * grown, h: 19 + (paneH - 19) * grown, hue: tabHues[2], pane: 1)
            .opacity(t > 0.64 ? 1 : 0)
        tab(x: x, y: y, hue: tabHues[2], fill: t > 0.17 ? raisedFill : nil)
            .shadow(color: .black.opacity(0.22 * rise(0.17, 0.21)), radius: 4, y: 3)
            .opacity(1 - rise(0.64, 0.655))
        hand([(0, 150, 150), (0.13, 48, tabY(2) + 11), (0.18, 48, tabY(2) + 11), (0.33, stops[1] + 41, 97), (0.42, stops[1] + 41, 97),
              (0.54, stops[2] + 41, 97), (0.68, stops[2] + 41, 97), (0.86, 200, 150)], presses: [(0.16, 0.63)])
    }

    /// The same without dragging: Split in the address field, and a tab from its list.
    @ViewBuilder private var splitButton: some View {
        let tools = spell(0.1, 0.15, 0.55, 0.59), list = spell(0.3, 0.35, 0.54, 0.58)
        let room = rise(0.58, 0.67), both = rise(0.58, 0.67), grown = rise(0.62, 0.74), moves = half + gap
        sidebar(tabs: [])
        if both < 0.5 { row(0, hue: tabHues[0], fill: raisedFill) } else { splitRow([tabHues[0], tabHues[2]]) }
        row(1, hue: tabHues[1])
        row(2, hue: tabHues[2]).opacity(1 - rise(0.58, 0.61))
        row(3 - both, hue: tabHues[3])
        splitHead([tabHues[0], tabHues[2]]).opacity(both)
        card(x: left, y: top + 17 * both, w: pageW - moves * room, h: pageH - 17 * both, hue: tabHues[0], pane: both,
             tools: tools, split: spell(0.22, 0.25, 0.55, 0.58), pressed: press(0.29))
        // Out of Add, where a new page comes from.
        card(x: right - 40 + (left + moves - right + 40) * grown, y: paneY, w: 40 + (half - 40) * grown, h: 20 + (paneH - 20) * grown, hue: tabHues[2], pane: 1)
            .opacity(rise(0.62, 0.65))
        tabList(x: right - 122, y: top + 20, rows: [tabHues[1], tabHues[2], tabHues[3]], lit: t > 0.44 ? 1 : nil).opacity(list)
        hand([(0, 150, 150), (0.12, 160, 17), (0.17, 160, 17), (0.25, right - 8, 19), (0.33, right - 8, 19), (0.45, 236, top + 72), (0.56, 236, top + 72), (0.8, 200, 150)],
             presses: [(0.28, 0.29), (0.52, 0.53)])
    }

    /// The six dots at the start of a page's own toolbar pick it up; the other makes room.
    @ViewBuilder private var splitGrip: some View {
        let lift = rise(0.3, 0.38) - rise(0.66, 0.76), swap = rise(0.44, 0.56), moves = half + gap
        let order = swap < 0.5 ? [tabHues[0], tabHues[1]] : [tabHues[1], tabHues[0]]
        let gripX = left + 9, gripY = paneY + 9
        let handX = keyframes(t, [(0, 150), (0.05, 150), (0.22, gripX), (0.32, gripX), (0.54, left + moves + half / 2), (0.66, left + moves + half / 2), (0.86, 170), (1, 170)])
        let handY = keyframes(t, [(0, 150), (0.05, 150), (0.22, gripY), (0.32, gripY), (0.54, 96), (0.66, 96), (0.86, 150), (1, 150)])
        sidebar(tabs: [])
        splitRow(order).opacity(abs(swap * 2 - 1))
        row(1, hue: tabHues[2])
        row(2, hue: tabHues[3])
        splitHead(order, logos: abs(swap * 2 - 1))
        card(x: left + moves * (1 - swap), y: paneY, w: half, h: paneH, hue: tabHues[1], pane: 1)
        // In the hand it is a small picture of its page.
        let home = t < 0.5 ? left : left + moves, tall = paneH + (64 - paneH) * lift
        let atX = max(left + 3, handX - half * 0.3), atY = max(paneY + 3, handY - 16)
        card(x: 0, y: 0, w: half, h: tall, hue: tabHues[0], pane: 1, grip: rise(0.18, 0.22) - rise(0.7, 0.76))
            .shadow(color: .black.opacity(0.35 * lift), radius: 7, y: 4)
            .scaleEffect(1 - 0.4 * lift, anchor: .topLeading)
            .offset(x: home + (atX - home) * lift, y: paneY + (atY - paneY) * lift)
        hand([], x: handX, y: handY + 2, presses: [(0.28, 0.65)])
    }

    /// The name at the top opens its panel: a name, and a colour round the whole split.
    @ViewBuilder private var splitName: some View {
        let open = spell(0.2, 0.25, 0.86, 0.9), typed = keyframes(t, [(0, 0), (0.38, 0), (0.5, 4), (1, 4)])
        let unfolded = rise(0.585, 0.62), tint = rise(0.74, 0.8), dots = [150, 250, 220, 290, 340, 25].map(Double.init)
        let name = typed < 0.5 ? nil : String("Trip".prefix(Int(typed.rounded())))
        sidebar(tabs: [])
        splitRow([tabHues[0], tabHues[1]])
        row(1, hue: tabHues[2])
        row(2, hue: tabHues[3])
        box(x: left - 2, y: top - 3, w: pageW + 5, h: pageH + 6, radius: 10, fill: oklch(dark ? 0.45 : 0.8, 0.07, 290)).opacity(tint)
        let inset = 2 * tint
        card(x: left + inset, y: paneY, w: half - inset, h: paneH - inset, hue: tabHues[0], pane: 1)
        card(x: left + half + gap, y: paneY, w: half - inset, h: paneH - inset, hue: tabHues[1], pane: 1)
        splitHead([tabHues[0], tabHues[1]], name: rise(0.52, 0.53) > 0 ? "Trip" : nil, lit: spell(0.1, 0.13, 0.9, 0.93), pressed: press(0.18))
        ZStack(alignment: .topLeading) {
            sheet(w: 134, h: 88)
            box(x: 6, y: 6, w: 100, h: 17, radius: 5, fill: ink.opacity(0.09 * spell(0.3, 0.33, 0.56, 0.58)))
            words(name ?? "Recipes", x: 11, y: 8.5, size: 9, weight: .semibold, opacity: t > 0.36 && name == nil ? 0.35 : 0.85)
                .opacity(1 - rise(0.57, 0.585))
            Circle().strokeBorder(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center), lineWidth: 1.5)
                .frame(width: 11, height: 11).offset(x: 115, y: 9).opacity(1 - rise(0.57, 0.585))
            ForEach(0..<6) { i in
                box(x: 10 + CGFloat(i) * 21, y: 9, w: 11, h: 11, radius: 5.5, fill: oklch(0.62, 0.12, dots[i]), scale: i == 3 ? 1 + 0.2 * rise(0.69, 0.72) : 1)
            }
            .opacity(unfolded)
            box(x: 0, y: 28, w: 134, h: 0.5, radius: 0, fill: ink.opacity(0.16))
            ForEach(0..<2) { i in
                box(x: 8, y: 34 + CGFloat(i) * 16, w: 16, h: 11, radius: 3, fill: hero(tabHues[i]))
                bar(x: 30, y: 37.5 + CGFloat(i) * 16, w: [58, 44][i], ink.opacity(0.35))
            }
            box(x: 0, y: 67, w: 134, h: 0.5, radius: 0, fill: ink.opacity(0.16))
            words("Separate tabs", x: 8, y: 72, size: 8)
        }
        .offset(x: left + 3, y: top + 19)
        .opacity(open)
        let dot = left + 3 + 10 + 63 + 8
        hand([(0, 170, 150), (0.12, left + 30, 19), (0.22, left + 30, 19), (0.3, left + 72, 41), (0.5, left + 72, 41), (0.56, left + 126, 42), (0.62, left + 126, 42),
              (0.69, dot, 43), (0.8, dot, 43), (0.94, 200, 150)], presses: [(0.17, 0.18), (0.34, 0.35), (0.58, 0.59), (0.73, 0.74)])
    }

    /// Add, and a third page from its list.
    @ViewBuilder private var splitAdd: some View {
        let list = spell(0.24, 0.29, 0.48, 0.52), third = rise(0.52, 0.62), grown = rise(0.56, 0.7)
        let pane = half + ((pageW - gap * 2) / 3 - half) * third
        let hues = third < 0.5 ? [tabHues[0], tabHues[1]] : [tabHues[0], tabHues[1], tabHues[3]]
        sidebar(tabs: [])
        splitRow(hues)
        row(1, hue: tabHues[2])
        row(2, hue: tabHues[3]).opacity(1 - rise(0.52, 0.55))
        card(x: left, y: paneY, w: pane, h: paneH, hue: tabHues[0], pane: 1)
        card(x: left + pane + gap, y: paneY, w: pane, h: paneH, hue: tabHues[1], pane: 1)
        let last = (pageW - gap * 2) / 3, lastX = right - last
        card(x: right - 40 + (lastX - right + 40) * grown, y: paneY, w: 40 + (last - 40) * grown, h: 20 + (paneH - 20) * grown, hue: tabHues[3], pane: 1)
            .opacity(rise(0.56, 0.59))
        splitHead(hues, adds: true, add: spell(0.15, 0.18, 0.5, 0.53), addPressed: press(0.22))
        tabList(x: right - 122, y: top + 20, rows: [tabHues[2], tabHues[3]], lit: t > 0.38 ? 1 : nil).opacity(list)
        hand([(0, 170, 150), (0.17, right - 12, 19), (0.27, right - 12, 19), (0.39, 236, top + 72), (0.5, 236, top + 72), (0.8, 190, 150)],
             presses: [(0.21, 0.22), (0.46, 0.47)])
    }

    /// Kept free for the tab in hand (AlborSplitRoom): a soft fill, no words.
    private func place(x: CGFloat) -> some View { box(x: x, y: top, w: half, h: pageH, radius: 8, fill: ink.opacity(0.08)) }

    /// Over a split's pages: its name with their icons, and Add.
    private func splitHead(_ hues: [Double], logos: Double = 1, name: String? = nil, lit: Double = 0, pressed: Double = 0, adds: Bool = false, add: Double = 0, addPressed: Double = 0) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 4) {
                Text(verbatim: name ?? "Recipes").font(.system(size: 9, weight: .medium)).foregroundStyle(ink).opacity(0.8)
                HStack(spacing: -1) {
                    ForEach(Array(hues.enumerated()), id: \.offset) { _, hue in
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(oklch(0.66, 0.13, hue)).frame(width: 9, height: 9)
                    }
                }
                .opacity(logos)
            }
            .fixedSize()
            .padding(.horizontal, 4)
            .frame(height: 15)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ink.opacity(0.13 * lit + 0.13 * pressed)))
            .offset(x: left, y: top)
            if adds {
                button(x: right - 36, y: top, w: 36, h: 15, lit: add, pressed: addPressed)
                icon(add > 0.5 ? .split : .plus, x: right - 32, y: top + 3.5, size: 8.5)
                words("Add", x: right - 21, y: top + 2, size: 9, weight: .medium)
            }
        }
    }

    /// The list Split and Add open: search, a new page, and the tabs.
    private func tabList(x: CGFloat, y: CGFloat, rows: [Double], lit: Int?) -> some View {
        ZStack(alignment: .topLeading) {
            sheet(w: 120, h: 40 + CGFloat(rows.count) * 16)
            words("Search tabs, bookmarks…", x: 8, y: 4.5, size: 7.5, opacity: 0.45)
            box(x: 0, y: 18, w: 120, h: 0.5, radius: 0, fill: ink.opacity(0.16))
            icon(.plus, x: 9, y: 24, size: 8)
            words("New page", x: 23, y: 23, size: 8)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, hue in
                let at = 36 + CGFloat(i) * 16
                if lit == i { box(x: 4, y: at, w: 112, h: 16, radius: 5, fill: ink.opacity(0.1)) }
                box(x: 8, y: at + 3.5, w: 9, h: 9, radius: 3, fill: oklch(0.66, 0.13, hue))
                bar(x: 23, y: at + 6, w: [52, 40, 58][i], ink.opacity(0.45))
            }
        }
        .offset(x: x, y: y)
    }

    // MARK: Favourites and spaces

    /// Up to the empty places at the top, where a lone favourite takes the whole row.
    @ViewBuilder private var favourites: some View {
        let up = rise(0.2, 0.42), landed = rise(0.5, 0.6), name = 1 - landed
        sidebar(tabs: [], ghosts: 1 - landed, wells: spell(0.2, 0.26, 0.62, 0.66))
        row(0, hue: tabHues[0], fill: raisedFill)
        row(1, hue: tabHues[1])
        row(3 - landed, hue: tabHues[3])
        card(x: left, y: top, w: pageW, h: pageH, hue: tabHues[0])
        ZStack(alignment: .topLeading) {
            Rectangle().fill(t > 0.18 ? raisedFill : .clear)
            box(x: 6 * name + 32.5 * landed, y: 4.5, w: 10, h: 10, radius: 3.5, fill: oklch(0.66, 0.13, tabHues[2]))
            bar(x: 21, y: 7.5, w: 34, ink.opacity(0.4 * max(0, name * 2 - 1)))
        }
        .frame(width: 76, height: 19)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .shadow(color: .black.opacity(0.22 * spell(0.18, 0.22, 0.46, 0.54)), radius: 4, y: 3)
        .offset(x: 7, y: tabY(2) + up * (favY - tabY(2)))
        hand([(0, 150, 150), (0.15, 52, tabY(2) + 11), (0.2, 52, tabY(2) + 11), (0.42, 52, favY + 11), (0.54, 52, favY + 11), (0.74, 150, 120)], presses: [(0.18, 0.47)])
    }

    /// + in the footer, New Space, a name, a colour, Create space.
    @ViewBuilder private var spaceMake: some View {
        let menu = spell(0.12, 0.15, 0.27, 0.29), form = spell(0.33, 0.37, 0.78, 0.8), made = rise(0.81, 0.85)
        let colours = spell(0.55, 0.58, 0.67, 0.69), tinted = rise(0.64, 0.68)
        let typed = keyframes(t, [(0, 0), (0.4, 0), (0.48, 4), (1, 4)])
        let fill = tinted > 0.5 ? 330.0 : 250
        ground(330, chroma: 0.06).opacity(tinted)
        // One leaves before the next comes.
        sidebar(tabs: tabHues, selected: 0, tray: false, plus: spell(0.06, 0.09, 0.27, 0.29), plusPressed: press(0.11)).opacity(1 - rise(0.29, 0.32))
        sidebar(tabs: [], name: "Work", spaces: 2, current: 1, tray: false).opacity(made)
        ZStack(alignment: .topLeading) {
            box(x: 34, y: 28, w: 20, h: 20, radius: 7, fill: oklch(dark ? 0.55 : 0.7, 0.09, fill))
            words("Make a new space", x: 0, y: 52, size: 8, weight: .semibold, width: left)
            ForEach(0..<3) { i in
                box(x: 7, y: 68 + CGFloat(i) * 21, w: 76, h: 17, radius: 6, fill: ink.opacity(i == 2 ? 0.09 + 0.09 * spell(0.51, 0.53, 0.67, 0.69) : 0.09))
            }
            words(typed < 0.5 ? "Name it" : String("Work".prefix(Int(typed.rounded()))), x: 13, y: 71.5, size: 8, opacity: typed < 0.5 ? 0.45 : 0.9)
            words("Profile", x: 13, y: 92.5, size: 8)
            words("Colour", x: 13, y: 113.5, size: 8)
            box(x: 68, y: 114.5, w: 8, h: 8, radius: 4, fill: oklch(0.66, 0.13, fill))
            box(x: 7, y: 148, w: 76, h: 19, radius: 7, fill: oklch((dark ? 0.52 : 0.6) - 0.05 * spell(0.72, 0.74, 0.78, 0.8), 0.09, fill), scale: 1 - 0.05 * press(0.77))
            words("Create space", x: 7, y: 152, size: 8, weight: .semibold, width: 76, color: .white)
        }
        .opacity(form)
        lights
        card(x: left, y: top, w: pageW, h: pageH, hue: tabHues[0], plain: made > 0.5)
        ZStack(alignment: .topLeading) {
            sheet(w: 96, h: 70)
            box(x: 4, y: 51, w: 88, h: 15, radius: 5, fill: blue).opacity(rise(0.2, 0.21))
            ForEach(0..<4) { i in
                words(["New Tab", "New Folder", "New Live Folder…", "New Space"][i], x: 10, y: 6.5 + CGFloat(i) * 15.5, size: 8,
                      color: i == 3 && t > 0.2 ? .white : nil)
            }
        }
        .offset(x: 72, y: 90)
        .opacity(menu)
        ZStack(alignment: .topLeading) {
            sheet(w: 92, h: 24)
            ForEach(0..<5) { i in
                box(x: 8 + CGFloat(i) * 16.5, y: 6.5, w: 11, h: 11, radius: 5.5, fill: oklch(0.66, 0.13, [250, 195, 145, 60, 330][i]))
            }
        }
        .offset(x: 87, y: 106)
        .opacity(colours)
        hand([(0, 150, 130), (0.08, 79, 175), (0.14, 79, 175), (0.21, 140, 151), (0.28, 140, 151), (0.38, 60, 80), (0.48, 60, 80), (0.52, 74, 121), (0.57, 74, 121),
              (0.62, 168, 121), (0.67, 168, 121), (0.73, 70, 160), (0.79, 70, 160), (0.94, 150, 130)],
             presses: [(0.1, 0.11), (0.25, 0.26), (0.53, 0.54), (0.63, 0.64), (0.76, 0.77)])
    }

    /// Two fingers across the sidebar, then back by the icon in the footer.
    @ViewBuilder private var spaces: some View {
        let turn = rise(0.14, 0.36) - rise(0.72, 0.82)
        ground(145, chroma: 0.06).opacity(turn)
        ZStack(alignment: .topLeading) {
            sidebar(tabs: tabHues, selected: 0, footer: false, tray: false).offset(x: -left * turn)
            sidebar(tabs: [145, 25], selected: 0, name: "Work", footer: false, tray: false).offset(x: left * (1 - turn))
        }
        .frame(width: left, height: h, alignment: .topLeading)
        .clipped()
        lights
        button(x: 29.5, y: 165, w: 15, h: 15, lit: spell(0.6, 0.64, 0.8, 0.84), pressed: press(0.71))
        foot(spaces: 2, current: turn)
        card(x: left, y: top, w: pageW, h: pageH, hue: turn > 0.5 ? 145 : tabHues[0])
        ForEach(0..<2) { i in
            Circle().fill(ink.opacity(0.3)).overlay(Circle().fill(.white.opacity(0.35)).padding(2))
                .frame(width: 15, height: 15)
                .offset(x: 58 - 40 * rise(0.13, 0.32) + CGFloat(i) * 12, y: 118 - CGFloat(i) * 7)
                .opacity(spell(0.06, 0.12, 0.32, 0.38))
        }
        hand([(0, 150, 130), (0.44, 150, 130), (0.62, 40, 176), (0.78, 40, 176), (0.92, 150, 130)], presses: [(0.7, 0.71)])
            .opacity(rise(0.4, 0.46))
    }

    // MARK: What hides

    /// Out at the edge under the pointer; one press more, and Notes is open.
    @ViewBuilder private var pill: some View {
        let open = rise(0.66, 0.76)
        sidebar(tabs: tabHues, selected: 0)
        card(x: left, y: top, w: pageW - 100 * open, h: pageH, hue: tabHues[0])
        panel(open, title: "New note", icons: [.close]) { words("Write a note", x: 8, y: 28, size: 8, opacity: 0.4) }
        edgePill(spell(0.26, 0.33, 0.66, 0.7), lit: 0, on: spell(0.46, 0.5, 0.66, 0.7), pressed: press(0.63))
        hand([(0, w - 150, 150), (0.24, w - 8, 95), (0.38, w - 8, 95), (0.5, w - 15, 107), (0.68, w - 15, 107), (0.88, 150, 140)], presses: [(0.62, 0.63)])
    }

    /// The side pill, centred on the page's edge: Notes and Albor AI, under the extensions in its own lesson.
    /// `lit`: which of the two the pointer is on.
    private func edgePill(_ out: Double, lit: Int, on: Double, pressed: Double) -> some View {
        let more: CGFloat = kind == .pill ? 42 : 0, tall = 44 + more
        return ZStack(alignment: .topLeading) {
            box(x: 0, y: 0, w: 26, h: tall, radius: 10, fill: grey(dark ? 70 : 248)).shadow(color: .black.opacity(0.35), radius: 5, y: 3)
            if more > 0 {
                box(x: 7, y: 8, w: 12, h: 12, radius: 4, fill: oklch(0.66, 0.13, 25))
                box(x: 7, y: 26, w: 12, h: 12, radius: 4, fill: oklch(0.6, 0.13, 250))
                box(x: 8, y: 43, w: 10, h: 0.75, radius: 0, fill: ink.opacity(0.25))
            }
            button(x: 4, y: 4 + more + CGFloat(lit) * 18, w: 18, h: 17, lit: on, pressed: pressed)
            icon(.notes, x: 7, y: 6.5 + more, size: 12)
            icon(.chat, x: 7, y: 24.5 + more, size: 12)
        }
        .frame(width: 26, height: tall, alignment: .topLeading)
        .offset(x: w - 36 + 32 * (1 - out), y: h / 2 - tall / 2)
        .opacity(out)
    }

    /// The pointer rests on a tab, and its card comes out beside it: here its bookmark is pressed.
    @ViewBuilder private var tabCard: some View {
        let out = spell(0.28, 0.35, 0.9, 0.94), saved = rise(0.7, 0.71)
        let on = t < 0.52 ? nil : t < 0.6 ? 0 : 1
        sidebar(tabs: tabHues, selected: 0)
        row(1, hue: tabHues[1], fill: ink.opacity(0.1)).opacity(spell(0.15, 0.18, 0.9, 0.94))
        card(x: left, y: top, w: pageW, h: pageH, hue: tabHues[0])
        ZStack(alignment: .topLeading) {
            sheet(w: 116, h: 106)
            box(x: 5, y: 5, w: 106, h: 56, radius: 6, fill: hero(tabHues[1]))
            bar(x: 9, y: 67, w: 62, ink.opacity(0.65))
            bar(x: 9, y: 75, w: 38, ink.opacity(0.3))
            ForEach(Array([AlborIconName.pin, .bookmark, .split, .chat].enumerated()), id: \.offset) { i, name in
                button(x: 10 + CGFloat(i) * 26, y: 84, w: 18, h: 18, lit: on == i ? 1 : 0, pressed: i == 1 ? press(0.7) : 0)
                icon(name, x: 13 + CGFloat(i) * 26, y: 87, size: 12, filled: i == 1 && saved > 0)
            }
        }
        .frame(width: 116, height: 106, alignment: .topLeading)
        .scaleEffect(0.97 + 0.03 * out, anchor: .leading)
        .offset(x: left + 5, y: 62)
        .opacity(out)
        hand([(0, 190, 165), (0.16, 60, tabY(1) + 11), (0.4, 60, tabY(1) + 11), (0.53, 117, 158), (0.58, 117, 158), (0.63, 143, 158), (0.86, 143, 158), (0.96, 190, 170)],
             presses: [(0.69, 0.7)])
    }

    /// The keys go down and the tabs slide away; the button left at the top brings them back.
    @ViewBuilder private var wide: some View {
        let away = rise(0.2, 0.33) - rise(0.72, 0.85), down = spell(0.15, 0.18, 0.23, 0.27), keys = 1 - rise(0.42, 0.47)
        sidebar(tabs: tabHues, selected: 0, tray: false).offset(x: -92 * away)
        icon(.sidebar, x: 40, y: 7.5, size: 9).opacity(1 - rise(0.2, 0.23) + rise(0.82, 0.85))
        card(x: left - 84 * away, y: top, w: pageW + 84 * away, h: pageH, hue: tabHues[0], opener: away, openerLit: spell(0.6, 0.63, 0.76, 0.79), pressed: press(0.71), lines: 2)
        lights.offset(y: 2.5 * away)
        key("⌘", down, x: w / 2 - 33, y: h - 46).opacity(keys)
        key("S", down, x: w / 2 + 3, y: h - 46).opacity(keys)
        hand([(0, 190, 150), (0.46, 190, 150), (0.62, 50, 19), (0.76, 50, 19), (0.92, 190, 150)], presses: [(0.7, 0.71)]).opacity(rise(0.44, 0.48))
    }

    private func key(_ name: String, _ down: Double, x: CGFloat, y: CGFloat) -> some View {
        Text(verbatim: name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(dark ? grey(28) : .white)
            .frame(width: 30, height: 30)
            .background(grey(dark ? 235 : 40), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(1 - 0.12 * down)
            .shadow(color: .black.opacity(0.25 * (1 - down)), radius: 3, y: 2)
            .offset(x: x, y: y)
    }

    // MARK: Beside the page

    /// Out of the side pill, and written in.
    @ViewBuilder private var notes: some View {
        let open = rise(0.4, 0.5)
        sidebar(tabs: tabHues, selected: 0)
        card(x: left, y: top, w: pageW - 100 * open, h: pageH, hue: tabHues[0])
        panel(open, title: "New note", icons: [.close]) {
            words("Write a note", x: 8, y: 28, size: 8, opacity: t < 0.6 ? 0.4 : 0)
            ForEach(0..<3) { i in
                let from = 0.6 + Double(i) * 0.1
                bar(x: 8, y: 31 + CGFloat(i) * 12, w: [70, 54, 62][i] * rise(from, from + 0.1), textGrey)
            }
        }
        edgePill(spell(0.14, 0.2, 0.4, 0.44), lit: 0, on: spell(0.27, 0.3, 0.4, 0.44), pressed: press(0.37))
        hand([(0, w - 120, 150), (0.13, w - 8, 95), (0.2, w - 8, 95), (0.3, w - 15, 87), (0.42, w - 15, 87), (0.6, 170, 150)], presses: [(0.36, 0.37)])
    }

    /// Kept with the site from its menu: it goes with the page, and comes back with it.
    @ViewBuilder private var notesSite: some View {
        let menu = spell(0.17, 0.21, 0.36, 0.39), elsewhere = rise(0.56, 0.6) - rise(0.78, 0.82)
        let open = 1 - rise(0.56, 0.63) + rise(0.78, 0.86), chosen = t < 0.55 || t > 0.77 ? 0 : 1
        sidebar(tabs: tabHues, selected: chosen)
        card(x: left, y: top, w: pageW - 100 * open, h: pageH, hue: elsewhere > 0.5 ? tabHues[1] : tabHues[0])
        panel(open, title: "Packing", icons: [.more, .close], lit: 0, on: spell(0.1, 0.13, 0.36, 0.39), pressed: press(0.16)) {
            ForEach(0..<3) { i in bar(x: 8, y: 31 + CGFloat(i) * 12, w: [70, 54, 62][i], textGrey) }
        }
        ZStack(alignment: .topLeading) {
            sheet(w: 100, h: 39)
            box(x: 4, y: 4, w: 92, h: 15, radius: 5, fill: blue).opacity(rise(0.27, 0.28))
            words("Attach to This Site", x: 9, y: 6.5, size: 8, color: t > 0.27 ? .white : nil)
            words("Attach to This Page", x: 9, y: 22, size: 8)
        }
        .offset(x: right - 102, y: top + 21)
        .opacity(menu)
        hand([(0, 170, 150), (0.12, w - 24, 23), (0.2, w - 24, 23), (0.29, w - 26, 40), (0.38, w - 26, 40), (0.52, 60, tabY(1) + 11), (0.62, 60, tabY(1) + 11),
              (0.72, 60, tabY(0) + 11), (0.8, 60, tabY(0) + 11), (0.94, 150, 150)], presses: [(0.15, 0.16), (0.35, 0.36), (0.55, 0.56), (0.77, 0.78)])
    }

    /// A click in the field, then the key held or the mic pressed; the words arrive once it stops.
    @ViewBuilder private func ramble(byKey: Bool) -> some View {
        let clicked = rise(0.13, 0.15), voice = spell(0.28, 0.33, 0.66, 0.7), said = rise(0.74, 0.8)
        let held = byKey ? spell(0.24, 0.27, 0.66, 0.69) : 0
        let fieldW = w - 76, micX = 38 + fieldW - 22, pink = oklch(dark ? 0.74 : 0.52, 0.12, 330)
        lights.offset(y: 2.5)
        card(x: 6, y: top, w: w - 12, h: pageH, hue: 330, opener: 1, plain: true)
        lights.offset(y: 2.5)
        box(x: 36.5, y: 58.5, w: fieldW + 3, h: 31, radius: 10.5, fill: pink.opacity(0.35 * clicked))
        box(x: 38, y: 60, w: fieldW, h: 28, radius: 9, fill: dark ? grey(50) : grey(244))
        words("Search or enter address", x: 50, y: 68.5, size: 9, opacity: t < 0.28 ? 0.4 : 0)
        box(x: 47.5, y: 67, w: 1, h: 14, radius: 0.5, fill: ink.opacity(t > 0.15 && t < 0.74 ? 0.8 : 0))
        words("Remind me to call Sam on Friday", x: 50, y: 68.5, size: 9, opacity: 0.9 * said)
        ForEach(0..<9) { i in
            let beat = abs(sin(t * 27 + Double(i) * 0.9)) * abs(sin(t * 12.6 + Double(i) * 0.5))
            let tall = 3 + 13 * beat * voice
            box(x: micX - 66 + CGFloat(i) * 6, y: 74 - tall / 2, w: 3.5, h: tall, radius: 1.75, fill: pink).opacity(voice)
        }
        button(x: micX - 4, y: 64, w: 20, h: 20, lit: byKey ? 0 : spell(0.21, 0.24, 0.72, 0.75), pressed: byKey ? 0 : press(0.28) + press(0.66))
        icon(.mic, x: micX, y: 68, size: 12, filled: voice > 0.5, color: voice > 0.5 ? pink : nil)
        if byKey {
            key("⌥", held, x: w / 2 - 15, y: 118)
            words("right Option key", x: 0, y: 153, size: 8, opacity: 0.55, width: w)
        } else {
            words("or press the mic, and again to stop", x: 0, y: 128, size: 8, opacity: 0.55, width: w)
        }
        hand(byKey ? [(0, 190, 160), (0.11, 150, 78), (0.18, 150, 78), (0.3, 236, 150)]
                   : [(0, 190, 160), (0.1, 150, 78), (0.15, 150, 78), (0.23, micX + 10, 79), (0.72, micX + 10, 79), (0.88, 236, 150)],
             presses: byKey ? [(0.12, 0.13)] : [(0.12, 0.13), (0.27, 0.28), (0.65, 0.66)])
    }

    /// Option held, a link clicked: its page over this one, with Close, Split and New Tab beside it.
    @ViewBuilder private func peek(splits: Bool) -> some View {
        let held = spell(0.17, 0.2, 0.34, 0.37), done = rise(0.74, 0.84), both = splits ? done : 0
        let out = rise(0.32, 0.42) - (splits ? 0 : done), shade = rise(0.32, 0.42) - done
        let peekX = left + 34, peekY: CGFloat = 40, peekW = pageW - 44, peekH = h - 60, moves = half + gap
        sidebar(tabs: [])
        if both < 0.5 { row(0, hue: tabHues[0], fill: raisedFill) } else { splitRow([tabHues[0], tabHues[1]]) }
        row(1, hue: tabHues[2])
        row(2, hue: tabHues[3])
        if splits { splitHead([tabHues[0], tabHues[1]]).opacity(both) }
        card(x: left, y: top + 17 * both, w: pageW - moves * both, h: pageH - 17 * both, hue: tabHues[0], pane: both, lines: 2)
        bar(x: left + 9, y: 131 + 9 * both, w: 44, oklch(dark ? 0.7 : 0.55, 0.13, 250))
        box(x: left + 9, y: 136 + 9 * both, w: 44, h: 0.75, radius: 0, fill: oklch(dark ? 0.7 : 0.55, 0.13, 250))
        key("⌥", held, x: w - 60, y: h - 48).opacity(1 - rise(0.32, 0.36))
        box(x: left, y: top + 17 * both, w: pageW - moves * both, h: pageH - 17 * both, radius: 8, fill: .black.opacity(0.3 * shade))
        ZStack(alignment: .topLeading) {
            // Split: the page over this one goes to its place beside it.
            card(x: peekX + (left + moves - peekX) * both, y: peekY + (paneY - peekY) * both, w: peekW + (half - peekW) * both, h: peekH + (paneH - peekH) * both,
                 hue: tabHues[1], pane: both, bare: 1 - both, lines: 4)
                .shadow(color: .black.opacity(0.4 * (1 - both)), radius: 8, y: 5)
            Group {
                box(x: peekX, y: peekY - 15, w: 52, h: 12, radius: 4, fill: raisedFill)
                bar(x: peekX + 7, y: peekY - 11, w: 36, ink.opacity(0.5))
                box(x: peekX - 26, y: peekY, w: 21, h: 60, radius: 7, fill: raisedFill)
                button(x: peekX - 24, y: peekY + (splits ? 21 : 2), w: 17, h: 18, lit: spell(0.52, 0.55, 0.74, 0.77), pressed: press(0.72))
                icon(.close, x: peekX - 20.5, y: peekY + 6, size: 10)
                icon(.split, x: peekX - 20.5, y: peekY + 25, size: 10)
                icon(.copyPlus, x: peekX - 20.5, y: peekY + 44, size: 10)
            }
            .opacity(1 - rise(0.74, 0.76))
        }
        .frame(width: w, height: h, alignment: .topLeading)
        // Out of the link, and back into it.
        .scaleEffect(max(0.001, out), anchor: UnitPoint(x: (left + 38) / w, y: 134 / h))
        .opacity(min(1, out * 3))
        let buttonY = peekY + (splits ? 32 : 13)
        hand([(0, 220, 110), (0.17, left + 38, 134), (0.36, left + 38, 134), (0.54, peekX - 13, buttonY), (0.76, peekX - 13, buttonY), (0.92, 220, 120)], presses: [(0.29, 0.3), (0.71, 0.72)])
    }

    /// From the side pill, a question, Send, and the answer beside the page.
    @ViewBuilder private var ai: some View {
        let open = rise(0.26, 0.35), typing = rise(0.4, 0.54), sent = rise(0.63, 0.68)
        sidebar(tabs: tabHues, selected: 0)
        card(x: left, y: top, w: pageW - 100 * open, h: pageH, hue: 250)
        panel(open, title: "New chat", icons: [.close]) {
            words("What are we doing?", x: 0, y: 76, size: 8, weight: .semibold, opacity: t < 0.6 ? 0.9 : 0, width: 96)
            Group {
                box(x: 28, y: 28 + 60 * (1 - sent), w: 60, h: 18, radius: 7, fill: ink.opacity(0.12))
                bar(x: 35, y: 35 + 60 * (1 - sent), w: 45, ink.opacity(0.6))
            }
            .opacity(rise(0.62, 0.65))
            ForEach(0..<4) { i in
                let from = 0.7 + Double(i) * 0.05
                bar(x: 8, y: 56 + CGFloat(i) * 11, w: [78, 70, 76, 44][i] * rise(from, from + 0.07), textGrey)
            }
            askField(typing: t < 0.62 ? typing : 0, send: press(0.61))
        }
        edgePill(spell(0.08, 0.13, 0.26, 0.3), lit: 1, on: spell(0.17, 0.2, 0.26, 0.3), pressed: press(0.24))
        hand([(0, w - 120, 150), (0.07, w - 8, 95), (0.12, w - 8, 95), (0.19, w - 15, 105), (0.27, w - 15, 105), (0.38, w - 60, 172), (0.52, w - 60, 172), (0.58, w - 14, 173), (0.66, w - 14, 173), (0.84, 160, 140)],
             presses: [(0.23, 0.24), (0.39, 0.4), (0.6, 0.61)])
    }

    /// Before it pays, sends or deletes: its question, and the two answers.
    @ViewBuilder private var aiAsks: some View {
        let asks = spell(0.12, 0.2, 0.66, 0.7), allowed = rise(0.71, 0.75)
        sidebar(tabs: tabHues, selected: 0)
        card(x: left, y: top, w: pageW - 100, h: pageH, hue: 250)
        panel(1, title: "New chat", icons: [.close]) {
            box(x: 28, y: 28, w: 60, h: 18, radius: 7, fill: ink.opacity(0.12))
            bar(x: 35, y: 35, w: 45, ink.opacity(0.6))
            bar(x: 8, y: 56, w: 78, textGrey)
            bar(x: 8, y: 67, w: 50, textGrey)
            ZStack(alignment: .topLeading) {
                box(x: 5, y: 0, w: 86, h: 58, radius: 8, fill: ink.opacity(0.08))
                words("Send this message", x: 11, y: 6, size: 7.5, weight: .semibold)
                words("on mail.example.com", x: 11, y: 18, size: 7, opacity: 0.6)
                box(x: 9, y: 36, w: 46, h: 15, radius: 7.5, fill: ink.opacity(0.1))
                words("Don’t allow", x: 9, y: 39.5, size: 6.5, weight: .semibold, width: 46)
                box(x: 58, y: 36, w: 30, h: 15, radius: 7.5, fill: oklch((dark ? 0.55 : 0.6) - 0.06 * rise(0.46, 0.5), 0.13, 250), scale: 1 - 0.06 * press(0.65))
                words("Allow", x: 58, y: 39.5, size: 6.5, weight: .semibold, width: 30, color: .white)
            }
            .offset(y: 82)
            .opacity(asks)
            words("Sent.", x: 8, y: 80, size: 8, opacity: 0.8 * allowed)
            askField(typing: 0, send: 0)
        }
        hand([(0, 160, 150), (0.3, 160, 150), (0.48, w - 22, top + 129), (0.68, w - 22, top + 129), (0.88, 160, 150)], presses: [(0.64, 0.65)])
    }

    /// The question field at the panel's foot: Send lights once there is something to send.
    private func askField(typing: Double, send: Double) -> some View {
        ZStack(alignment: .topLeading) {
            box(x: 5, y: pageH - 25, w: 86, h: 20, radius: 7, fill: ink.opacity(0.08))
            words("Ask anything…", x: 11, y: pageH - 20, size: 7.5, opacity: typing > 0 ? 0 : 0.4)
            bar(x: 11, y: pageH - 17, w: 52 * typing, ink.opacity(0.6))
            Circle().fill(typing > 0 ? blue : ink.opacity(0.08)).frame(width: 12, height: 12)
                .overlay(Image(systemName: "arrow.up").font(.system(size: 6.5, weight: .semibold)).foregroundStyle(typing > 0 ? .white : ink.opacity(0.4)))
                .scaleEffect(1 - 0.12 * send)
                .offset(x: 77, y: pageH - 21)
        }
    }

    /// In Notes, beside the page: Start, the words as they are said, Stop, and what to make of them.
    @ViewBuilder private func recording(call: Bool) -> some View {
        // A call records as its note opens; a lecture from Start.
        let on = call ? 0.03 : 0.2, stop = 0.66, runs = t > on && t < stop + 0.02
        let pulse = (t * 6).truncatingRemainder(dividingBy: 1), bars = [78, 66, 74, 40, 78, 58].map { CGFloat($0) }
        sidebar(tabs: tabHues, selected: 0)
        card(x: left, y: top, w: pageW - 100, h: pageH, hue: tabHues[0])
        panel(1, title: call ? "Call" : "Lecture", icons: [.close]) {
            ForEach(0..<6) { i in
                let from = on + 0.05 + Double(i) * 0.065
                bar(x: 8, y: 30 + CGFloat(i) * 12, w: bars[i] * rise(from, from + 0.06), textGrey)
            }
            if !call {
                ZStack(alignment: .topLeading) {
                    box(x: 5, y: 0, w: 86, h: 44, radius: 8, fill: ink.opacity(0.09))
                    words("Record a lecture", x: 11, y: 6, size: 8, weight: .semibold)
                    words("This room", x: 11, y: 26, size: 7.5, opacity: 0.6)
                    capsule("Start", x: 56, y: 22, w: 30, lit: rise(0.12, 0.15), pressed: press(0.18))
                }
                .offset(y: pageH - 49)
                .opacity(1 - rise(0.18, 0.21))
            }
            ZStack(alignment: .topLeading) {
                box(x: 5, y: pageH - 31, w: 86, h: 26, radius: 8, fill: ink.opacity(0.09))
                box(x: 11, y: pageH - 21.5, w: 7, h: 7, radius: 3.5, fill: Color(.sRGB, red: 0.85, green: 0.27, blue: 0.23))
                    .opacity(keyframes(pulse, [(0, 1), (0.5, 0.35), (1, 1)]))
                words("0:0\(min(9, max(0, Int((t - on) * kind.seconds[chapter]))))", x: 22, y: pageH - 23.5, size: 8, weight: .semibold)
                capsule("Stop", x: 60, y: pageH - 26, w: 26, lit: rise(0.58, 0.61), pressed: press(stop))
            }
            .opacity(runs ? spell(on, on + 0.03, stop, stop + 0.02) : 0)
            ZStack(alignment: .topLeading) {
                box(x: 5, y: 0, w: 86, h: call ? 42 : 67, radius: 8, fill: ink.opacity(0.09))
                words(call ? "Want a summary?" : "Want a summary", x: 11, y: 5, size: 7.5, weight: .semibold)
                if call {
                    capsule("Summary", x: 10, y: 21, w: 42, lit: rise(0.76, 0.79), pressed: press(0.85))
                } else {
                    words("or study notes?", x: 11, y: 14.5, size: 7.5, weight: .semibold)
                    capsule("Summary", x: 10, y: 27, w: 42, lit: rise(0.76, 0.79), pressed: press(0.85))
                    capsule("Both", x: 55, y: 27, w: 30)
                    capsule("Study Notes", x: 10, y: 46, w: 52)
                }
            }
            .offset(y: pageH - (call ? 47 : 72))
            .opacity(rise(0.69, 0.72))
        }
        let askY = top + pageH - (call ? 47 : 72) + (call ? 31 : 37)
        hand((call ? [(0, 160, 150), (0.5, 160, 150)] : [(0, 160, 150), (0.13, w - 20, h - 20), (0.22, w - 20, h - 20), (0.34, 160, 150), (0.5, 160, 150)])
             + [(0.6, w - 22, h - 18), (0.68, w - 22, h - 18), (0.78, w - 54, askY), (0.92, w - 54, askY)],
             presses: (call ? [] : [(0.17, 0.18)]) + [(0.65, 0.66), (0.84, 0.85)])
    }

    private func capsule(_ title: String, x: CGFloat, y: CGFloat, w: CGFloat, lit: Double = 0, pressed: Double = 0) -> some View {
        ZStack(alignment: .topLeading) {
            box(x: 0, y: 0, w: w, h: 16, radius: 8, fill: ink.opacity(0.1 + 0.08 * lit))
            words(title, x: 0, y: 3, size: 7.5, weight: .medium, width: w)
        }
        .frame(width: w, height: 16, alignment: .topLeading)
        .scaleEffect(1 - 0.07 * pressed)
        .offset(x: x, y: y)
    }

    /// The card Notes and Albor AI open in, right of the page: 96 wide.
    private func panel<Content: View>(_ open: Double, title: String, icons: [AlborIconName], lit: Int = 0, on: Double = 0, pressed: Double = 0,
                                      @ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(grey(dark ? 54 : 252))
            words(title, x: 8, y: 8, size: 8, weight: .semibold)
            button(x: 91 - CGFloat(icons.count - lit) * 10.5, y: 7, w: 11.5, h: 11.5, lit: on, pressed: pressed)
            ForEach(Array(icons.enumerated()), id: \.offset) { i, name in
                icon(name, x: 93 - CGFloat(icons.count - i) * 10.5, y: 9, size: 7.5)
            }
            content()
        }
        .frame(width: 96, height: pageH, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .offset(x: w - 102 + 104 * (1 - open), y: top)
    }

    // MARK: Pieces

    private func ground(_ hue: Double, chroma: Double = 0.045) -> some View {
        // A space's own colours run into each other (owner, 26 Dec 2026: "a gradient"): lit from the top left,
        // its neighbour's hue at the foot, and a low warm light there, as at dawn.
        Rectangle()
            .fill(.linearGradient(Gradient(colors: [oklch(dark ? 0.39 : 0.92, chroma * 1.15, hue - 6), oklch(dark ? 0.28 : 0.85, chroma * 1.15, hue + 28)])
                .colorSpace(.perceptual), startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RadialGradient(stops: (0...8).map { i in   // a bell curve, so it has no edge
                let x = Double(i) / 8
                return .init(color: oklch(dark ? 0.62 : 0.93, 0.07, 45).opacity((dark ? 0.22 : 0.5) * (exp(-4 * x * x) - exp(-4))), location: x)
            }, center: UnitPoint(x: 0.1, y: 1.15), startRadius: 0, endRadius: 200))
    }

    private func box(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, radius: CGFloat, fill: some ShapeStyle, scale: Double = 1) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(fill)
            .frame(width: max(0, w), height: max(0, h))
            .scaleEffect(scale)
            .offset(x: x, y: y)
    }

    /// What a button wears under the pointer: a soft fill, stronger while it is down.
    private func button(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, lit: Double, pressed: Double = 0) -> some View {
        box(x: x, y: y, w: w, h: h, radius: min(6, h / 3), fill: ink.opacity(0.13 * max(0, lit) + 0.13 * min(1, pressed)))
    }

    /// Down and up again, at that moment.
    private func press(_ at: Double) -> Double { spell(at - 0.02, at, at + 0.01, at + 0.05) }

    /// What is up for a moment: a menu, a list, a tab's card.
    private func sheet(w: CGFloat, h: CGFloat) -> some View {
        box(x: 0, y: 0, w: w, h: h, radius: 8, fill: menuFill).shadow(color: .black.opacity(0.3), radius: 7, y: 4)
    }

    /// Words too small to read.
    private func bar(x: CGFloat, y: CGFloat, w: CGFloat, _ fill: Color) -> some View {
        box(x: x, y: y, w: w, h: 4, radius: 2, fill: fill)
    }

    private func words(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: SwiftUI.Font.Weight = .regular,
                       opacity: Double = 0.8, width: CGFloat? = nil, color: Color? = nil) -> some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color ?? ink)
            .opacity(color == nil ? opacity : 1)
            .fixedSize()
            .frame(width: width)
            .offset(x: x, y: y)
    }

    private func icon(_ name: AlborIconName, x: CGFloat, y: CGFloat, size: CGFloat, filled: Bool = false, color: Color? = nil) -> some View {
        AlborIcon(name, size: size, filled: filled, animated: false)
            .foregroundStyle(color ?? ink.opacity(0.7))
            .offset(x: x, y: y)
    }

    /// The picture on a site: its hue, lit from above.
    private func hero(_ hue: Double) -> some ShapeStyle {
        .linearGradient(Gradient(colors: [oklch(dark ? 0.52 : 0.91, 0.06, hue - 8), oklch(dark ? 0.42 : 0.84, 0.065, hue + 12)]).colorSpace(.perceptual),
                       startPoint: .top, endPoint: .bottom)
    }

    /// The page's card: its toolbar, then the site. `pane`: one of a split, with the six dots first and
    /// Close last. `opener`: the button that brings the sidebar back, after the window's own.
    /// `tools`: the field's Split, there under the pointer; `split` lights it. `bare`: no toolbar, or a part of one as it comes.
    private func card(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, hue: Double, pane: Double = 0, grip: Double = 0,
                      opener: Double = 0, openerLit: Double = 0, tools: Double = 0, split: Double = 0, pressed: Double = 0,
                      plain: Bool = false, bare: Double = 0, lines: Int = 5) -> some View {
        let width = max(0, w), bar0: CGFloat = 17 * (1 - bare), picture = max(0, (h - bar0 - 18) * 0.46)
        let shift = 7 * pane + (showsToggle ? 45 : 30) * opener
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(pageFill)
            if bare < 1 {
                Rectangle().fill(ink.opacity(0.05)).frame(width: width, height: bar0)
                box(x: 3, y: 2, w: 12, h: 13, radius: 4, fill: ink.opacity(0.16 * grip))
                ForEach(0..<6) { i in
                    Circle().fill(ink.opacity(0.55 + 0.4 * grip)).frame(width: 2, height: 2)
                        .offset(x: 6 + CGFloat(i % 2) * 3.6, y: 4 + CGFloat(i / 2) * 3.6)
                }
                .opacity(pane)
                button(x: 34, y: 1.5, w: 14, h: 14, lit: openerLit * opener, pressed: opener > 0 ? pressed : 0)
                icon(.sidebarOpen, x: 36.5, y: 4, size: 9).opacity(showsToggle ? max(0, opener * 2 - 1) : 0)
                bar(x: 9 + shift, y: 6.5, w: min(56, max(0, width - 30 - shift)), ink.opacity(0.28))
                button(x: width - 18.5, y: 1.5, w: 14, h: 14, lit: split, pressed: tools > 0 ? pressed : 0)
                icon(.split, x: width - 15.5, y: 4.5, size: 8).opacity(tools)
                icon(.close, x: width - 14, y: 4.5, size: 8).opacity(pane)
            }
            if !plain {
                box(x: 9, y: bar0 + 9, w: width - 18, h: picture, radius: 5, fill: hero(hue))
                ForEach(0..<lines, id: \.self) { i in
                    bar(x: 9, y: bar0 + 18 + picture + CGFloat(i) * 11, w: (width - 18) * [0.6, 0.94, 0.86, 0.9, 0.5][i],
                        i == 0 ? ink.opacity(0.3) : ink.opacity(0.13))
                }
            }
        }
        .frame(width: width, height: max(0, h), alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        // So a shadow falls from the sheet, not from each thing drawn on it.
        .compositingGroup()
        .offset(x: x, y: y)
    }

    private let favY: CGFloat = 20
    private func tabY(_ i: Double) -> CGFloat { 82 + CGFloat(i) * 20 }

    /// The window's own buttons, quiet as Albor draws them.
    private var lights: some View {
        ForEach(0..<3) { i in box(x: 11 + CGFloat(i) * 9, y: 9, w: 6, h: 6, radius: 3, fill: ink.opacity(0.22)) }
    }

    /// Everything in the sidebar but what a scene moves itself.
    private func sidebar(tabs: [Double], selected: Int? = nil, name: String = "Home", ghosts: Double = 1, wells: Double = 0,
                         spaces: Int = 1, current: Double = 0, footer: Bool = true, tray: Bool = true, plus: Double = 0, plusPressed: Double = 0) -> some View {
        ZStack(alignment: .topLeading) {
            if tray {
                lights
            }
            ForEach(0..<3) { i in
                box(x: 7 + CGFloat(i) * 26, y: favY, w: 24, h: 19, radius: 7, fill: ink.opacity(0.09 + 0.12 * wells))
            }
            .opacity(ghosts)
            if kind == .favourites { words(wells > 0.5 ? "Drop to add a favourite" : "Drag tabs here for favourites", x: 7, y: 40.5, size: 5.2, opacity: 0.5 * ghosts, width: 76) }
            box(x: 9, y: 51, w: 9, h: 9, radius: 3, fill: ink.opacity(0.55))
            words(name, x: 22, y: 50.5, size: 8, weight: .semibold)
            icon(.plus, x: 9.5, y: 67.5, size: 8, color: ink.opacity(0.4))
            words("New Tab", x: 22, y: 66.5, size: 8, opacity: 0.45)
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, hue in
                row(Double(i), hue: hue, fill: selected == i ? raisedFill : nil)
            }
            button(x: 70, y: 165, w: 15, h: 15, lit: plus, pressed: plusPressed)
            if footer, showsFooter { foot(spaces: spaces, current: current) }
        }
    }

    /// The spaces' icons, and + where a space is made. `current` glides from one icon to the next.
    private func foot(spaces: Int, current: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<spaces, id: \.self) { i in
                box(x: 45 - CGFloat(spaces) * 6 + CGFloat(i) * 13, y: 168, w: 9, h: 9, radius: 3,
                    fill: ink.opacity(0.25 + 0.5 * max(0, 1 - abs(Double(i) - current))))
            }
            if kind == .spaceMake { icon(.plus, x: 73, y: 168, size: 9, color: ink.opacity(0.5)) }
        }
    }

    private func row(_ i: Double, hue: Double, fill: Color? = nil) -> some View { tab(x: 7, y: tabY(i), hue: hue, fill: fill) }

    /// A sidebar tab: its icon and its name, bare unless it is chosen.
    private func tab(x: CGFloat, y: CGFloat, hue: Double, fill: Color? = nil) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(fill ?? .clear)
            box(x: 6, y: 4.5, w: 10, h: 10, radius: 3.5, fill: oklch(0.66, 0.13, hue))
            bar(x: 21, y: 7.5, w: 34, ink.opacity(dark ? 0.45 : 0.4))
        }
        .frame(width: 76, height: 19, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .offset(x: x, y: y)
    }

    /// A split is one row, shared by its pages.
    private func splitRow(_ hues: [Double]) -> some View {
        let each = 76 / CGFloat(hues.count)
        return ZStack(alignment: .topLeading) {
            box(x: 7, y: tabY(0), w: 76, h: 19, radius: 7, fill: raisedFill)
            ForEach(Array(hues.enumerated()), id: \.offset) { i, hue in
                let x = 7 + each * CGFloat(i)
                box(x: x + 5, y: tabY(0) + 4.5, w: 10, h: 10, radius: 3.5, fill: oklch(0.66, 0.13, hue))
                if hues.count < 3 { bar(x: x + 18, y: tabY(0) + 7.5, w: each - 23, ink.opacity(0.42)) }
                if i > 0 { box(x: x, y: tabY(0) + 5, w: 0.75, h: 9, radius: 0, fill: ink.opacity(0.18)) }
            }
        }
    }

    /// A hand doesn't go in straight lines: a long way rises a little in the middle.
    private func lift(_ stops: [(Double, CGFloat, CGFloat)]) -> CGFloat {
        guard let next = stops.firstIndex(where: { $0.0 >= t }), next > 0 else { return 0 }
        let a = stops[next - 1], b = stops[next], way = hypot(b.1 - a.1, b.2 - a.2)
        return sin(ease((t - a.0) / max(b.0 - a.0, 0.001)) * .pi) * min(way * 0.09, 9)
    }

    /// The pointer, from place to place; its tip is on each. `presses`: when it clicks, or holds from one
    /// moment to another.
    private func hand(_ stops: [(Double, CGFloat, CGFloat)], x: CGFloat = 0, y: CGFloat = 0, presses: [(Double, Double)] = []) -> some View {
        let down = presses.map { spell($0.0 - 0.02, $0.0, $0.1, $0.1 + 0.03) }.max() ?? 0
        let atX = stops.isEmpty ? x : CGFloat(keyframes(t, stops.map { ($0.0, Double($0.1)) }))
        let atY = stops.isEmpty ? y : CGFloat(keyframes(t, stops.map { ($0.0, Double($0.2)) })) - lift(stops)
        return ZStack {
            AlborPointerShape().fill(grey(28))
            AlborPointerShape().stroke(.white, style: StrokeStyle(lineWidth: 1.5 * 18 / 22, lineJoin: .round))
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
        .frame(width: 18, height: 18)
        .scaleEffect(1 - 0.16 * down, anchor: .topLeading)
        .offset(x: atX - 3, y: atY - 3)
    }
}
