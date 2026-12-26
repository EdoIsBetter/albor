// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCoachGuide.swift
//  Albor
//
//  What a tutorial card talks about, found in the real window (owner, 26 Dec 2026: "show where to place
//  the cursor", "the guides don't overlap with what it's talking about"): a labelled arrow goes to each
//  button or field in turn, and the card stands clear of them.
//

import SwiftUI
import AppKit
import NookDesign
import NookWeb

// MARK: - Spots

/// A real button, field or panel a card can point at. An AppKit view, since the sidebar's rows and the
/// notes stand in hosting views of their own, which SwiftUI's anchors don't cross.
enum AlborSpot {
    @MainActor static let views = NSHashTable<AlborSpotView>.weakObjects()

    /// The panel's question field, which stands in a module of its own (AlborFieldMark there).
    @MainActor static weak var askBox: NSView?
    @MainActor static func findAskBox(in window: NSWindow) -> NSView? {
        if let askBox, askBox.window === window { return askBox }
        var next = window.contentView.map { [$0] } ?? []
        while let view = next.popLast() {
            if view.identifier?.rawValue == "albor.ask-box" { askBox = view; return view }
            next += view.subviews
        }
        return nil
    }

    static func tab(_ id: UUID) -> String { "tab:" + id.uuidString }
}

final class AlborSpotView: NSView {
    var key = ""
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// Not in something faded out: much of the window is always there, waiting.
    var isSeen: Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        return sequence(first: self as NSView, next: \.superview).allSatisfy { $0.alphaValue > 0.05 && ($0.layer?.opacity ?? 1) > 0.05 }
    }
}

private struct AlborSpotMarker: NSViewRepresentable {
    let key: String
    func makeNSView(context: Context) -> AlborSpotView {
        let view = AlborSpotView()
        view.key = key
        view.setAccessibilityElement(false)
        AlborSpot.views.add(view)
        return view
    }
    func updateNSView(_ view: AlborSpotView, context: Context) { view.key = key }
}

extension View {
    func alborSpot(_ key: String) -> some View { background { AlborSpotMarker(key: key).allowsHitTesting(false) } }

    /// A tab's row, marked only while a card points at tabs.
    func alborTabSpot(_ id: UUID) -> some View {
        background {
            if AlborCoach.shared.card?.kind.pointsAtTabs == true { AlborSpotMarker(key: AlborSpot.tab(id)).allowsHitTesting(false) }
        }
    }
}

// MARK: - What each card points at

/// One place the arrow goes: which step it belongs to, what its label says, and where it is dragged from.
struct AlborGuideStop: Equatable {
    let step: Int
    let word: String
    let place: CGRect
    var from: CGRect?
    /// Where on the place the arrow's tip rests.
    var at = UnitPoint(x: 0.5, y: 0.6)
    /// The bar to type in, or the place to drop on: a light runs once round its edge.
    var edge: AlborGuideEdge?

    var tip: CGPoint { CGPoint(x: place.minX + place.width * at.x, y: place.minY + place.height * at.y) }
    var start: CGPoint? { from.map { CGPoint(x: $0.minX + $0.width * 0.4, y: $0.midY + 2) } }
}

struct AlborGuideEdge: Equatable {
    let rect: CGRect
    let radius: CGFloat
}

extension AlborCoachKind {
    var pointsAtTabs: Bool { self == .splitTip || self == .favouritesTip || self == .tabCardTip }

    /// The panels and lists the card must leave in sight.
    fileprivate var subjects: [String] {
        switch self {
        case .ai: ["ai"]
        case .notes, .lecture, .call: ["notes"]
        case .peek: ["peek"]
        case .splitTip, .favouritesTip, .spaceTip, .spaces, .tabCardTip, .wideTip: ["sidebar"]
        case .split, .pillTip, .ramble: []
        }
    }

