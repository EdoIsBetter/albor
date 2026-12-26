// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTopTabs.swift
//  Albor
//
//  Tabs across the top (Settings › Tabs › Tab layout). Plan: docs/albor/top-tabs-plan.md
//  (owner, 22 Dec 2026): two rows. This is the first, the tabs on the window's backdrop; under it
//  comes the same toolbar and page card as with tabs down the side (TopBarView, in WindowView).
//  The tabs are the sidebar's own `SpaceTab`, so the two layouts can't drift apart.
//
//  Geometry (pt): a tab is 36 (Roomier 38), centred on the window buttons' line (26 from the top),
//  so it starts 8 from the window and ends at 44; the window gap (6, the loading line's strip)
//  follows, and the card starts at 50.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

enum AlborTabLayout: String, CaseIterable {
    case sidebar, top
    static let key = "albor.tabLayout"
    static let favoritesBarKey = "albor.favoritesBar"
    static let rowHiddenKey = "albor.topRow.hidden"

    var title: String {
        switch self {
        case .sidebar: "Down the side"
        case .top: "Across the top"
        }
    }

    static var isTop: Bool { UserDefaults.standard.string(forKey: key) == top.rawValue }

    /// The window changes over in one motion (owner, 26 Dec 2026: two slides with a stop between looked clumsy):
    /// the old tabs are gone at once, the page glides to its new shape, and the new tabs settle in as it lands.
    private static let glide = Animation.spring(response: 0.42, dampingFraction: 1)
    private static let glideTime: TimeInterval = 0.6    // the spring at rest

