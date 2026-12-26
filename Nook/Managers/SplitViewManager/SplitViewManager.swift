// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

/// Split view per window. The panes live on `BrowserWindowState.split` (item ids, saved with the
/// window); the active one is whichever the window selects. What moves is in `AlborSplitFlight`.
@MainActor
final class SplitViewManager: ObservableObject {
    enum Side { case left, right }

    /// A pane's toolbar stops being usable much under this.
    static let paneMinimum: CGFloat = 220

    weak var browserManager: BrowserManager?

    init(browserManager: BrowserManager? = nil) {
        self.browserManager = browserManager
    }

    private func window(_ windowId: UUID) -> BrowserWindowState? {
        browserManager?.windowRegistry?.windows[windowId]
    }

    // MARK: - State

    func shownPanes(for windowId: UUID) -> [UUID] { window(windowId)?.shownSplit?.shown.map(\.itemID) ?? [] }

    // MARK: - Panes

    /// Puts `itemID` at one end. With no split on screen it pairs with the window's selection, which
    /// stays selected; in a split it is one more pane and becomes the selection. It comes out of Add, or
    /// grows from `point`, where it was dropped (in the window, from its top left).
    func enterSplit(with itemID: UUID, placeOn side: Side = .right, from point: CGPoint? = nil, preview: CGRect? = nil, in window: BrowserWindowState) {
        guard let tabs = browserManager?.tabs, tabs.item(itemID) != nil else { return }
        if window.shownSplit != nil || window.selectedItemID.map({ $0 != itemID }) == true { AlborCoach.shared.used(.split, in: window) }   // Albor: first Split View
        if let shown = window.shownSplit {
            withPictures(of: shown.shows(itemID) ? [] : inTheWay(in: shown, of: window), in: window) { [weak self, weak window] minimised in
                guard let self, let window, var split = window.split, tabs.item(itemID) != nil else { return }
                minimised.forEach { split.minimize($0) }
                split.add(itemID, atStart: side == .left)
                self.show(split, selecting: itemID, minimising: minimised, coming: shown.shows(itemID) ? nil : itemID, from: point, preview: preview, in: window)
            }
            return
        }
        guard let current = window.selectedItemID, current != itemID else { return }
        let whole = side == .left ? SplitRecord(left: itemID, right: current) : SplitRecord(left: current, right: itemID)
        guard AlborSplitFlight.travels else {
            withAnimation(AlborSplitFlight.makeRoom) { fill(window) { window.split = whole } }
            loadPanes(of: window)
            // Selecting again saves the window record with its new split.
            tabs.select(current, in: window)
            return
        }
        withPictures(of: [], in: window) { [weak self, weak window] _ in
            if let window { self?.pair(whole, with: itemID, beside: current, from: point, in: window) }
        }
    }

    /// First the page on its own under the row, at its full width; then it makes room as any split does.
    private func pair(_ whole: SplitRecord, with itemID: UUID, beside current: UUID, from point: CGPoint?, in window: BrowserWindowState) {
        guard let tabs = browserManager?.tabs, window.shownSplit == nil, window.selectedItemID == current else { return }
        let motion = AlborSplitFlight.of(window.id)
        var alone = whole
        alone.minimize(itemID)
        motion.arriving = itemID
        motion.frame = .zero
        withAnimation(AlborSplitFlight.makeRoom) { window.split = alone }
        window.refreshCompositor()
        whenLaidOut(motion) { [weak self, weak window] in
            guard let self, let window, window.split == alone, tabs.item(itemID) != nil else { return motion.arriving = nil }
            self.show(whole, selecting: current, minimising: [], coming: itemID, from: point, in: window)
        }
    }