    @MainActor fileprivate func stops(_ spots: [String: CGRect], selected: UUID?, sidebarLeading: Bool) -> [AlborGuideStop] {
        let sidebar = spots["sidebar"]
        // The rows of the other spaces wait beside this one, clipped: only what is inside the sidebar shows.
        let rows = spots.filter { key, rect in key.hasPrefix("tab:") && sidebar?.contains(CGPoint(x: rect.midX, y: rect.midY)) == true }
        let own = selected.flatMap { rows[AlborSpot.tab($0)] }
        let other = rows.filter { $0.key != selected.map(AlborSpot.tab) }.values
            .min { abs($0.midY - (own?.midY ?? 0)) < abs($1.midY - (own?.midY ?? 0)) }
        let field = spots["address-field"].map { AlborGuideEdge(rect: $0, radius: TopBarMetrics.buttonRadius) }
        func stop(_ step: Int, _ word: String, _ key: String, at: UnitPoint = UnitPoint(x: 0.5, y: 0.6)) -> AlborGuideStop? {
            spots[key].map { AlborGuideStop(step: step, word: word, place: $0, at: at, edge: key == "address" ? field : nil) }
        }
        let list: [AlborGuideStop?]
        switch self {
        case .splitTip:
            let half = spots["page"].map { CGRect(x: $0.midX + $0.width * 0.2, y: $0.midY - 40, width: 80, height: 80) }
            // The half of the page the tab will take.
            let room = spots["page"].map { AlborGuideEdge(rect: CGRect(x: $0.midX, y: $0.minY, width: $0.width / 2, height: $0.height).insetBy(dx: 1, dy: 1), radius: NookDesign.Radius.card) }
            list = [other.flatMap { row in half.map { AlborGuideStop(step: 0, word: "Drop it here", place: $0, from: row, edge: room) } },
                    stop(1, "Point here for Split", "address", at: UnitPoint(x: 0.75, y: 0.6))]
        case .favouritesTip:
            list = [(own ?? other).flatMap { row in spots["favourites"].map {
                // Three empty tiles over a line of words, or one alone in a narrow sidebar: the first.
                let tiles: CGFloat = $0.height > NookDesign.Size.favoriteTile + 8 ? 3 : 1
                let tile = CGRect(x: $0.minX, y: $0.minY, width: ($0.width - (tiles - 1) * NookDesign.Spacing.favoriteGap) / tiles, height: NookDesign.Size.favoriteTile)
                return AlborGuideStop(step: 0, word: "Drop it here", place: $0, from: row, at: UnitPoint(x: 0.2, y: 0.4),
                                      edge: AlborGuideEdge(rect: tile, radius: NookDesign.Radius.control)) } }]
        case .spaceTip: list = [stop(0, "Press +", "new-space")]
        case .pillTip:
            list = [spots["chip"].map { AlborGuideStop(step: 0, word: "Rest here", place: CGRect(x: $0.maxX - 6, y: $0.midY - 24, width: 6, height: 48), at: .center) }]
        case .tabCardTip: list = [(other ?? own).map { AlborGuideStop(step: 0, word: "Rest here", place: $0, at: UnitPoint(x: 0.35, y: 0.6)) }]
        case .wideTip: list = [stop(0, "Or press here", "sidebar-button"), stop(1, "Or press here", "sidebar-button")]
        case .split: list = [stop(0, "Drag", "grip"), stop(1, "Press to rename", "split-name"), stop(2, "Add a page", "split-add")]
        case .spaces:
            // A swipe has no button: across the tabs, the way two fingers go.
            let swipe = sidebar.map { side in
                AlborGuideStop(step: 0, word: "Swipe", place: CGRect(x: side.minX + side.width * 0.15, y: side.midY, width: 24, height: 24),
                               from: CGRect(x: side.minX + side.width * 0.7, y: side.midY, width: 24, height: 24))
            }
            list = [swipe, stop(1, "Or press a dot", "space-row")]
        case .notes:
            list = [spots["notes"].map { AlborGuideStop(step: 0, word: "Type here", place: CGRect(x: $0.minX + 20, y: $0.minY + 64, width: 120, height: 24), at: UnitPoint(x: 1.1, y: 0.5)) },
                    stop(1, "Attach is in here", "notes-menu")]
        case .ramble: list = [stop(0, "Click here", "address", at: UnitPoint(x: 0.75, y: 0.6)), stop(1, "Or press the mic", "mic")]
        case .peek: list = [stop(0, "Close", "peek-close"), stop(0, "Give it a tab", "peek-tab")]
        case .ai:
            list = [spots["ai-box"].map {
                AlborGuideStop(step: 0, word: "Ask here", place: $0, at: UnitPoint(x: 0.35, y: 0.3), edge: AlborGuideEdge(rect: $0, radius: AlborSpot.askBox?.layer?.cornerRadius ?? 20))
            }]
        case .lecture, .call:
            list = [spots["notes"].map { AlborGuideStop(step: 1, word: "Add your own lines", place: CGRect(x: $0.minX + 20, y: $0.minY + 64, width: 120, height: 24), at: UnitPoint(x: 1.1, y: 0.5)) },
                    stop(2, "Stop", "lecture-stop")]
        }
        return list.compactMap { $0 }
    }
}

// MARK: - Placing the card

enum AlborCoachPlacing {
    /// Where the card goes: `wanted`, or the nearest place that covers none of what it talks about. In a
    /// window too small for that, the place that covers the least, the buttons counting far more than the panels.
    static func origin(card: CGSize, in window: CGSize, wanted: CGPoint, spots: [CGRect], subjects: [CGRect]) -> CGPoint {
        let margin: CGFloat = 8, step: CGFloat = 12
        let maxX = max(window.width - card.width - margin, margin), maxY = max(window.height - card.height - margin, margin)
        let wanted = CGPoint(x: min(max(wanted.x, margin), maxX), y: min(max(wanted.y, margin), maxY))
        func cost(_ point: CGPoint) -> CGFloat {
            let rect = CGRect(origin: point, size: card)
            func covered(_ others: [CGRect], gap: CGFloat) -> CGFloat {
                others.reduce(0) { sum, other in
                    let both = rect.intersection(other.insetBy(dx: -gap, dy: -gap))
                    return sum + (both.isNull ? 0 : both.width * both.height)
                }
            }
            return covered(spots, gap: 12) * 20_000 + covered(subjects, gap: 12) * 1_000 + hypot(point.x - wanted.x, point.y - wanted.y)
        }
        var best = (point: wanted, cost: cost(wanted))
        for x in Array(stride(from: margin, to: maxX, by: step)) + [maxX] {
            for y in Array(stride(from: margin, to: maxY, by: step)) + [maxY] {
                let point = CGPoint(x: x, y: y), price = cost(point)
                if price < best.cost { best = (point, price) }
            }
        }
        return best.point
    }
}

