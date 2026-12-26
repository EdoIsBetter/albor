// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSplitFlight.swift
//  Albor
//
//  A pane and its thumbnail are one thing that changes shape (owner, 23 Dec 2026, after Dia and
//  docs/albor/motion-apple.md): minimising, the card flows into its place in the row as a window does
//  into the Dock (AlborGenie.metal); opening, the other cards clear the way and it flows back out.
//  A thumbnail can be picked up too: the open panes part where it would go.
//
//  What moves is a picture of the page (`Flight`), over everything, drawn by AlborSplitStage. The page
//  itself and its toolbar wait under it (`covered`), so a live page is never squeezed on the way.
//

import AlborYabPanel
import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

@MainActor @Observable
final class AlborSplitFlight {
    /// In place in the split, in the row, or somewhere in between.
    enum Place: Equatable {
        case card, thumbnail
        case held(CGPoint)
    }

    /// The page, and its toolbar over it.
    struct Picture {
        var page: NSImage?
        var bar: NSImage?
        /// Only the thumbnail's own small picture is left, after a relaunch: the page's top, at its width.
        var isSmall = false
    }

    struct Flight: Identifiable {
        let id: UUID
        var place: Place
        /// Where its thumbnail is or will be, or the one in hand.
        var small: CGRect
        /// Where it was let go. It grows from there, straight: only the row draws a pane out thin.
        var hand: CGPoint?
        /// From the hand to the row: straight too, so its icon goes along with it.
        var isPutBack = false
        /// Not in the row before: it comes out of Add.
        var isNew = false
        /// It comes from its preview: the page, laid out for the split, takes over on the way.
        var isPreview = false
        /// A newer move of the same pane takes over from the one before.
        var turn = 0
    }

    private(set) var flights: [UUID: Flight] = [:]
    /// Panes whose own views stay hidden, as a flight stands in for them.
    private(set) var covered: Set<UUID> = []
    /// On its way into the split for the first time; not a thumbnail in the row meanwhile.
    var arriving: UUID?
    /// The pane in hand, and the place it would take among the others shown.
    private(set) var held: UUID?
    private(set) var slot: Int?
    /// The split as it was when the pane was picked up; the window's has the gap in it meanwhile.
    @ObservationIgnored private(set) var base: SplitRecord?

    /// Kept free for a tab dragged over the page (AlborSplitRoom), and the fill shown there.
    private(set) var room: AlborSplitRoom?
    private(set) var place: AlborSplitRoom?
    /// While the room opens or closes: the width a page on its own is going to.
    private(set) var settled: CGFloat?
    /// The side the dragged tab is at. The room follows once the pages' pictures are taken.
    @ObservationIgnored var wanted: SplitViewManager.Side?
    /// Let go there, and on its way in.
    @ObservationIgnored var isFilling = false
    @ObservationIgnored private var roomArea: CGFloat = 0
    @ObservationIgnored private var roomTurn = 0

    /// Takes the preview away, once its picture lies under it.
    @ObservationIgnored var leavePreview: (() -> Void)?
    @ObservationIgnored private var isLifted = false
    @ObservationIgnored private var hand = CGPoint.zero
    @ObservationIgnored private var waitingLift: (() -> Void)?

    /// The row and the cards together, in the window; and where the cards start in it.
    @ObservationIgnored var frame = CGRect.zero
    @ObservationIgnored var top: CGFloat = 0
    /// How far inside it the cards lie at the sides and the bottom.
    @ObservationIgnored var inset: CGFloat = 0
    /// Where each thumbnail is, and Add, as laid out last.
    @ObservationIgnored var spots: [UUID: CGRect] = [:]
    @ObservationIgnored weak var stage: AlborSplitStage?
    /// The tab behind a pane, for its icon.
    @ObservationIgnored var item: ((UUID) -> Item?)?
    /// The pictures at the size they had, for growing back. In memory only.
    @ObservationIgnored private var pictures: [UUID: Picture] = [:]