    /// Once the row and the cards have a place in the window and can be drawn over, or a few frames on without one.
    private func whenLaidOut(_ motion: AlborSplitFlight, tries: Int = 15, then go: @escaping @MainActor () -> Void) {
        if (motion.frame.width > 0 && motion.stage?.isReady == true) || tries == 0 { return go() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { self.whenLaidOut(motion, tries: tries - 1, then: go) }
    }

    /// Split view's Add: a tab, or nil for a new page.
    func add(_ itemID: UUID?, in window: BrowserWindowState) {
        guard let page = itemID ?? browserManager?.tabs.open(url: AlborNewTab.url, in: window, placement: .background, title: "New Tab") else { return }
        enterSplit(with: page, in: window)
    }

    /// From a tab's card: that tab beside the one picked in its list, or beside a new page.
    func add(_ itemID: UUID?, beside tab: UUID, in window: BrowserWindowState) {
        guard let tabs = browserManager?.tabs, tabs.item(tab) != nil else { return }
        // Picked the page you're on, or one in the split: the tab joins it there.
        if let itemID, let split = window.split, split.contains(itemID), !split.contains(tab) {
            if window.shownSplit == nil { tabs.select(itemID, in: window) }
            return enterSplit(with: tab, in: window)
        }
        if let itemID, itemID == window.selectedItemID { return enterSplit(with: tab, in: window) }
        if window.selectedItemID != tab { tabs.select(tab, in: window) }
        add(itemID, in: window)
    }

    /// The open panes part where the one in hand would go, or close again.
    func makeRoom(for itemID: UUID, in window: BrowserWindowState) {
        let motion = AlborSplitFlight.of(window.id)
        guard let base = motion.base else { return }
        var split = base
        if let slot = motion.slot, inTheWay(in: base, of: window).isEmpty { split.restore(itemID, at: slot) }
        withAnimation(NookDesign.Motion.standard) { window.split = split }
    }

    /// Its picture, and the others', while they are still as they are.
    func readyToLift(_ itemID: UUID, in window: BrowserWindowState) {
        guard AlborSplitFlight.travels, let split = window.shownSplit, let tabs = browserManager?.tabs else { return }
        let motion = AlborSplitFlight.of(window.id)
        for session in split.shown.compactMap({ tabs.session(for: $0.itemID) }) {
            if session.itemID == itemID {
                motion.takePicture(toLift: session)
                session.captureSwitcherSnapshot()
            } else {
                motion.still(of: session) {}
            }
        }
    }

    /// Picks up a shown pane by its dots.
    func lift(_ itemID: UUID, at point: CGPoint, in window: BrowserWindowState) -> Bool {
        guard let split = window.shownSplit, let session = browserManager?.tabs.session(for: itemID) else { return false }
        return AlborSplitFlight.of(window.id).lift(session, at: point, in: split, window: window.window)
    }

    /// Lets go of a pane: into the gap, or to the row.
    func drop(_ itemID: UUID, in window: BrowserWindowState) {
        let motion = AlborSplitFlight.of(window.id)
        guard motion.held == itemID, let base = motion.base, let tabs = browserManager?.tabs, !motion.dropsUnlifted() else { return }
        guard let slot = motion.slot else {
            withAnimation(NookDesign.Motion.standard) { window.split = base }
            motion.putBack(itemID)
            // Put away from the split, as minimising does.
            if !window.isIncognito { AlborSplitPictures.keep(motion.page(of: itemID), for: itemID) }
            // Choosing another page holds everything up for a moment: once it has landed.
            DispatchQueue.main.asyncAfter(deadline: .now() + AlborSplitFlight.closePace.settles()) { [weak self, weak window] in
                guard let self, let window, let split = window.split else { return }
                if window.selectedItemID == itemID, split.contains(itemID), !split.shows(itemID),
                   let next = tabs.recentItems(in: window).first(where: { split.shows($0) }) ?? split.shown.first?.itemID {
                    tabs.select(next, in: window)
                } else {
                    self.save(window)
                }
            }
            return
        }
        // No gap was open: one makes way now.
        guard window.split?.shows(itemID) == true else { return restore(itemID, at: slot, in: window) }
        let settle = settling(itemID, coming: tabs.ensureSession(for: itemID), in: window)
        motion.run(leaving: [], coming: tabs.ensureSession(for: itemID), to: window.split, in: window, change: settle.now, landed: settle.landed)
        AlborSplitPictures.forget(itemID)
    }

    /// A page by its address, in a new tab.
    func add(_ url: URL, title: String, in window: BrowserWindowState) {
        guard let page = browserManager?.tabs.open(url: url, in: window, placement: .background, title: title) else { return }
        enterSplit(with: page, in: window)
    }

    /// The split's name, icon or colour.
    func edit(_ window: BrowserWindowState, _ change: (inout SplitRecord) -> Void) {
        guard var split = window.split else { return }
        change(&split)
        withAnimation(NookDesign.Motion.standard) { window.split = split }
        browserManager?.tabs.mirror(window)
    }

    /// The panes used longest ago, which make way when another would leave them all too narrow.
    private func inTheWay(in split: SplitRecord, of window: BrowserWindowState) -> [UUID] {
        guard let pages = browserManager?.webViewCoordinator?.compositorContainerView(for: window.id)?.bounds.width else { return [] }
        // All of it, room kept free or not.
        let width = pages + (AlborSplitFlight.of(window.id).room?.width ?? 0)
        let most = max(2, Int((width + NookDesign.Chrome.splitGap) / (Self.paneMinimum + NookDesign.Chrome.splitGap)))
        var split = split
        var found: [UUID] = []
        while split.shown.count >= most, let oldest = leastRecent(split.shown.map(\.itemID), in: window) {
            split.minimize(oldest)
            found.append(oldest)
        }
        return found
    }

    private func leastRecent(_ panes: [UUID], in window: BrowserWindowState) -> UUID? {
        let recent = browserManager?.tabs.recentItems(in: window) ?? []
        func age(_ id: UUID) -> Int { recent.firstIndex(of: id) ?? .max }
        return panes.filter { $0 != window.selectedItemID }.max { age($0) < age($1) }
    }

    /// Shrinks a pane to its picture in the top row. The pane used last takes over.
    func minimize(_ itemID: UUID, in window: BrowserWindowState) {
        withPictures(of: [itemID], in: window) { [weak self, weak window] _ in
            if let window { self?.shrink(itemID, in: window) }
        }
    }

    /// Takes the pictures first, while the pages are still on screen. A page too busy to give one
    /// doesn't hold it up.
    private func withPictures(of panes: [UUID], in window: BrowserWindowState, then change: @escaping @MainActor ([UUID]) -> Void) {
        let sessions = panes.compactMap { browserManager?.tabs.session(for: $0) }
        let motion = AlborSplitFlight.of(window.id)
        // The ones that stay are laid out anew at once: a picture of how they were fades over that.
        let staying = (window.shownSplit?.shown.map(\.itemID) ?? [window.selectedItemID].compactMap { $0 })
            .filter { !panes.contains($0) }.compactMap { browserManager?.tabs.session(for: $0) }
        guard AlborSplitFlight.travels, !(sessions + staying).isEmpty else { return change(panes) }
        let isPrivate = window.isIncognito
        var left = sessions.count * 2 + staying.count
        var done = false
        let finish: @MainActor () -> Void = {
            guard !done else { return }
            done = true
            if !isPrivate { sessions.forEach { AlborSplitPictures.keep(motion.page(of: $0.id) ?? $0.switcherSnapshot, for: $0.id) } }
            change(panes)
        }
        let taken: @MainActor () -> Void = {
            left -= 1
            if left == 0 { finish() }
        }
        for session in sessions {
            motion.picture(of: session, then: taken)
            session.captureSwitcherSnapshot(then: taken)
        }
        for session in staying { motion.still(of: session, then: taken) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { finish() }
    }

    /// Puts `split` on screen. The panes it minimises shrink into the row, and `coming` grows out of it.
    private func show(_ split: SplitRecord, selecting itemID: UUID, minimising: [UUID], coming: UUID?, from point: CGPoint? = nil, preview: CGRect? = nil, in window: BrowserWindowState) {
        guard let tabs = browserManager?.tabs else { return }
        let session = coming.flatMap { tabs.ensureSession(for: $0) }
        let settle = settling(itemID, coming: session, in: window)
        AlborSplitFlight.of(window.id).run(
            leaving: minimising.compactMap { tabs.session(for: $0) }, coming: session, to: split, from: point, in: window, from: preview
        ) {
            // One that makes way leaves its place to the others: they move, room or not.
            if minimising.isEmpty {
                self.fill(window) { window.split = split }
            } else {
                window.split = split
                AlborSplitFlight.of(window.id).endRoom()
            }
            settle.now()
        } landed: {
            settle.landed()
        }
    }

    /// Loads the shown panes and selects one. Making a web page holds up everything for a moment: when
    /// `session` has none yet, that waits until its card is in place.
    private func settling(_ itemID: UUID, coming session: PageSession?, in window: BrowserWindowState) -> (now: @MainActor () -> Void, landed: @MainActor () -> Void) {
        let isLate = session.map { $0.webView == nil } ?? false
        let selected = window.selectedItemID
        let settle: @MainActor () -> Void = { [weak self, weak window] in
            guard let self, let window else { return }
            self.loadPanes(of: window)
            // Unless another was chosen, or it was put away, on the way.
            if !isLate || (window.selectedItemID == selected && window.split?.shows(itemID) == true) {
                self.browserManager?.tabs.select(itemID, in: window)
            }
        }
        return isLate ? ({}, settle) : (settle, {})
    }

    private func shrink(_ itemID: UUID, in window: BrowserWindowState) {
        guard let tabs = browserManager?.tabs, var split = window.split, split.shows(itemID), split.shown.count > 1 else { return }
        split.minimize(itemID)
        let recent = tabs.recentItems(in: window)
        AlborSplitFlight.of(window.id).run(leaving: [tabs.session(for: itemID)].compactMap { $0 }, coming: nil, to: split, in: window) { [split] in
            window.split = split
            if window.selectedItemID == itemID,
               let next = recent.first(where: { split.shows($0) }) ?? split.shown.first?.itemID {
                tabs.select(next, in: window)
            } else {
                self.save(window)
            }
        }
    }

    /// A minimised pane comes back, where it was or at `place` among the shown ones.
    func restore(_ itemID: UUID, at place: Int? = nil, preview: CGRect? = nil, in window: BrowserWindowState) {
        guard let current = window.split, current.contains(itemID) else { return }
        if current.shows(itemID) {
            browserManager?.tabs.select(itemID, in: window)
            return
        }
        withPictures(of: inTheWay(in: current, of: window), in: window) { [weak self, weak window] minimised in
            guard let self, let window, var split = window.split, split.contains(itemID) else { return }
            minimised.forEach { split.minimize($0) }
            // Counted before others made way for it.
            if let place {
                let gone = current.shown.prefix(place).filter { minimised.contains($0.itemID) }.count
                split.restore(itemID, at: place - gone)
            } else {
                split.restore(itemID)
            }
            self.show(split, selecting: itemID, minimising: minimised, coming: itemID, preview: preview, in: window)
            // The flight has taken it by now.
            AlborSplitPictures.forget(itemID)
        }
    }

    /// While a pane is dragged by its handle; `save` when it is let go.
    func move(_ itemID: UUID, to index: Int, in window: BrowserWindowState) {
        withAnimation(NookDesign.Motion.standard) { window.split?.move(itemID, to: index) }
    }

    func save(_ window: BrowserWindowState) {
        browserManager?.tabs.mirror(window)
        window.refreshCompositor()
    }

    /// A pane shows its page, so the sidebar gives it back first.
    private func loadPanes(of window: BrowserWindowState) {
        guard let bm = browserManager, let split = window.split else { return }
        for id in split.shown.map(\.itemID) {
            bm.exitSidebarPiP(showing: id)
            if let session = bm.tabs.ensureSession(for: id) {
                PiPManager.shared.leaveAutomatic(session)
                bm.compositorManager.load(session)
            }
        }
    }

    /// Ends the split and keeps every tab open. The active pane stays selected.
    func separate(in window: BrowserWindowState) {
        guard window.split != nil else { return }
        window.split = nil
        // No selection change to save the record, so save it here.
        save(window)
    }

    func cleanupWindow(_ windowId: UUID) {
        AlborSplitFlight.forget(windowId)
    }

    // MARK: - A tab dragged over the page (AlborSplitRoom)

    func canJoin(_ itemID: UUID, in windowId: UUID) -> Bool {
        guard let window = window(windowId), let item = browserManager?.tabs.item(itemID), !item.isFolder else { return false }
        return window.shownSplit != nil || (window.selectedItemID != nil && window.selectedItemID != itemID)
    }

    /// The pages move over for it at the side `x` is nearer to.
    func keepRoom(for itemID: UUID, at x: CGFloat, of width: CGFloat, inset: CGFloat, in windowId: UUID) {
        guard let window = window(windowId) else { return }
        // One of the panes on screen: it only changes ends.
        if window.shownSplit?.shows(itemID) == true { return }
        let motion = AlborSplitFlight.of(windowId)
        let side = AlborSplitRoom.side(at: x, in: width, now: motion.wanted)
        guard side != motion.wanted else { return }
        let isOpen = motion.room != nil
        motion.wanted = side
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        let open: @MainActor () -> Void = { [weak self, weak window] in
            guard let self, let window, let side = motion.wanted,
                  let place = self.place(for: itemID, on: side, of: width - inset * 2, in: window) else { return }
            motion.openRoom(AlborSplitRoom(side: side, width: place + NookDesign.Chrome.splitGap), of: width - inset * 2)
        }
        // How the pages look now fades over them as they are laid out anew.
        if isOpen { open() } else { withPictures(of: [], in: window) { _ in open() } }
    }

    /// The width it would have, dropped there.
    private func place(for itemID: UUID, on side: Side, of width: CGFloat, in window: BrowserWindowState) -> CGFloat? {
        var split: SplitRecord
        if let shown = window.shownSplit {
            split = shown
            split.add(itemID, atStart: side == .left)
        } else {
            guard let current = window.selectedItemID, current != itemID else { return nil }
            split = side == .left ? SplitRecord(left: itemID, right: current) : SplitRecord(left: current, right: itemID)
        }
        return split.frames(in: width)[itemID].map { CGFloat($0.width) }
    }

    func closeRoom(in windowId: UUID) {
        let motion = AlborSplitFlight.of(windowId)
        // Let go there: what comes next takes the place.
        guard !motion.isFilling else { return }
        motion.closeRoom()
    }

    func fillRoom(with itemID: UUID, at x: CGFloat, of width: CGFloat, from point: CGPoint?, in windowId: UUID) {
        guard let window = window(windowId) else { return }
        let motion = AlborSplitFlight.of(windowId)
        let side = AlborSplitRoom.side(at: x, in: width, now: motion.wanted)
        motion.wanted = nil
        motion.isFilling = motion.room != nil
        enterSplit(with: itemID, placeOn: side, from: point, in: window)
        // It could not come after all.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if motion.isFilling { motion.closeRoom() } }
    }

    /// The split takes over from the room kept for it: its pages are in their places already.
    private func fill(_ window: BrowserWindowState, _ change: () -> Void) {
        let motion = AlborSplitFlight.of(window.id)
        guard motion.room != nil else { return change() }
        var atOnce = Transaction()
        atOnce.disablesAnimations = true
        withTransaction(atOnce) {
            change()
            motion.endRoom()
        }
    }
}