// MARK: - The card and its arrow

struct AlborCoachStage: View {
    let kind: AlborCoachKind
    let window: CGSize
    /// Where the card would stand with nothing in its way.
    let alignment: Alignment
    let insets: EdgeInsets

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @State private var spots: [String: CGRect] = [:]
    @State private var size = CGSize.zero
    @State private var origin: CGPoint?
    @State private var ready = false
    @State private var stop = 0
    /// Where the arrow set off from, and how far it has come: 0 there, 1 at its stop.
    @State private var from = CGPoint.zero
    @State private var way = 1.0
    @State private var out = false
    /// The label is folded into the arrow while it travels.
    @State private var says = false
    @State private var down = false
    /// The light under a press: 0 as it lands, 1 once it has spread and gone.
    @State private var light = 1.0
    /// The light round a bar's edge: 0 as the arrow presses, 1 when it is back and gone.
    @State private var lap = 1.0
    /// The same light round the card itself, once it is over.
    @State private var farewell = 0.0
    /// A tab is in hand.
    @State private var carries = false
    /// The person's own pointer is there: the arrow makes way.
    @State private var makesWay = false

    private var coach: AlborCoach { .shared }
    private var still: Bool { NookDesign.Motion.isReduced }
    private var stops: [AlborGuideStop] {
        kind.stops(spots, selected: windowState.selectedItemID, sidebarLeading: nookSettings.sidebarPosition == .left)
    }

    var body: some View {
        let stops = stops
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            // Under the card: the light never lies on what is read.
            if stops.indices.contains(stop), !coach.ended {
                ZStack(alignment: .topLeading) {
                    glow(stops[stop])
                    if let edge = stops[stop].edge { AlborEdgeLight(edge: edge, start: stops[stop].tip, lap: lap) }
                }
                    .opacity(out && !makesWay ? 1 : 0)
                    .animation(NookDesign.Motion.standard, value: makesWay)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            AlborCoachCard(kind: kind)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0; place() }
                .offset(x: origin?.x ?? 0, y: origin?.y ?? 0)
                .opacity(ready ? 1 : 0)
                .allowsHitTesting(ready && !coach.ended)   // over: the page under it is free again
            if let origin, size != .zero {
                AlborEdgeLight(edge: AlborGuideEdge(rect: CGRect(origin: origin, size: size), radius: NookDesign.Radius.page),
                               start: CGPoint(x: origin.x + 56, y: origin.y + size.height), lap: farewell)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if stops.indices.contains(stop), !coach.ended {
                arrow(stops[stop]).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .task(id: kind) { await look() }
        .task(id: "\(ready) \(stops.count) \(coach.done) \(coach.ended)") { if ready, !coach.ended { await tour() } }
        .onChange(of: coach.ended) { _, ended in
            if !ended { farewell = 0 } else if !still { withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: AlborCoach.ending - 0.35).delay(0.1)) { farewell = 1 } }
        }
        .onChange(of: window) { read(); place() }
        .onDisappear { coach.pointing = nil }
    }

    private func arrow(_ stop: AlborGuideStop) -> some View {
        let tip = stop.tip, label = labelRect(stop, at: tip)
        return ZStack(alignment: .topLeading) {
            // The press: a little more of the same light, spreading.
            AlborDawnLight(size: CGSize(width: 96, height: 96), strength: 0.8, still: true)
                .scaleEffect(0.4 + 0.8 * light)
                .opacity(1 - light)
                .offset(x: tip.x - 48, y: tip.y - 48)
            ZStack(alignment: .topLeading) {
                // The tab in hand: it lifts out of its row and settles as it is let go.
                NookDesign.Radius.shape(NookDesign.Radius.md)
                    .fill(.linearGradient(Gradient(colors: AlborAILight.dawn.label).colorSpace(.perceptual), startPoint: UnitPoint(x: -0.3, y: -1), endPoint: UnitPoint(x: 1.4, y: 2)))
                    .frame(width: 104, height: 30)
                    .shadow(color: .black.opacity(0.3), radius: carries ? 12 : 2, y: carries ? 6 : 1)
                    .scaleEffect(carries ? 1 : 0.86)
                    .rotationEffect(.degrees(carries ? -2 : 0))
                    .opacity(carries ? 0.75 : 0)
                    .offset(x: -44, y: -15)
                AlborGuideMark(word: stop.word, label: label.offsetBy(dx: -tip.x, dy: -tip.y), says: says, down: down,
                               turned: CGSize(width: tip.x + 24 > window.width ? -1 : 1, height: tip.y + 26 > window.height ? -1 : 1))
            }
            .modifier(AlborArc(from: from, to: tip, way: way))
        }
        .opacity(out && !makesWay ? 1 : 0)
        .animation(NookDesign.Motion.standard, value: makesWay)
    }