    @ObservationIgnored private static var all: [UUID: AlborSplitFlight] = [:]
    static func of(_ window: UUID) -> AlborSplitFlight {
        if let known = all[window] { return known }
        let new = AlborSplitFlight()
        all[window] = new
        return new
    }
    static func forget(_ window: UUID) { all[window] = nil }

    // Dia's, fitted from its recordings: off at once, and more than half the time spent easing into place.
    static var openPace: AlborSpring.Pace { pace(0.35, 0.9, delay: 0.05) }
    static var closePace: AlborSpring.Pace { pace(0.32, 0.95) }
    private static func pace(_ response: Double, _ damping: Double, delay: Double = 0) -> AlborSpring.Pace {
        .init(response: response / speed, damping: damping, delay: delay / speed)
    }
    /// The others clear the way first, then the card flows in.
    static var makeRoom: Animation { NookDesign.Motion.isReduced ? .easeOut(duration: 0.12) : .spring(response: 0.2, dampingFraction: 1).speed(speed) }
    /// Minimising, they wait until it is out of their way, then widen.
    static var fillRoom: Animation { NookDesign.Motion.isReduced ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 1).delay(0.07).speed(speed) }
    /// In place of travel.
    private static let fade = Animation.easeOut(duration: 0.12)
    #if DEBUG
    /// Slow motion, to look at it frame by frame: `defaults write <id> albor.debug.splitSpeed 0.1`.
    static var speed: Double { UserDefaults.standard.object(forKey: "albor.debug.splitSpeed") as? Double ?? 1 }
    #else
    static let speed = 1.0
    #endif
    /// Under the pointer.
    static let follow = AlborSpring.Pace(response: 0.15)
    /// Out of the row, into the hand.
    private static let lift = AlborSpring.Pace(response: 0.28, damping: 0.86)
    /// Reduce Motion fades in place of travel.
    static var travels: Bool { !NookDesign.Motion.isReduced && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: Room

    func openRoom(_ next: AlborSplitRoom, of width: CGFloat) {
        roomArea = width
        roomTurn += 1
        settled = width - next.width
        withAnimation(Self.makeRoom) { (room, place) = (next, next) }
    }

    func closeRoom() {
        (wanted, isFilling) = (nil, false)
        guard room != nil else { return }
        settled = roomArea
        withAnimation(Self.makeRoom) { (room, place) = (nil, nil) }
        roomTurn += 1
        let turn = roomTurn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45 / Self.speed) { if self.roomTurn == turn { self.settled = nil } }
    }

    /// What takes its place is there: the fill fades under it.
    func endRoom() {
        (wanted, isFilling) = (nil, false)
        guard room != nil else { return }
        roomTurn += 1
        room = nil
        settled = nil
        withAnimation(.easeOut(duration: 0.25)) { place = nil }
    }

    // MARK: Moving

    func card(_ id: UUID, in split: SplitRecord) -> CGRect? {
        split.frames(in: frame.width, inset: inset)[id].map { CGRect(x: $0.x, y: top, width: $0.width, height: max(0, frame.height - top - inset)) }
    }

    /// Where `id` will lie in the row of `split`: known before the row is laid out, so a pane flies straight
    /// there. The row ends at Add, and each thumbnail is as wide as the next.
    private func slot(_ id: UUID, in split: SplitRecord) -> CGRect? {
        let resting = split.panes.filter { $0.isMinimized && $0.itemID != arriving }.map(\.itemID)
        guard let add = spots[AlborSplitThumbnailAnchors.add], let index = resting.firstIndex(of: id) else { return nil }
        let size = AlborSplitMetrics.thumbnail
        let end = add.minX - NookDesign.Spacing.md
        let step = size.width + AlborSplitMetrics.badgeOut + NookDesign.Spacing.sm
        return CGRect(x: end - size.width - CGFloat(resting.count - 1 - index) * step, y: add.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// The one in hand: over the row the size it would have there, so it shows that it would stay.
    func inHand(_ point: CGPoint) -> CGRect {
        let size = point.y <= top ? AlborSplitMetrics.thumbnail : AlborSplitFlights.heldSize
        return CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Out of the middle of Add.
    private var add: CGRect {
        let size = AlborSplitMetrics.thumbnail
        let at = spots[AlborSplitThumbnailAnchors.add] ?? CGRect(x: frame.width - 100, y: 4, width: 60, height: 32)
        return CGRect(x: at.midX - size.width / 2, y: at.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Runs `change`, which takes `leaving` out of the shown panes and brings `coming` in, with their flights.
    /// `next` is what it makes of the split; `point` where `coming` was let go, in the window from its top left.
    /// `rect`, in the same space, is its preview's.
    /// `landed` runs once all is in place: for work that would hold up the way there.
    func run(leaving: [PageSession], coming: PageSession?, to next: SplitRecord?, from point: CGPoint? = nil, in window: BrowserWindowState, from rect: CGRect? = nil, change: @escaping @MainActor () -> Void, landed: @escaping @MainActor () -> Void = {}) {
        guard Self.travels, let split = window.split, let next, let stage, stage.isReady, frame.width > 0 else {
            leavePreview?()
            // One dropped from the hand is a picture still: its pane takes over.
            for id in flights.keys { stage?.fade(id, over: 0.12) }
            forgetHand()
            arriving = nil
            withAnimation(Self.fade) {
                flights = [:]
                covered = []
                change()
            }
            landed()
            return
        }
        for session in leaving {
            guard let rect = card(session.id, in: split) else { continue }
            pictures[session.id, default: Picture()].bar = barPicture(over: rect, in: window.window)
            begin(session, at: .card, card: rect, small: slot(session.id, in: next) ?? add)
        }
        if let coming {
            // Its place from the start, or it would drift there on the way.
            let isNew = arriving == coming.id || !split.contains(coming.id)
            var hand = point.map { CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) }
            if case .held(let point) = flights[coming.id]?.place { hand = point }
            // Out of its preview.
            let card = rect.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
            begin(coming, at: .thumbnail, card: self.card(coming.id, in: next) ?? .zero,
                  small: card ?? hand.map(self.inHand) ?? (isNew ? add : spots[coming.id] ?? slot(coming.id, in: split) ?? add), isNew: isNew && card == nil, isPreview: card != nil)
            flights[coming.id]?.hand = hand ?? card.map { CGPoint(x: $0.midX, y: $0.midY) }
            if card != nil { stage.send(coming.id, held: true, .init(response: 0.01)) }
        }
        forgetHand()
        let ids = leaving.map(\.id) + [coming?.id].compactMap { $0 }
        let turns = flights.mapValues(\.turn)
        stage.whenShown(ids) {
            // The pictures are over them by now.
            self.covered.formUnion(ids.filter { self.flights[$0] != nil })
            self.leavePreview?()
            DispatchQueue.main.async {
                for session in leaving {
                    guard let flight = self.flights[session.id] else { continue }
                    self.flights[session.id]?.place = .thumbnail
                    self.flights[session.id]?.hand = nil
                    stage.send(session.id, small: flight.small, open: 0, bends: true, held: false, Self.closePace)
                }
                if let id = coming?.id {
                    self.flights[id]?.place = .card
                    stage.send(id, open: 1, bends: self.flights[id]?.hand == nil, Self.openPace)
                }
                withAnimation(coming == nil ? Self.fillRoom : Self.makeRoom) {
                    self.arriving = nil
                    change()
                }
                if let id = coming?.id, self.flights[id]?.isPreview == true {
                    stage.fade(id, after: 0.29 / Self.speed, over: 0.13 / Self.speed)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.26 / Self.speed) {
                        if self.flights[id]?.turn == turns[id] { self.covered.remove(id) }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + (coming == nil ? Self.closePace : Self.openPace).settles()) {
                    landed()
                    for id in ids where self.flights[id]?.turn == turns[id] { self.land(id) }
                }
            }
        }
    }

    private func begin(_ session: PageSession, at place: Place, card: CGRect, small: CGRect, isNew: Bool = false, isPreview: Bool = false) {
        // Caught on the way or in hand, it goes on from where it is.
        if flights[session.id] != nil {
            flights[session.id]?.turn += 1
            flights[session.id]?.small = small
            flights[session.id]?.isPutBack = false
            if card.width > 0 { stage?.send(session.id, card: card) }
            return
        }
        var picture = pictures[session.id] ?? Picture()
        picture.page = picture.page ?? session.switcherSnapshot
        if picture.page == nil {
            picture.page = AlborSplitPictures.picture(for: session.id)
            picture.isSmall = true
        }
        let ground = session.topBarBackgroundColor ?? session.pageBackgroundColor
            ?? (picture.isSmall ? picture.page.flatMap(Self.ground) : nil) ?? NookDesign.Surface.alborSurface
        var look = AlborSplitStage.Look()
        look.page = picture.page?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        look.bar = picture.bar?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        look.barHeight = TopBarMetrics.height
        look.isSmall = picture.isSmall || isPreview
        look.ground = ground
        look.radii = (isPreview ? NookDesign.Radius.xl : AlborSplitMetrics.thumbnailRadius, NookDesign.Radius.card - inset)
        look.isNew = isNew
        if look.page == nil {
            // Not seen yet, so whose page it will be.
            if let item = item?(session.id) {
                let icon = ImageRenderer(content: ItemFavicon(item: item, session: session).frame(width: 32, height: 32).clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs)))
                icon.scale = 2
                look.icon = icon.cgImage
            }
        }
        flights[session.id] = Flight(id: session.id, place: place, small: small, isNew: isNew, isPreview: isPreview)
        stage?.put(session.id, look, card: card.width > 0 ? card : CGRect(x: frame.width / 2, y: top, width: frame.width / 2, height: max(1, frame.height - top - inset)),
                   small: small, open: place == .card ? 1 : 0, bends: true)
    }

    private func land(_ id: UUID) {
        let opened = flights[id]?.place == .card
        covered.remove(id)
        if opened { pictures[id] = nil }
        flights[id] = nil
        // What it stands for is under it already: a short fade hides what changed on the page meanwhile.
        stage?.fade(id, after: 0.03, over: opened ? 0.14 : 0.06)
    }

    // MARK: Pictures

    /// The colour at a picture's edge, for the rest of its page.
    private static func ground(of picture: NSImage) -> NSColor? {
        (picture.representations.first as? NSBitmapImageRep).flatMap { $0.colorAt(x: 0, y: $0.pixelsHigh / 2) }
    }

    /// The page as it is on screen, whole and sharp; `then` runs once it is taken, or at once without one.
    func picture(of session: PageSession, then: @escaping @MainActor () -> Void) {
        guard Self.travels, let view = session.webView, view.window != nil, view.bounds.width > 0 else { return then() }
        let id = session.id
        guard !AlborNewTab.isNewTab(session.url) else {
            pictures[id] = Picture(page: newTabPicture(view))
            return then()
        }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        view.takeSnapshot(with: configuration) { [weak self] image, _ in
            if let image { self?.pictures[id] = Picture(page: image) }
            then()
        }
    }

    /// How a pane that stays looks now, for the moment its page takes to lay out at its new width.
    @ObservationIgnored private var stills: [UUID: CGImage] = [:]

    func still(of session: PageSession, then: @escaping @MainActor () -> Void) {
        let id = session.id
        stills[id] = nil
        guard Self.travels, let view = session.webView, view.window != nil, view.bounds.width > 0, !AlborNewTab.isNewTab(session.url) else { return then() }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        view.takeSnapshot(with: configuration) { [weak self] image, _ in
            self?.stills[id] = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            then()
        }
    }

    func takeStill(_ id: UUID) -> CGImage? { stills.removeValue(forKey: id) }

    /// The new tab page is Albor's own, over an empty web view.
    private func newTabPicture(_ page: NSView) -> NSImage? {
        guard let view = page.window?.contentView else { return nil }
        return Self.drawn(page.convert(page.bounds, to: view), of: view)
    }

    private static func drawn(_ rect: NSRect, of view: NSView) -> NSImage? {
        guard rect.width > 1, rect.height > 1, let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    /// The toolbar over a card, as it is on screen.
    private func barPicture(over card: CGRect, in window: NSWindow?) -> NSImage? {
        guard let view = window?.contentView else { return nil }
        let height = TopBarMetrics.height
        let top = frame.minY + card.minY
        let rect = NSRect(x: frame.minX + card.minX, y: view.isFlipped ? top : view.bounds.height - top - height, width: card.width, height: height)
        return Self.drawn(rect, of: view)
    }

    func page(of id: UUID) -> NSImage? { pictures[id]?.page }

    func keepPictures(of ids: Set<UUID>) { pictures = pictures.filter { ids.contains($0.key) || flights[$0.key] != nil } }

    // MARK: In hand

    func pickUp(_ session: PageSession, at point: CGPoint, in split: SplitRecord) {
        guard let stage, stage.isReady else { return }
        base = split
        held = session.id
        begin(session, at: .thumbnail, card: .zero, small: spots[session.id] ?? slot(session.id, in: split) ?? add)
        flights[session.id]?.place = .held(point)
        let turn = flights[session.id]?.turn
        stage.whenShown([session.id]) {
            guard self.flights[session.id]?.turn == turn else { return }
            self.covered.insert(session.id)
        }
        stage.send(session.id, small: self.inHand(point), held: true, Self.lift)
    }

    /// A shown pane, by its dots: its gap stays open until it is held elsewhere.
    func lift(_ session: PageSession, at point: CGPoint, in split: SplitRecord, window: NSWindow?) -> Bool {
        guard Self.travels, let stage, stage.isReady, split.shown.count > 1, let rect = card(session.id, in: split) else { return false }
        var others = split
        others.minimize(session.id)
        base = others
        held = session.id
        slot = split.shown.firstIndex { $0.itemID == session.id }
        isLifted = true
        hand = point
        waitingLift = {
            self.waitingLift = nil
            self.pictures[session.id, default: Picture()].bar = self.barPicture(over: rect, in: window)
            self.begin(session, at: .card, card: rect, small: self.inHand(self.hand))
            self.flights[session.id]?.place = .held(self.hand)
            let turn = self.flights[session.id]?.turn
            stage.whenShown([session.id]) {
                guard self.flights[session.id]?.turn == turn else { return }
                self.covered.insert(session.id)
                DispatchQueue.main.async { if self.held == session.id { stage.send(session.id, open: 0, bends: false, held: true, Self.lift) } }
            }
        }
        // A quick hand is there before the page's picture is.
        if pictures[session.id]?.page != nil { waitingLift?() }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if self.held == session.id { self.waitingLift?() } } }
        return true
    }

    /// Before a lift: the pane as it is now, not as it was the last time.
    func takePicture(toLift session: PageSession) {
        guard flights[session.id] == nil else { return }
        pictures[session.id] = nil
        picture(of: session) { if self.held == session.id { self.waitingLift?() } }
    }

    /// Let go before it was off the ground: it stays where it is.
    func dropsUnlifted() -> Bool {
        guard waitingLift != nil else { return false }
        forgetHand()
        return true
    }

    /// True when it is now over another place, or none.
    func hold(_ id: UUID, at point: CGPoint) -> Bool {
        guard held == id, let base else { return false }
        hand = point
        guard waitingLift == nil else { return false }
        flights[id]?.place = .held(point)
        stage?.send(id, small: self.inHand(point), Self.follow)
        let next = place(for: point, in: base)
        guard next != slot else { return false }
        if next != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default) }
        withAnimation(NookDesign.Motion.quick) { slot = next }
        return true
    }

    /// Let go off the cards, it goes back to the row.
    func putBack(_ id: UUID) {
        let spot = base.flatMap { slot(id, in: $0) } ?? spots[id] ?? add
        forgetHand()
        flights[id]?.turn += 1
        flights[id]?.place = .thumbnail
        flights[id]?.small = spot
        flights[id]?.isPutBack = true
        let turn = flights[id]?.turn
        stage?.send(id, small: spot, held: false, Self.closePace)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.closePace.settles()) {
            if let turn, self.flights[id]?.turn == turn { self.land(id) }
        }
    }

    private func forgetHand() {
        held = nil
        base = nil
        isLifted = false
        waitingLift = nil
        if slot != nil { withAnimation(NookDesign.Motion.quick) { slot = nil } }
    }

    /// Among the shown panes, by their middles; nil over the row or outside the cards.
    private func place(for point: CGPoint, in split: SplitRecord) -> Int? {
        guard point.y > top, point.y < frame.height, point.x > -20, point.x < frame.width + 20 else { return nil }
        // Lifted out of the split, its gap is open: a neighbour moves over once the hand is past its middle.
        var open = split
        if isLifted, let held, let slot { open.restore(held, at: slot) }
        let frames = open.frames(in: frame.width, inset: inset)
        return split.shown.filter { frames[$0.itemID].map { $0.x + $0.width / 2 < Double(point.x) } ?? false }.count
    }
}