    static func changeOver(_ edge: Edge) -> AnyTransition {
        let away: CGSize = switch edge {
        case .top: CGSize(width: 0, height: -10)
        case .bottom: CGSize(width: 0, height: 10)
        case .leading: CGSize(width: -14, height: 0)
        case .trailing: CGSize(width: 14, height: 0)
        }
        return .asymmetric(
            insertion: .offset(away).combined(with: .opacity).animation(.smooth(duration: 0.3).delay(0.14)),
            removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    /// Changes this window's tabs to the top or the side. Neither place is left hidden.
    @MainActor static func move(top: Bool, in window: BrowserWindowState) async {
        let ui = AlborWindowUI.of(window.id)
        guard ui.tabsOnTopNow == nil, top != isTop else { return }
        let still = NookDesign.Motion.isReduced
        if !still {
            ui.tabsOnTopNow = !top      // held where they are while the setting changes
            // In its own update: a leaving view keeps the transition it was last drawn with.
            try? await Task.sleep(for: .milliseconds(20))
        }
        UserDefaults.standard.set((top ? AlborTabLayout.top : .sidebar).rawValue, forKey: key)
        UserDefaults.standard.set(false, forKey: rowHiddenKey)
        withAnimation(still ? nil : glide) {
            ui.rowHidden = false
            window.isSidebarVisible = true
            if !still { ui.tabsOnTopNow = top }
        }
        guard !still else { return }
        try? await Task.sleep(for: .seconds(glideTime))
        ui.tabsOnTopNow = nil
    }
}

enum AlborTopTabsMetrics {
    /// The row's height from the window's top; the 6 pt strip before the card comes after it.
    static let rowHeight: CGFloat = 44
    /// The tabs' centre line: the window buttons'.
    static let centerLine: CGFloat = AlborTray.sidebarLights + AlborTray.light / 2   // 26
    /// Past the window buttons, measured inside the row (which starts at the window gap): 12 after them.
    static let leadingClearance: CGFloat =
        AlborTray.sidebarLightsLeading + 23 * 2 + AlborTray.light + 12 - NookDesign.Chrome.pageInset   // 84
    /// Hidden (⌘S), the row comes out as a card a window gap from the edges, its tabs centred on where
    /// the window buttons sit in a card (29 from the top): 46 tall, 5 round a 36 tab.
    static let cardHeight: CGFloat = 2 * (AlborTray.lightsTop(inCard: true) + AlborTray.light / 2 - NookDesign.Chrome.pageInset)
    static let cardEnd: CGFloat = (cardHeight - 36) / 2
    /// The window buttons' own step to the right in a card.
    static let cardLeading: CGFloat = AlborTray.lightsOrigin(inCard: true) - AlborTray.lightsOrigin(inCard: false)
    static let tabGap: CGFloat = 2          // the sidebar's
    static let groupGap: CGFloat = 12       // sets the favourites apart from the open tabs, without a line
    static let tabMinWidth: CGFloat = 76
    static let tabMaxWidth: CGFloat = 200
    static let folderEnd: CGFloat = 8       // with the gaps, 12 after an open folder's tray
    static let soundWidth: CGFloat = 22     // a favourite's speaker: 14, and 8 before it
    static let plusWidth: CGFloat = 28      // the tab list's button too
    /// The favourites' share of the row at most; past it they scroll among themselves.
    static let favoritesShare: CGFloat = 0.4
    /// Always empty at the row's end, to move the window by.
    static let dragRoom: CGFloat = 40

    /// Switching space, "Melt" (owner, 22 Dec 2026; docs/albor/motion-apple.md and motion-samsung.md):
    /// the tabs reshape into the new space's on a spring without bounce, and the old names are gone
    /// before the new ones come.
    static let melt = Animation.spring(response: 0.32, dampingFraction: 1)
    static let meltTime: TimeInterval = 0.5     // the spring at rest, with a little to spare
    static let namesOut: TimeInterval = 0.07
    static let namesIn: TimeInterval = 0.13

    /// A swipe from one space to the next, by the sidebar's pager's rules: the fingers go twice as
    /// far as a 250 pt sidebar's page, half way changes space, and any flick does.
    static let swipeSpan: CGFloat = 500
    static let swipeFlick: CGFloat = 10

    /// One width for every open tab: all of `room` shared out, within the limits. `fixed` is what
    /// the gaps, folders and pairs take besides.
    static func tabWidth(count: Int, fixed: CGFloat, room: CGFloat) -> CGFloat {
        guard count > 0 else { return tabMaxWidth }
        let each = (room - fixed) / CGFloat(count)
        return min(tabMaxWidth, max(tabMinWidth, each.rounded(.down)))
    }
}

struct AlborTopTabsRow: View {
    /// On the floating card, while the row is hidden.
    var inCard = false

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The space whose tabs are drawn. It follows the window's in `melt`, which animates the change.
    @State private var shownSpace: UUID?
    /// While the tabs reshape, the open tab's surface is this one shape, not the tabs' own.
    @State private var melting = false
    @State private var surface: CGRect?
    @State private var meltCount = 0
    @State private var frames = TabFrames()
    @Namespace private var slots
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    /// Where each group's first tab starts in the row, for drops (`AlborAcrossLayout`).
    @State private var keptOrigin: CGFloat = 0
    @State private var openOrigin: CGFloat = 0
    /// The tabs' width while the pointer is over the row. Closing doesn't widen the rest until it
    /// leaves, so the next close button comes to the pointer (Yab's `heldWidths`, Chrome's way).
    @State private var held: (space: UUID?, width: CGFloat)?
    @State private var pointerInside = false
    @State private var showsList = false
    @State private var swipePastHalf = Flag()

    /// Not observed: SwiftUI doesn't redraw during a swipe anyway.
    private final class Flag { var on = false }

    /// Where each tab lies in the row. Not observed: it's only read when a switch starts.
    private final class TabFrames {
        var byItem: [UUID: CGRect] = [:]
        /// The open tab of each space, kept here because the window already holds the new one by then.
        var openTab: [UUID: UUID] = [:]
    }
    private static let rowSpace = "albor.topTabs"

    private var staysStill: Bool { NookDesign.Motion.isReduced || reduceMotion }

    private var tabs: TabsController { browserManager.tabs }

    var body: some View {
        let spaceID = shownSpace ?? windowState.spaceID
        // One group across the top (owner, 22 Dec 2026: "only favourites, no pinned"): tabs pinned
        // in the sidebar join the favourites. Pinned folders come first among the open tabs.
        let kept = spaceID.map { tabs.favorites(of: $0) + tabs.children(of: .pinned(spaceID: $0)).filter { !$0.isFolder } } ?? []
        let open = spaceID.map { AlborTopCell.open(in: $0, tabs: tabs, window: windowState) } ?? []
        let height = NookDesign.Tab.height + NookDesign.Tab.verticalInset * 2

        HStack(spacing: 0) {
            if !windowState.isIncognito {
                spaceMenu.padding(.trailing, NookDesign.Spacing.sm)
            }
            GeometryReader { geo in
                row(spaceID: spaceID, kept: kept, open: open, room: geo.size.width, height: height)
                    .frame(width: geo.size.width, height: height, alignment: .leading)
                    .clipped()
            }
            .frame(height: height)
            .onChange(of: windowState.selectedItemID, initial: true) { _, id in
                if let space = windowState.spaceID { frames.openTab[space] = id }
            }
            .onChange(of: windowState.spaceID, initial: true) { old, new in melt(from: old, to: new) }
        }
        // Clear of the window buttons, except while the library is out: they are over it then.
        .padding(.leading, windowState.isSidebarMenuVisible ? 0 : AlborTopTabsMetrics.leadingClearance + (inCard ? AlborTopTabsMetrics.cardLeading : 0))
        .padding(.trailing, inCard ? AlborTopTabsMetrics.cardEnd : 0)
        .animation(NookDesign.Motion.standard, value: windowState.isSidebarMenuVisible)
        .padding(.top, inCard ? (AlborTopTabsMetrics.cardHeight - height) / 2 : AlborTopTabsMetrics.centerLine - height / 2)
        .frame(height: inCard ? AlborTopTabsMetrics.cardHeight : AlborTopTabsMetrics.rowHeight, alignment: .top)
        // Everything that isn't a tab or a button moves the window.
        .background(Color.clear.conditionalWindowDrag())
        .contentShape(Rectangle())
        .contextMenu { rowMenu }
        // The Library's swipe view: only scroll events reach it, and it hands back all but sideways
        // swipes. Tabs that don't all fit take those first (owner, 22 Dec 2026).
        .overlay {
            if !windowState.isIncognito {
                LibrarySwipeSurface(width: 0, onRight: false, scrollsOnly: true, onChange: swiped, onEnd: swipeEnded)
            }
        }
        .onChange(of: showsList || makingSpace, initial: true) { _, open in AlborWindowUI.of(windowState.id).rowHeldOpen = open }
        .onDisappear { AlborWindowUI.of(windowState.id).rowHeldOpen = false }
        .onHoverTracking { inside in
            pointerInside = inside
            if !inside { withAnimation(NookDesign.Motion.standard) { held = nil } }
        }
        .environment(\.alborTabsAcross, true)
        .environment(tabs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    // MARK: Swiping between spaces

    /// The Agent space only while it holds tabs, as in the sidebar's foot.
    private var spaces: [SpaceRecord] {
        tabs.orderedSpaces.filter { !$0.isAgent || $0.id == windowState.spaceID || !tabs.displayOrder(inSpace: $0.id).isEmpty }
    }

    /// The space a swipe this far leads to, and how much of the way it is. Fingers to the left bring the next.
    private func swipeStep(_ distance: CGFloat) -> (current: UUID, to: UUID?, progress: Double)? {
        let ids = spaces.map(\.id)
        guard let current = windowState.spaceID, let index = ids.firstIndex(of: current) else { return nil }
        let next = index + (distance < 0 ? 1 : -1)
        return (current, ids.indices.contains(next) ? ids[next] : nil, Double(min(abs(distance) / AlborTopTabsMetrics.swipeSpan, 1)))
    }

    /// The window's colour goes with the fingers. The tabs change when they let go: SwiftUI doesn't
    /// draw during a swipe (AlborSpaceBackground).
    private func swiped(_ distance: CGFloat) {
        guard let step = swipeStep(distance) else { return }
        let to = step.to ?? step.current     // nothing that way: no colour
        let progress = step.to == nil ? 0 : step.progress
        AlborSwipeCenter.update(window: windowState.id, swipe: distance < 0
            ? SpaceSwipe(from: step.current, to: to, progress: progress)
            : SpaceSwipe(from: to, to: step.current, progress: 1 - progress))
        let past = progress >= 0.5
        guard past != swipePastHalf.on else { return }
        swipePastHalf.on = past
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    private func swipeEnded(_ distance: CGFloat, _ velocity: CGFloat) {
        swipePastHalf.on = false
        if let step = swipeStep(distance), let to = step.to {
            let flicked = abs(velocity) >= AlborTopTabsMetrics.swipeFlick
            if flicked ? (velocity < 0) == (distance < 0) : step.progress >= 0.5 { tabs.setSpace(to, in: windowState) }
        }
        AlborSwipeCenter.update(window: windowState.id, swipe: nil)
    }

    // MARK: Menus

    /// A right-click where there is no tab: the sidebar's create menu, and its Clear.
    @ViewBuilder
    private var rowMenu: some View {
        Button("New Tab", systemImage: "plus") { AlborNewTab.open(in: windowState, tabs: tabs) }
        if let spaceID = windowState.spaceID {
            Button("New Folder", systemImage: "folder.badge.plus") { tabs.createFolderForRename(in: .tabs(spaceID: spaceID), after: nil) }
            if !windowState.isIncognito {
                Menu("New Live Folder", systemImage: "dot.radiowaves.up.forward") {
                    ForEach(LiveFolderMenuItem.all, id: \.title) { entry in
                        Button(entry.title, systemImage: entry.symbol) { tabs.createLiveFolder(entry.source, in: spaceID) }
                    }
                    Button("New Feed Folder…", systemImage: "dot.radiowaves.up.forward") { browserManager.presentFeedFolderPrompt(in: spaceID) }
                }
            }
            Divider()
            // As in the sidebar: the tabs in sight stay.
            let kept = [windowState.selectedItemID].compactMap { $0 } + (windowState.split?.itemIDs ?? [])
            let clearable = tabs.tabsToClear(in: spaceID, keeping: kept)
            Button("Clear Tabs", systemImage: "arrow.down") { clearable.forEach(tabs.remove) }
                .disabled(clearable.isEmpty)
        }
    }

    /// New Space is open: the window already shows its colour.
    private var makingSpace: Bool { !windowState.isIncognito && windowState.spaceDraftTheme != nil }

    /// Changes the row to another space's tabs. A second switch during the first carries on from where
    /// the shapes are.
    private func melt(from old: UUID?, to new: UUID?) {
        guard shownSpace != nil, shownSpace != new else { shownSpace = new; return }
        guard !staysStill else {
            withAnimation(.linear(duration: AlborTopTabsMetrics.namesIn)) { shownSpace = new }
            return
        }
        if !melting {
            surface = old.flatMap { frames.openTab[$0] }.flatMap { frames.byItem[$0] }
        }
        melting = true
        meltCount += 1
        let count = meltCount
        Task { @MainActor in
            // In its own update: the leaving tabs first take their places' names (`slot`), and a leaving
            // view keeps what it was last drawn with.
            guard count == meltCount else { return }
            withAnimation(AlborTopTabsMetrics.melt) { shownSpace = new }
            try? await Task.sleep(for: .seconds(AlborTopTabsMetrics.meltTime))
            // A later switch ends itself.
            guard count == meltCount else { return }
            melting = false
            surface = nil
        }
    }

    /// The names of one space giving way to the next's: out first, then in.
    private static let namesChange = AnyTransition.asymmetric(
        insertion: .opacity.animation(.linear(duration: AlborTopTabsMetrics.namesIn).delay(AlborTopTabsMetrics.namesOut)),
        removal: .opacity.animation(.linear(duration: AlborTopTabsMetrics.namesOut)))

    /// The favourites, the tabs and the +, which changes with the names: travelling, it would cross them.
    private func row(spaceID: UUID?, kept: [Item], open: [AlborTopCell], room: CGFloat, height: CGFloat) -> some View {
        typealias M = AlborTopTabsMetrics
        let gap = M.tabGap
        // While a tab is dragged, the row as it would be if it were dropped now.
        let keptZone = spaceID.map { DropZoneID.favorites(spaceID: $0) }
        let openZone = spaceID.map { DropZoneID.section(.tabs(spaceID: $0)) }
        let position = dragSession.dropPosition.flatMap { $0.zone == keptZone || $0.zone == openZone ? $0 : nil }
        let keptPlaces = places(kept.map { AlborTopCell(item: $0, kind: .tab, holders: []) }, in: keptZone, position)
        let openPlaces = places(open, in: openZone, position)
        func total(_ widths: [CGFloat]) -> CGFloat { widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * gap }
        let keptMost = (room * M.favoritesShare).rounded(.down)
        let keptContent = total(keptPlaces.filter { $0.state != .gone }.map(keptWidth))
        let keptShown = min(keptContent, keptMost)
        // A tab dragged in from the favourites takes one tab's room.
        let openShown = openPlaces.filter { $0.state != .gone }
        let openCount = openShown.map { $0.cell?.tabs ?? 1 }.reduce(0, +)
        let openFixed = total(openShown.map { $0.cell?.fixedWidth(tabs) ?? 0 })
        let start = keptShown + (keptContent == 0 || openShown.isEmpty ? 0 : M.groupGap)
        func content(_ width: CGFloat) -> CGFloat { openFixed + CGFloat(openCount) * width }
        // What the tabs may take: all but the +, its gap and the room to move the window; and, once
        // they no longer fit, the button that lists them.
        let roomy = max(0, room - start - gap - M.plusWidth - M.dragRoom)
        let scrolls = content(M.tabMinWidth) > roomy
        let limit = scrolls ? max(0, roomy - M.plusWidth) : roomy
        let fitting = M.tabWidth(count: openCount, fixed: openFixed, room: limit)
        let width = held.map { $0.space == spaceID ? min($0.width, fitting) : fitting } ?? fitting
        let shown = min(content(width), limit)
        let moving = melting ? M.melt : NookDesign.Motion.spring

        func openWidth(_ place: Place) -> CGFloat {
            guard let cell = place.cell else { return width }
            return cell.fixedWidth(tabs) + CGFloat(cell.tabs) * width
        }

        let layout = spaceID.map { space in
            DropLayout.across(AlborAcrossLayout(
                spaceID: space, takesFavorites: !windowState.isIncognito,
                kept: kept.map { ($0.id, keptWidth($0)) }, open: open.map { ($0, $0.fixedWidth(tabs) + CGFloat($0.tabs) * width) }, tabWidth: width,
                keptOrigin: keptOrigin, openOrigin: openOrigin,
                line: min(total(kept.map(keptWidth)), keptMost) + M.groupGap / 2,
                allows: { target($0, open, $1, in: space) != nil }))
        } ?? .none

        // The tabs as VoiceOver counts them.
        let order = kept.map(\.id) + open.flatMap { cell -> [UUID] in
            switch cell.kind {
            case .tab: [cell.item.id]
            case .split(let panes): panes.map(\.id)
            case .folder, .end: []
            }
        }

        return NookDropZoneHostView(zoneID: openZone ?? .section(.tabs(spaceID: windowState.id)), layout: layout, manager: dragSession,
                                    onDrop: { id, position in drop(id, at: position, kept: kept, open: open) }) {
        ZStack(alignment: .leading) {
            if melting, let surface {
                Color.clear
                    .nookTabSurface(selected: true)
                    .padding(.vertical, NookDesign.Tab.verticalInset)
                    .frame(width: surface.width, height: height)
                    .offset(x: surface.minX)
                    .allowsHitTesting(false)
                    .zIndex(0)      // set out loud: glass over a leaving row blurs its names
            }
            ZStack(alignment: .leading) {
                scroller(keptPlaces, scrolls: keptContent > keptShown, origin: $keptOrigin, trays: []) {
                    ForEach(Array(keptPlaces.enumerated()), id: \.element.id) { index, place in
                        draggable(place, at: index, menu: .favorite, zone: keptZone, width: keptWidth(place))
                            .environment(\.alborCompactSidebar, true)
                            .environment(\.alborFavoriteDimmed, windowRegistry.activeWindowId != windowState.id)
                    }
                }
                .frame(width: keptShown, height: height, alignment: .leading)
                scroller(openPlaces, scrolls: scrolls, origin: $openOrigin,
                         trays: spaceID.map { trays(openPlaces, in: $0, width: openWidth) } ?? []) {
                    ForEach(Array(openPlaces.enumerated()), id: \.element.id) { index, place in
                        draggable(place, at: kept.count + index, menu: .sidebar, zone: openZone, width: openWidth(place),
                                  isTarget: position?.folder != nil && position?.folder == place.cell?.item.id)
                    }
                }
                .frame(width: shown, height: height, alignment: .leading)
                .padding(.leading, start)
            }
            .environment(\.alborTabSurfaceHidden, melting)
            // A space's own row; its tabs find their partners through `slots`.
            .id(spaceID)
            .transition(Self.namesChange)
            .zIndex(1)
            newTabButton
                .padding(.leading, start + shown + gap)
                .id(spaceID.map { "plus-\($0)" })
                .transition(Self.namesChange)
                .zIndex(1)
            if scrolls || showsList {
                AlborTabListButton(showsList: $showsList)
                    .padding(.leading, max(0, room - M.plusWidth))
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .frame(width: room, height: height, alignment: .leading)
        .coordinateSpace(.named(Self.rowSpace))
        .environment(\.alborTabOrder, order)
        }
        .animation(moving, value: openPlaces.map(\.key))
        .animation(moving, value: keptPlaces.map(\.key))
        .onChange(of: width, initial: true) { _, width in dragSession.acrossTabWidth = width }
        .onChange(of: folderWidths(open), initial: true) { _, widths in dragSession.acrossFolderWidths = widths }
        // Not when one row gives way to another (⌘S), or a second window's closes.
        .onDisappear { if !AlborTabLayout.isTop { dragSession.acrossTabWidth = nil } }
        .onChange(of: Fit(space: spaceID, width: fitting, inside: pointerInside)) { _, fit in
            guard fit.inside else { return }
            if held == nil || held!.space != fit.space || fit.width < held!.width { held = (fit.space, fit.width) }
        }
    }

    private struct Fit: Equatable { var space: UUID?; var width: CGFloat; var inside: Bool }

    // MARK: Dragging

    /// A tab's place in the row. While one is dragged, the rest keep a place free for it.
    private struct Place: Identifiable {
        /// `free`: where the dragged tab would land. `gone`: its old place, once it's over the other
        /// group. `lifted`: its place while it's outside the row.
        enum State { case shown, free, gone, lifted }
        let id: String
        /// Nil for a tab dragged in from the other group.
        let cell: AlborTopCell?
        let state: State
        var key: String { "\(cell?.key ?? id)\(state)" }
    }

    private func places(_ cells: [AlborTopCell], in zone: DropZoneID?, _ position: DropPosition?) -> [Place] {
        guard let dragged = dragSession.draggedItem?.tabId else {
            return cells.map { Place(id: $0.id, cell: $0, state: .shown) }
        }
        var places = cells.compactMap { cell -> Place? in
            guard cell.belongs(to: dragged) else { return Place(id: cell.id, cell: cell, state: .shown) }
            // What a folder or a trail holds travels with it.
            guard cell.shows(dragged) else { return nil }
            // A pair stays where it is while one half is over the favourites or the page: it would
            // still show here after that, and the half dims itself.
            if case .split = cell.kind { return Place(id: cell.id, cell: cell, state: .shown) }
            return Place(id: cell.id, cell: cell, state: position == nil ? .lifted : .gone)
        }
        if let position, position.zone == zone {
            let own = cells.first { $0.shows(dragged) }
            places.removeAll { $0.id == own?.id }
            places.insert(Place(id: own?.id ?? dragged.uuidString, cell: own, state: .free), at: min(position.index, places.count))
        }
        return places
    }

    private func keptWidth(_ place: Place) -> CGFloat { place.cell.map { keptWidth($0.item) } ?? NookDesign.Tab.height }

    private func folderWidths(_ cells: [AlborTopCell]) -> [UUID: CGFloat] {
        Dictionary(cells.filter(\.isFolder).map { ($0.item.id, $0.fixedWidth(tabs)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Each folder's tray, from its name to its last tab. A closed one lies unseen behind the name,
    /// so opening draws it out.
    private func trays(_ places: [Place], in spaceID: UUID, width: (Place) -> CGFloat) -> [AlborFolderTray] {
        var trays: [AlborFolderTray] = []
        var started: [(folder: Item, x: CGFloat)] = []
        var x: CGFloat = 0
        for place in places where place.state != .gone {
            let wide = width(place)
            if let cell = place.cell {
                switch cell.kind {
                case .folder(let open):
                    if open, place.state == .shown { started.append((cell.item, x)) } else {
                        trays.append(AlborFolderTray(folder: cell.item, spaceID: spaceID, open: false, frame: (x, wide)))
                    }
                case .end:
                    if let start = started.popLast() {
                        let end = x - AlborTopTabsMetrics.tabGap
                        trays.append(AlborFolderTray(folder: start.folder, spaceID: spaceID, open: true, frame: (start.x, end - start.x)))
                    }
                case .tab, .split: break
                }
            }
            x += wide + AlborTopTabsMetrics.tabGap
        }
        return trays
    }

    /// The dragged tab's own view stays in the row, unseen, since the drag runs from it.
    @ViewBuilder
    private func draggable(_ place: Place, at index: Int, menu: TabMenuContext, zone: DropZoneID?, width: CGFloat,
                           isTarget: Bool = false) -> some View {
        if let cell = place.cell, !cell.isEnd, let zone {
            tab(cell, menu: menu, zone: zone, slot: slot(index, cell.item), width: width, isTarget: isTarget, gone: place.state == .gone)
                .opacity(place.state == .shown ? 1 : place.state == .lifted ? 0.3 : 0)      // the sidebar's 0.3
        } else {
            Color.clear.frame(width: width, height: NookDesign.Tab.height).transition(.identity)
        }
    }

    /// The saved place for a slot among the open tabs and folders; nil where the tab can't go.
    private func target(_ slot: Int, _ open: [AlborTopCell], _ dragged: UUID?, in spaceID: UUID) -> (parent: Parent, after: UUID?)? {
        AlborAcrossDrag.target(slot: slot, others: open.filter { !$0.belongs(to: dragged) }.map(\.stop),
                               section: .tabs(spaceID: spaceID), dragged: dragged.flatMap { tabs.item($0) }) { tabs.item($0) }
    }

    private func drop(_ id: UUID, at position: DropPosition, kept: [Item], open: [AlborTopCell]) {
        guard case .favorites(let spaceID) = position.zone else {
            guard case .section(.tabs(let spaceID)) = position.zone else { return }
            let place: (parent: Parent, after: UUID?)
            if let folder = position.folder {
                // As in the sidebar: it opens, with the tab first.
                if !tabs.isOpen(folder: folder) { tabs.toggleFolder(folder) }
                place = (.folder(itemID: folder), nil)
            } else {
                guard open.firstIndex(where: { $0.shows(id) }) != position.index,
                      let found = target(position.index, open, id, in: spaceID) else { return }
                place = found
            }
            // The panes of a split stay together.
            var together = [id]
            if case .split(let panes) = open.first(where: { $0.shows(id) })?.kind,
               !kept.contains(where: { pinned in panes.contains { $0.id == pinned.id } }) {
                together = panes.map(\.id)
            }
            return land(id) {
                var after = place.after
                for item in together {
                    tabs.move(item, to: place.parent, after: after)
                    after = item
                }
            }
        }
        guard kept.firstIndex(where: { $0.id == id }) != position.index else { return }
        // It becomes a favourite (owner, 22 Dec 2026). Favourites come first in the row, so only a
        // place after a pinned tab makes it one of the pinned.
        let others = kept.filter { $0.id != id }
        let previous = position.index > 0 ? others[min(position.index, others.count) - 1] : nil
        let parent: Parent = previous.map { if case .pinned = $0.parent { $0.parent } else { .favorites(spaceID: spaceID) } }
            ?? .favorites(spaceID: spaceID)
        land(id) { tabs.move(id, to: parent, after: previous?.id) }
    }

    /// Tabs chosen together land together, as in the sidebar.
    private func land(_ id: UUID, _ move: () -> Void) {
        let group = tabs.selectedItems(in: windowState)
        guard group.contains(id) else { return move() }
        tabs.dropGroup(group, dragged: id, drop: move)
        windowState.multiSelection.clear()
    }

    private func scroller(_ places: [Place], scrolls: Bool, origin: Binding<CGFloat>, trays: [AlborFolderTray],
                          @ViewBuilder content: () -> some View) -> some View {
        let content = content()
        let free = places.firstIndex { $0.state == .free }
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AlborTopTabsMetrics.tabGap) { content }
                    .background(alignment: .leading) {
                        ZStack(alignment: .leading) { ForEach(trays, id: \.folder.id) { $0 } }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.rowSpace)).minX } action: { origin.wrappedValue = $0 }
            }
            // A tab dragged to the edge brings the next one into sight, and so on along the row.
            .onChange(of: free) { old, new in
                guard scrolls, let new, let old, old != new else { return }
                let next = new > old ? new + 1 : new - 1
                guard places.indices.contains(next) else { return }
                withAnimation(NookDesign.Motion.standard) { reader.scrollTo(places[next].id) }
            }
            .scrollDisabled(!scrolls)
            // Tabs coming from a wider row start past this one's end.
            .scrollClipDisabled(!scrolls)
            // The open tab is always in sight.
            .onAppear { if let id = places.first(where: { $0.cell?.shows(windowState.selectedItemID) == true })?.id { reader.scrollTo(id) } }
            .onChange(of: windowState.selectedItemID) { _, id in
                guard let place = places.first(where: { $0.cell?.shows(id) == true }) else { return }
                withAnimation(NookDesign.Motion.standard) { reader.scrollTo(place.id) }
            }
        }
    }

    /// The place a tab has in its row, favourites first, so none crosses another: the same place in two spaces is one shape while they melt.
    /// Otherwise a tab is only itself, so closing one doesn't pass its shape on to the next.
    private func slot(_ index: Int, _ item: Item) -> String {
        melting ? "place-\(index)" : item.id.uuidString
    }

    private func moveSurface(to cell: AlborTopCell, _ frame: CGRect) {
        guard melting, cell.shows(windowState.selectedItemID), frame != surface else { return }
        withAnimation(AlborTopTabsMetrics.melt) { surface = frame }
    }

    private func tab(_ cell: AlborTopCell, menu: TabMenuContext, zone: DropZoneID, slot: String, width: CGFloat, isTarget: Bool, gone: Bool) -> some View {
        content(of: cell, menu: menu, zone: zone, isTarget: isTarget)
            .matchedGeometryEffect(id: slot, in: slots)
            // Its width is `TabReveal`'s, so an opening tab really is as narrow as it looks.
            .frame(idealWidth: width, maxWidth: width)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.rowSpace)) } action: { frame in
                if case .split(let panes) = cell.kind {
                    for pane in panes { frames.byItem[pane.id] = frame }
                } else {
                    frames.byItem[cell.item.id] = frame
                }
                moveSurface(to: cell, frame)
            }
            .id(cell.id)
            .transition(.modifier(active: TabReveal(width: width, shown: 0), identity: TabReveal(width: width, shown: 1, gone: gone))
                .combined(with: .opacity))
    }

    @ViewBuilder
    private func content(of cell: AlborTopCell, menu: TabMenuContext, zone: DropZoneID, isTarget: Bool) -> some View {
        if case .split(let panes) = cell.kind {
            SplitTabRow(panes: panes, zoneID: zone)
        } else {
            let item = cell.item
            let group = windowState.multiSelection.contains(item.id) ? tabs.selectedItems(in: windowState) : []
            NookDragSourceView(
                item: NookDragItem(tabId: item.id, title: tabs.title(for: item),
                                   urlString: tabs.currentURL(for: item)?.absoluteString ?? "",
                                   count: group.contains(item.id) ? group.count : nil),
                icon: item.isFolder ? Image(systemName: "folder.fill") : tabs.session(for: item.id)?.favicon,
                zoneID: zone, manager: dragSession
            ) {
                if item.isFolder {
                    TabFolderView(item: item, spaceID: shownSpace ?? windowState.spaceID ?? windowState.id, isDropTarget: isTarget)
                        .accessibilityValue(tabs.isOpen(folder: item.id) ? "Open" : "Closed")
                } else {
                    SpaceTab(item: item, menuContext: menu)
                }
            }
            .modifier(AlborTopCard(item: item))
        }
    }

    /// A favourite is a square of the tab's height, wider while it has a speaker to show.
    private func keptWidth(_ item: Item) -> CGFloat {
        let session = tabs.session(for: item.id)
        let sounds = session.map { $0.hasAudioContent || $0.hasPlayingAudio || $0.isAudioMuted } ?? false
        return NookDesign.Tab.height + (sounds ? AlborTopTabsMetrics.soundWidth : 0)
    }

    private var newTabButton: some View {
        Button { AlborNewTab.open(in: windowState, tabs: tabs) } label: {
            Label { Text("New Tab") } icon: { AlborIcon(.plus) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyleAlbor())
        .foregroundStyle(.secondary)
        .alborHelp("New Tab", .newTab)
    }

    /// The space whose tabs these are, before them.
    private var spaceMenu: some View {
        let current = windowState.spaceID.flatMap { tabs.space($0) }
        return Menu {
            ForEach(spaces) { space in
                Button { tabs.setSpace(space.id, in: windowState) } label: {
                    if space.id == current?.id { Label(space.name, systemImage: "checkmark") } else { Text(space.name) }
                }
            }
            Divider()
            // The Settings page, as the sidebar's own menu does.
            Button("Edit Space…", systemImage: "gearshape") { browserManager.openSettings(tab: .spaces) }
            Button("New Space…", systemImage: "plus") {
                withAnimation(NookDesign.Motion.standard) { windowState.spaceDraftTheme = .randomPreset() }
            }
        } label: {
            Group {
                if let current { SpaceIcon(current.icon).font(.system(size: 13, weight: .medium)) }
                else { AlborIcon(.chevronDown, size: 13) }
            }
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 28)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        }
        .menuStyle(.button)
        .buttonStyle(NookIconButtonStyleAlbor())
        .menuIndicator(.hidden)
        .fixedSize()
        .help(current.map { "Space: \($0.name)" } ?? "Spaces")
        .accessibilityLabel(current.map { "Space: \($0.name)" } ?? "Spaces")
        // The sidebar's own Create a Space. Closing it any way but Create puts the colour back.
        .popover(isPresented: Binding(get: { makingSpace }, set: { if !$0 { windowState.spaceDraftTheme = nil } }), arrowEdge: .bottom) {
            SpaceCreationSidebar()
                .padding(.horizontal, NookDesign.Spacing.lg - NookDesign.Spacing.sidebarInset)   // its own 6 is the sidebar's
                .padding(.bottom, NookDesign.Spacing.xs)
                .frame(width: 300)
                .fixedSize(horizontal: false, vertical: true)
                // Named colours: in a popover the system's vibrant greys turn line icons into boxes.
                .foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor), Color(nsColor: .tertiaryLabelColor))
        }
    }
}

/// Folders have no card, as in the sidebar.
private struct AlborTopCard: ViewModifier {
    let item: Item
    func body(content: Content) -> some View {
        if item.isFolder { content } else { content.alborTabCardSource(item.id, placement: .below) }
    }
}

/// A tab opening or closing: its width goes with the tabs beside it and the +, which would cross its
/// name if it were there at full width from the start.
private struct TabReveal: ViewModifier {
    let width: CGFloat
    let shown: CGFloat
    /// Takes no room, not even its gap. Here because SwiftUI puts a transition around everything else,
    /// so a narrower frame inside it changes nothing.
    var gone = false

    func body(content: Content) -> some View {
        content
            .frame(width: gone ? 0 : width * shown, alignment: .leading)
            .clipShape(Edge(width: width, shown: shown))
            .padding(.trailing, gone ? -AlborTopTabsMetrics.tabGap : 0)
    }

    /// The part that shows, with the tab's corners. The row no longer lays out a closing tab, which
    /// keeps its last size, so the cut has to do the shrinking.
    private struct Edge: Shape {
        let width: CGFloat
        var shown: CGFloat
        var animatableData: CGFloat {
            get { shown }
            set { shown = newValue }
        }

        func path(in rect: CGRect) -> Path {
            // A resting tab keeps its shadow and glass edge.
            guard shown < 0.995 else { return Path(rect.insetBy(dx: -24, dy: -24)) }
            let inset = NookDesign.Tab.verticalInset
            return NookDesign.Radius.shape(NookDesign.Tab.radius).path(in: CGRect(
                x: rect.minX, y: rect.minY + inset, width: max(0, width * shown), height: max(0, rect.height - inset * 2)))
        }
    }
}