    /// As round a field or a wide button; the AI's own cursor wears it too.
    static let glowSize = CGSize(width: 270, height: 136)

    /// The place itself is lit (owner, 26 Dec 2026: "a refined attention grabbing gradient … where your cursor
    /// should go"): the pill's edge by a tall light rising out of it, a button or field by a soft one around it.
    @ViewBuilder private func glow(_ stop: AlborGuideStop) -> some View {
        if kind == .pillTip {
            let size = CGSize(width: 132, height: 380)
            AlborDawnLight(size: size, heart: 1, still: still)
                .offset(x: stop.place.maxX - size.width, y: stop.place.midY - size.height / 2)
        } else {
            // Around what it points at, never so strong that a word under it is hard to read.
            let size = CGSize(width: min(stop.place.width, 180) + 90, height: min(stop.place.height, 60) + 76)
            AlborDawnLight(size: size, strength: 0.42, still: still)
                .opacity(says ? 1 : 0)
                .offset(x: stop.tip.x - size.width / 2, y: stop.tip.y - size.height / 2)
        }
    }

    // MARK: Finding the places

    /// Often while things slide in, then now and then: a row, a panel or a pane can move under the card.
    private func look() async {
        read()
        try? await Task.sleep(for: .milliseconds(380))   // a panel that is opening gets there first
        guard !Task.isCancelled else { return }
        read(); place()
        withAnimation(still ? nil : NookDesign.Motion.standard) { ready = true }
        var turns = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(turns < 12 ? 120 : 300))
            turns += 1
            read()
        }
    }

    private func read() {
        guard let layer = AlborSpot.views.allObjects.first(where: { $0.key == "window" && $0.window != nil && $0.window === windowState.window }) else { return }
        var found: [String: CGRect] = [:]
        let bounds = CGRect(origin: .zero, size: layer.bounds.size), sidebar = AlborSpot.views.allObjects
            .first { $0.key == "sidebar" && $0.window === layer.window }.map { layer.convert($0.bounds, from: $0) }
        for view in AlborSpot.views.allObjects where view !== layer && view.window === layer.window && view.isSeen {
            let rect = layer.convert(view.bounds, from: view)
            guard rect.width > 1, rect.height > 1, bounds.contains(CGPoint(x: rect.midX, y: rect.midY)) else { continue }
            // Another space's favourites wait beside this one's.
            if view.key == "favourites", let sidebar, !sidebar.contains(CGPoint(x: rect.midX, y: rect.midY)) { continue }
            // Only a mic in an open panel: the address field's and the palette's are there, unseen, all the time.
            if view.key == "mic", !AlborSpot.views.allObjects.contains(where: {
                ($0.key == "notes" || $0.key == "ai") && $0.window === layer.window && layer.convert($0.bounds, from: $0).contains(CGPoint(x: rect.midX, y: rect.midY))
            }) { continue }
            // Two panes, two grips: the first.
            if let there = found[view.key], there.minX <= rect.minX { continue }
            // The field runs across the toolbar; its words are at the start.
            if view.key == "address" { found["address-field"] = rect }
            found[view.key] = (view.key == "address" ? CGRect(x: rect.minX, y: rect.minY, width: min(rect.width, 150), height: rect.height) : rect).integral
        }
        if kind == .ai, let window = layer.window, let box = AlborSpot.findAskBox(in: window) {
            let rect = layer.convert(box.bounds, from: box)
            if rect.width > 1, bounds.contains(CGPoint(x: rect.midX, y: rect.midY)) { found["ai-box"] = rect }
        }
        if found != spots {
            withAnimation(ready && !still ? NookDesign.Motion.standard : nil) { spots = found; place() }
        }
        if let pointer = layer.window?.mouseLocationOutsideOfEventStream, stops.indices.contains(stop) {
            let mine = layer.convert(pointer, from: nil), tip = stops[stop].tip
            makesWay = layer.window?.isKeyWindow == true && hypot(mine.x - tip.x, mine.y - tip.y) < 44
        }
    }

    private func place() {
        guard size != .zero else { return }
        let x: CGFloat = switch alignment.horizontal {
        case .leading: insets.leading
        case .trailing: window.width - insets.trailing - size.width
        default: (insets.leading + window.width - insets.trailing - size.width) / 2
        }
        let y: CGFloat = switch alignment.vertical {
        case .top: insets.top
        case .bottom: window.height - insets.bottom - size.height
        default: (insets.top + window.height - insets.bottom - size.height) / 2
        }
        let next = AlborCoachPlacing.origin(card: size, in: window, wanted: CGPoint(x: x, y: y), spots: stops.flatMap(kept), subjects: subjects)
        if next != origin { origin = next }
    }

    /// The place, and the arrow with its label.
    private func kept(_ stop: AlborGuideStop) -> [CGRect] {
        [stop.place, labelRect(stop, at: stop.tip).union(CGRect(x: stop.tip.x, y: stop.tip.y, width: 20, height: 20))] + (stop.from.map { [$0] } ?? [])
    }

    /// Below and right of the arrow; on its other side by the window's right edge, and over it by the foot.
    private func labelRect(_ stop: AlborGuideStop, at point: CGPoint) -> CGRect {
        let wide = AlborGuideMark.width(stop.word)
        return CGRect(x: point.x + 17 + wide > window.width - 8 ? point.x - wide - 2 : point.x + 17,
                      y: point.y + 18 + AlborGuideMark.height > window.height - 8 ? point.y - AlborGuideMark.height - 6 : point.y + 18,
                      width: wide, height: AlborGuideMark.height)
    }

    private var subjects: [CGRect] {
        var list = kind.subjects.compactMap { spots[$0] }
        if let stop = stops.first {
            let left = nookSettings.sidebarPosition == .left
            // Where the tab's own card, and the pill, come out.
            if kind == .tabCardTip { list.append(CGRect(x: left ? stop.place.maxX : stop.place.minX - 320, y: stop.place.minY - 16, width: 320, height: 320)) }
            if kind == .pillTip { list.append(CGRect(x: stop.place.maxX - 60, y: stop.place.midY - 120, width: 60, height: 240)) }
        }
        return list
    }

    // MARK: Going round

    /// Three times round, then it rests at the first place.
    private func tour() async {
        // The card first, then the arrow: one thing at a time.
        if !out { try? await Task.sleep(for: .milliseconds(350)) }
        guard !Task.isCancelled else { return }
        let count = stops.count
        guard count > 0 else { coach.pointing = nil; return }
        // What is tried goes step by step; the rest go round.
        let own = kind.isTried ? stops.firstIndex { $0.step == coach.done }.map { [$0] } ?? [] : Array(0..<count)
        guard !own.isEmpty else { withAnimation(NookDesign.Motion.standard) { out = false }; coach.pointing = nil; return }
        for index in Array(repeating: own, count: 3).flatMap({ $0 }) + [own[0]] {
            guard !Task.isCancelled, stops.indices.contains(index) else { return }
            await go(to: index)
            try? await Task.sleep(for: .seconds(2.2))
        }
    }

    private func go(to index: Int) async {
        let next = stops[index]
        func wait(_ milliseconds: Int) async -> Bool {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            return !Task.isCancelled
        }
        coach.pointing = next.step
        var ready = Transaction(); ready.disablesAnimations = true
        withTransaction(ready) { lap = next.edge == nil || still ? 1 : 0 }
        guard !still else {   // no travelling: it fades from place to place
            withAnimation(.easeOut(duration: 0.15)) { out = false }
            guard await wait(160) else { return }
            stop = index; way = 1; says = true
            withAnimation(.easeOut(duration: 0.2)) { out = true }
            return
        }
        let there = out && stops.indices.contains(stop) ? stops[stop].tip : nil
        if says { withAnimation(.smooth(duration: 0.16)) { says = false }; guard await wait(130) else { return } }
        if let start = next.start {
            // To the tab, take it up, carry it over, let go.
            from = there ?? CGPoint(x: start.x + 46, y: start.y + 38)
            var hold = Transaction(); hold.disablesAnimations = true
            withTransaction(hold) { stop = index; way = 0 }
            from = start
            if !out { withAnimation(.smooth(duration: 0.25)) { out = true }; guard await wait(320) else { return } }
            withAnimation(.smooth(duration: 0.14)) { down = true }
            withAnimation(.spring(duration: 0.35, bounce: 0.2)) { carries = kind != .spaces }
            guard await wait(260) else { return }
            withAnimation(.smooth(duration: 0.95)) { way = 1 }
            guard await wait(900) else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.25)) { carries = false; down = false }
        } else {
            let tip = next.tip
            var hold = Transaction(); hold.disablesAnimations = true
            withTransaction(hold) { from = there ?? CGPoint(x: tip.x + 46, y: tip.y + 38); stop = index; way = 0; carries = false; down = false }
            // Further takes a little longer, never much.
            let time = min(0.45 + hypot(from.x - tip.x, from.y - tip.y) / 1600, 0.9)
            withAnimation(.smooth(duration: 0.25)) { out = true }
            withAnimation(.smooth(duration: time)) { way = 1 }
            guard await wait(Int(time * 1000)) else { return }
            withAnimation(.smooth(duration: 0.1)) { down = true }
            guard await wait(110) else { return }
            withAnimation(.spring(duration: 0.35, bounce: 0.35)) { down = false }
        }
        light = 0
        withAnimation(.easeOut(duration: 0.9)) { light = 1 }
        if let edge = next.edge { withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: AlborEdgeLight.time(edge))) { lap = 1 } }
        withAnimation(.spring(duration: 0.38, bounce: 0.18)) { says = true }
    }
}