/// Where each thumbnail is.
struct AlborSplitThumbnailAnchors: PreferenceKey {
    static let defaultValue: [UUID: Anchor<CGRect>] = [:]
    /// Add's own, which a new pane comes out of.
    static let add = UUID()
    static func reduce(value: inout [UUID: Anchor<CGRect>], nextValue: () -> [UUID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Over the row and the cards: the panes on their way, and the mark where one in hand would go.
struct AlborSplitFlights: View {
    let split: SplitRecord
    let top: CGFloat
    let inset: CGFloat
    let thumbnails: [UUID: Anchor<CGRect>]
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    static let heldSize = CGSize(width: 150, height: 96)

    var body: some View {
        let motion = AlborSplitFlight.of(windowState.id)
        GeometryReader { proxy in
            let frames = split.frames(in: proxy.size.width, inset: inset)
            // Without room for one more, one makes way when it is let go: until then a mark, not a gap.
            if let slot = motion.slot, let held = motion.held, !split.shows(held) { mark(slot, frames, proxy.size) }
            // A preview dims what is under it: here, so its page is never dimmed on its way out of it.
            Color.black.opacity(browserManager.peekManager.dims(windowState) ? PeekOverlayView.dim : 0)
                .animation(.easeOut(duration: 0.15), value: browserManager.peekManager.dims(windowState))
            AlborSplitStageView(motion: motion)
            // Whose page it is, once it is small enough to say so.
            ForEach(motion.flights.values.sorted { $0.id.uuidString < $1.id.uuidString }) { flight in
                if !flight.isNew, !flight.isPreview, let item = browserManager.tabs.item(flight.id) { badge(flight, item) }
            }
            Color.clear
                .onChange(of: thumbnails.mapValues { proxy[$0] }, initial: true) { _, spots in motion.spots = spots }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { motion.frame = $0 }
        .onChange(of: top, initial: true) { _, top in motion.top = top }
        .onChange(of: inset, initial: true) { _, inset in motion.inset = inset }
        .onChange(of: split.minimized.map(\.itemID), initial: true) { _, ids in motion.keepPictures(of: Set(ids)) }
        .onAppear { motion.item = { [weak browserManager] in browserManager?.tabs.item($0) } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func badge(_ flight: AlborSplitFlight.Flight, _ item: Item) -> some View {
        var at = flight.small.origin, moves = Animation.easeOut(duration: 0.14).delay(0.2)
        if case .held(let point) = flight.place {
            at = AlborSplitFlight.of(windowState.id).inHand(point).origin
            moves = .spring(response: 0.15, dampingFraction: 1)
        }
        if flight.isPutBack, flight.place == .thumbnail {
            let pace = AlborSplitFlight.closePace
            moves = .spring(response: pace.response, dampingFraction: pace.damping)
        }
        let isOpen = flight.place == .card
        return AlborSplitBadge(item: item, session: browserManager.tabs.session(for: flight.id))
            .offset(x: at.x, y: at.y)
            .animation(moves, value: at)
            .opacity(isOpen ? 0 : 1)
            .animation(isOpen ? .easeOut(duration: 0.07) : moves, value: isOpen)
            .transition(.identity)
    }

    /// In the gap it would open, or just inside the edge at either end.
    private func mark(_ slot: Int, _ frames: [UUID: SplitRecord.Frame], _ size: CGSize) -> some View {
        let shown = split.shown.compactMap { frames[$0.itemID] }
        let gap = AlborSplitMetrics.gap, width: CGFloat = 4
        let x: CGFloat = slot == 0 ? inset + width : slot >= shown.count ? size.width - inset - width : shown[slot].x - gap / 2
        return Capsule()
            .fill(Color.accentColor)
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
            .frame(width: width, height: max(0, size.height - top - inset - NookDesign.Radius.card * 2))
            .position(x: x, y: top + (size.height - top - inset) / 2)
            .transition(.opacity)
    }
}

/// Where the panes on their way are drawn.
private struct AlborSplitStageView: NSViewRepresentable {
    let motion: AlborSplitFlight

    func makeNSView(context: Context) -> AlborSplitStage {
        let stage = AlborSplitStage()
        motion.stage = stage
        return stage
    }
    func updateNSView(_ stage: AlborSplitStage, context: Context) { motion.stage = stage }
}

/// The site's icon over a thumbnail's corner.
struct AlborSplitBadge: View {
    let item: Item
    let session: PageSession?

    var body: some View {
        ItemFavicon(item: item, session: session)
            .frame(width: AlborSplitMetrics.badge, height: AlborSplitMetrics.badge)
            // An icon with clear parts would let the page through.
            .background(Color(nsColor: NookDesign.Surface.alborSurface))
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            .offset(x: -AlborSplitMetrics.badgeOut, y: -AlborSplitMetrics.badgeOut)
    }
}

/// Over a thumbnail: a click opens it, a drag picks it up. AppKit, so a drag never moves the window.
struct AlborSplitThumbnailArea: NSViewRepresentable {
    let title: String
    let click: () -> Void
    let close: () -> Void
    let pickUp: (CGPoint) -> Void
    let moved: (CGPoint) -> Void
    let ended: () -> Void

    final class Area: NSView {
        var parent: AlborSplitThumbnailArea?
        private var start: NSPoint?
        private var dragging = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// From the window's top left, as SwiftUI counts.
        private func point(_ event: NSEvent) -> CGPoint {
            CGPoint(x: event.locationInWindow.x, y: (window?.contentView?.bounds.height ?? 0) - event.locationInWindow.y)
        }

        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            if !dragging {
                guard hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
                dragging = true
                parent?.pickUp(point(event))
            }
            parent?.moved(point(event))
        }

        override func mouseUp(with event: NSEvent) {
            guard start != nil else { return }
            start = nil
            if dragging { parent?.ended() } else { parent?.click() }
            dragging = false
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.addItem(withTitle: "Show Pane", action: #selector(show), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Close Tab", action: #selector(closeTab), keyEquivalent: "").target = self
            return menu
        }
        @objc private func show() { parent?.click() }
        @objc private func closeTab() { parent?.close() }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ area: Area, context: Context) {
        area.parent = self
        area.yabTip(title)
    }
}