/// A thin line of the dawn that leaves the arrow's tip, runs once round the bar's edge with its tail fading
/// behind it, and is drawn in again where it began (owner, 26 Dec 2026: "on a search/typing bar … a line that
/// fades on the back and follows the edge"). A ribbon stuck to the edge, rising like a ramp from nothing
/// at its tail and closing to a point at its head ("tapered ends … more like a ramp"); the light falls from it into
/// the bar, more than out of it ("more glow within the container"). One lap a visit, so it never becomes a border.
private struct AlborEdgeLight: View, Animatable {
    let edge: AlborGuideEdge
    let start: CGPoint
    var lap: Double
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double { get { lap } set { lap = newValue } }

    private static func length(_ edge: AlborGuideEdge) -> CGFloat {
        2 * (edge.rect.width + edge.rect.height) - (8 - 2 * .pi) * min(edge.radius, edge.rect.height / 2)
    }
    /// A longer way takes longer, but it never dawdles.
    static func time(_ edge: AlborGuideEdge) -> Double { min(max(Double(length(edge)) / 420, 1.8), 2.6) }

    /// Room for the bloom.
    private static let room: CGFloat = 16
    private static let strands = 36

    var body: some View {
        let rect = edge.rect, dark = scheme == .dark
        // How far the light reaches in: over most of a bar, along the rim of anything larger.
        let deep = min(rect.height * 0.55, 34), bar = rect.height < 80
        let way = way
        ZStack {
            ZStack {
                // The whole bar warms a little as the light goes round, and settles with it.
                LinearGradient(colors: AlborAILight.dawn.glow(scheme), startPoint: .leading, endPoint: .trailing)
                    .opacity((bar ? 0.13 : 0.03) * sin(.pi * min(max(lap, 0), 1)))
                line(way, tail: 1.5, inside: true) { deep * (0.7 + 0.9 * $0) }.blur(radius: deep * 0.5).opacity(dark ? 0.55 : 0.5)
                line(way, tail: 0.7, inside: true) { 2 + deep * 0.3 * $0 }.blur(radius: deep * 0.16).opacity(dark ? 0.4 : 0.45)
            }
            .mask { shape }
            line(way, tail: 0.8) { 1 + 3 * $0 }.blur(radius: 4).opacity(dark ? 0.4 : 0.3)
            line(way, tail: 1, ribbon: true) { _ in 2 * Self.thick + 2 }.mask { shape }
        }
        .frame(width: rect.width + 2 * Self.room, height: rect.height + 2 * Self.room)
        .offset(x: rect.minX - Self.room, y: rect.minY - Self.room)
        .opacity(lap > 0 && lap < 1 ? 1 : 0)
    }

    /// The light's way so far, `width` across at each point from its tail (0) to its head (1).
    private func line(_ way: Path, tail long: Double, inside: Bool = false, ribbon: Bool = false, width: @escaping (Double) -> CGFloat) -> some View {
        Canvas { context, size in
            guard lap > 0, lap < 1 else { return }
            let tail = min(0.75, 700 / Self.length(edge))
            // The head gets home first; the tail follows it in.
            let head = min(lap * (1 + tail), 1), end = max(lap * (1 + tail) - tail * long, 0)
            guard head - end > 0.001 else { return }
            // The light inside goes out softly as the line comes home, or its last round end would show.
            let home = 1 - max(0, (lap - 0.8) / 0.2)
            if ribbon { context.clip(to: Self.ramp(on: way, from: end, to: head, full: tail, long: Self.length(edge), middle: CGPoint(x: size.width / 2, y: size.height / 2))) }
            // One stroke over another, each starting a little nearer the head: no seams, and an even fade.
            for strand in 0..<Self.strands {
                let near = Double(strand) / Double(Self.strands)
                let piece = way.trimmedPath(from: end + (head - end) * near, to: head)
                context.stroke(piece, with: .color(color(near).opacity((ribbon ? 0.03 + 0.2 * near : 0.01 + 0.17 * near * near) * (inside ? home * home : 1))),
                               style: StrokeStyle(lineWidth: width(near), lineCap: .round))
            }
        }
    }

    private static let thick: CGFloat = 2.25

    /// The ribbon's outline: its outer side a little past the edge, where the bar's own shape cuts it, its inner side the ramp.
    private static func ramp(on way: Path, from end: Double, to head: Double, full: Double, long whole: CGFloat, middle: CGPoint) -> Path {
        let count = 160
        let points = (0...count).map { way.trimmedPath(from: 0, to: max(end + (head - end) * Double($0) / Double(count), 0.0001)).currentPoint ?? .zero }
        // A short one, just setting off or nearly home, is thinner too.
        let grown = min(1, (head - end) / (full * 0.4))
        var outer: [CGPoint] = [], inner: [CGPoint] = []
        for i in 0...count {
            let a = points[max(i - 1, 0)], b = points[min(i + 1, count)], long = max(hypot(b.x - a.x, b.y - a.y), 0.001)
            var into = CGPoint(x: -(b.y - a.y) / long, y: (b.x - a.x) / long)
            if into.x * (middle.x - points[i].x) + into.y * (middle.y - points[i].y) < 0 { into = CGPoint(x: -into.x, y: -into.y) }
            let t = Double(i) / Double(count), close = min(1, (1 - t) * (head - end) * whole / 14)   // a short, clean point
            let high = thick * grown * pow(t, 1.1) * sqrt(close * (2 - close))
            outer.append(CGPoint(x: points[i].x - into.x, y: points[i].y - into.y))
            inner.append(CGPoint(x: points[i].x + into.x * high, y: points[i].y + into.y * high))
        }
        var path = Path()
        path.addLines(outer + inner.reversed())
        path.closeSubpath()
        return path
    }

    private var shape: Path {
        let rect = CGRect(x: Self.room, y: Self.room, width: edge.rect.width, height: edge.rect.height)
        return RoundedRectangle(cornerRadius: edge.radius, style: edge.radius * 2 >= rect.height ? .circular : .continuous).path(in: rect)
    }

    private func color(_ near: Double) -> Color {
        let dawn = AlborAILight.dawn.glow(scheme)
        return near < 0.5 ? dawn[2].mix(with: dawn[1], by: near * 2, in: .perceptual) : dawn[1].mix(with: dawn[0], by: near * 2 - 1, in: .perceptual)
    }

    /// The edge, beginning at the point nearest the arrow.
    private var way: Path {
        let shape = CGRect(x: Self.room, y: Self.room, width: edge.rect.width, height: edge.rect.height)
        let whole = self.shape
        let tip = CGPoint(x: start.x - edge.rect.minX + Self.room, y: start.y - edge.rect.minY + Self.room)
        // Only the long sides: straight up or down from the arrow.
        let up = abs(tip.y - shape.minY) < abs(tip.y - shape.maxY)
        let goal = CGPoint(x: min(max(tip.x, shape.minX + edge.radius), shape.maxX - edge.radius), y: up ? shape.minY : shape.maxY)
        let steps = 240
        let first = (1..<steps).min { a, b in
            func far(_ i: Int) -> CGFloat {
                let point = whole.trimmedPath(from: 0, to: CGFloat(i) / CGFloat(steps)).currentPoint ?? .zero
                return hypot(point.x - goal.x, point.y - goal.y)
            }
            return far(a) < far(b)
        } ?? 1
        let at = CGFloat(first) / CGFloat(steps)
        var way = whole.trimmedPath(from: at, to: 1)
        // The rest joined on without a break, or the line would show a seam where the shape begins.
        whole.trimmedPath(from: 0, to: at).forEach { part in
            switch part {
            case .move: break
            case .line(let to): way.addLine(to: to)
            case .quadCurve(let to, let control): way.addQuadCurve(to: to, control: control)
            case .curve(let to, let one, let two): way.addCurve(to: to, control1: one, control2: two)
            case .closeSubpath: break
            }
        }
        return way
    }
}

/// The dawn as light, not as stripes: three soft layers that overlap, cool and wide at the fringe, warm and
/// small at the heart, each falling off as light does. They drift past each other very slowly, and the welcome
/// screen's paper lies over them, so no step ever shows (owner, 26 Dec 2026: "refine the gradient, feels cheap").
struct AlborDawnLight: View {
    let size: CGSize
    var light = AlborAILight.dawn
    /// 0.5 in the middle; 1 when it rises out of the right edge.
    var heart: CGFloat = 0.5
    var strength = 1.0
    let still: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { time in
            let now = still ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            if colors.count == 4 {
                // A logo's mix, one colour running into the next, fading out as the dawn does.
                AlborLogoMesh(colors: colors, middle: CGSize(width: 0.2 + 0.04 * sin(now * 2 * .pi / 9), height: 0.05 * sin(now * 2 * .pi / 11 + 1)))
                    .mask {
                        RadialGradient(gradient: Self.falloff(.black, 1), center: .center, startRadius: 0, endRadius: size.height / 2)
                            .frame(width: size.height, height: size.height)
                            .scaleEffect(x: size.width / size.height)
                    }
                    .opacity(min(1, strength * 1.5))
            } else {
                layers(at: now)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay { Image(nsImage: AlborDawnBackdrop.paper).resizable(resizingMode: .tile).opacity(0.09).blendMode(.sourceAtop) }   // only where there is light
        .compositingGroup()
    }

    private func layers(at now: Double) -> some View {
        func drift(_ period: Double, _ phase: Double) -> CGFloat { CGFloat(sin(now * 2 * .pi / period + phase)) }
        return Canvas(rendersAsynchronously: true) { context, size in
            func layer(_ color: Color, w: CGFloat, h: CGFloat, y: CGFloat, alpha: Double) {
                let rect = CGRect(x: size.width * heart - w / 2, y: size.height / 2 + y - h / 2, width: w, height: h)
                context.drawLayer { inner in
                    inner.translateBy(x: rect.midX, y: rect.midY)
                    inner.scaleBy(x: w / h, y: 1)
                    inner.fill(Path(ellipseIn: CGRect(x: -h / 2, y: -h / 2, width: h, height: h)),
                               with: .radialGradient(Self.falloff(color, alpha), center: .zero, startRadius: 0, endRadius: h / 2))
                }
            }
            let reach = size.width * (heart == 1 ? 2 : 1), tall = size.height
            layer(colors[2], w: reach * (0.97 + 0.03 * drift(9, 0)), h: tall, y: 0, alpha: 0.5 * strength)
            layer(colors[1], w: reach * 0.66, h: tall * 0.72, y: tall * 0.06 * drift(11, 1), alpha: 0.62 * strength)
            layer(colors[0], w: reach * (0.33 + 0.03 * drift(7, 2)), h: tall * 0.46, y: -tall * 0.05 * drift(13, 0.5), alpha: 0.9 * strength)
        }
    }

    private var colors: [Color] { light.glow(scheme) }

    /// A bell curve in twelve steps, all the way to nothing.
    private static func falloff(_ color: Color, _ alpha: Double) -> Gradient {
        Gradient(stops: (0...12).map { i in
            let x = Double(i) / 12, bell = (exp(-4.2 * x * x) - exp(-4.2)) / (1 - exp(-4.2))
            return Gradient.Stop(color: color.opacity(alpha * bell), location: x)
        })
    }
}

/// Along a shallow curve, as a hand moves; it leans a little into the way.
private struct AlborArc: ViewModifier, Animatable {
    let from: CGPoint, to: CGPoint
    var way: Double
    var animatableData: AnimatablePair<Double, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(way, AnimatablePair(x, y)) }
        set { way = newValue.first; x = newValue.second.first; y = newValue.second.second }
    }
    /// The stop itself, followed when a panel or a row moves under it.
    private var x: CGFloat, y: CGFloat

    init(from: CGPoint, to: CGPoint, way: Double) {
        self.from = from; self.to = to; self.way = way
        x = to.x; y = to.y
    }

    func body(content: Content) -> some View {
        let dx = x - from.x, dy = y - from.y, long = hypot(dx, dy), bend = sin(way * .pi) * min(long * 0.12, 48)
        // Square to the way, on its upper side.
        let up: (CGFloat, CGFloat) = long < 1 ? (0, 0) : dx >= 0 ? (dy / long, -dx / long) : (-dy / long, dx / long)
        content
            .rotationEffect(.degrees(sin(way * .pi) * max(-6, min(6, dx / 60))), anchor: .topLeading)
            .offset(x: from.x + dx * way + up.0 * bend, y: from.y + dy * way + up.1 * bend)
    }
}

/// The AI cursor's arrow, white by night and dark grey by day, and its label in the welcome screen's dawn (owner, 26 Dec 2026: "a
/// gradient"): the space's own colour was too faint to find in a grey one.
struct AlborGuideMark: View {
    static let height: CGFloat = 24
    let word: String
    let label: CGRect
    var light = AlborAILight.dawn
    var says = true
    var down = false
    /// Mirrored by the window's edges, where the arrow itself would be cut off.
    var turned = CGSize(width: 1, height: 1)
    @Environment(\.colorScheme) private var scheme

    static func width(_ word: String) -> CGFloat {
        ceil((word as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 20
    }

    var body: some View {
        let fill = LinearGradient(colors: light.arrow(scheme), startPoint: UnitPoint(x: 0.05, y: 0), endPoint: UnitPoint(x: 0.75, y: 0.85))
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                AlborCursorArrow().fill(fill)
                AlborCursorArrow().stroke(fill, style: StrokeStyle(lineWidth: 2 * AlborCursorArrow.radius, lineJoin: .round))
            }
            .frame(width: 20, height: 20)
            .scaleEffect(down ? 1.02 : 1.2, anchor: .topLeading)
            .scaleEffect(turned, anchor: .topLeading)
            Text(word)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(light.ink)
                .lineLimit(1)
                .fixedSize()
                .frame(width: label.width, height: label.height)
                // Longer than the label: it shows a turn of the light, not every colour at once.
                .background {
                    Group {
                        if light.label.count == 4 {
                            AlborLogoMesh(colors: light.label)
                        } else {
                            Rectangle().fill(.linearGradient(Gradient(colors: light.label).colorSpace(.perceptual),   // no grey between two colours
                                                             startPoint: UnitPoint(x: -0.35, y: -1.2), endPoint: UnitPoint(x: 1.5, y: 2.4)))
                        }
                    }
                        .overlay(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0)], startPoint: .top, endPoint: .center))
                        .clipShape(Capsule())
                }
                // Out of the arrow, and back into it.
                .scaleEffect(says ? 1 : 0.4, anchor: UnitPoint(x: label.minX < 0 ? 1 : 0, y: label.minY < 0 ? 1 : 0))
                .opacity(says ? 1 : 0)
                .offset(x: label.minX, y: label.minY)
        }
        .frame(width: 20, height: 20, alignment: .topLeading)
        .compositingGroup()
        .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.22), radius: 5, y: 2)   // it lies over any page, light or dark
    }
}

/// Four colours as Gemini's logo has them: the second for the most part, the others coming in from above, below and
/// the left.
private struct AlborLogoMesh: View {
    let colors: [Color]
    var middle = CGSize.zero

    var body: some View {
        let (top, main, foot, side) = (colors[0], colors[1], colors[2], colors[3])
        MeshGradient(width: 3, height: 3,
                     points: [[0, 0], [0.45, 0], [1, 0],
                              [0, 0.5], [0.45 + Float(middle.width), 0.5 + Float(middle.height)], [1, 0.5],
                              [0, 1], [0.45, 1], [1, 1]],
                     colors: [top, top, main,
                              side, main, main,
                              foot, foot, main],
                     colorSpace: .perceptual)
    }
}
