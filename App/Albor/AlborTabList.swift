// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTabList.swift
//  Albor
//
//  The button at the end of the top tab row, shown once the tabs no longer fit: a searchable list
//  of this space's tabs, and on a search also pins, favourites and the other spaces' tabs.
//  The highlighted tab's picture (the Control-Tab switcher's, as on the tab card) is drawn in a
//  panel of its own beside the popover, so the list never moves or resizes for it.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct AlborTabListButton: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    /// The row's, which keeps the button while its list is open: closing tabs there can make the rest fit.
    @Binding var showsList: Bool

    var body: some View {
        Button { showsList.toggle() } label: {
            Label { Text("All Tabs") } icon: { AlborIcon(.chevronDown) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyleAlbor())
        .foregroundStyle(.secondary)
        .help("All Tabs")
        .popover(isPresented: $showsList, arrowEdge: .bottom) {
            AlborTabList(isPresented: $showsList)
                .environmentObject(browserManager)
                .environment(windowState)
        }
    }
}

private enum AlborTabListMetrics {
    static let width: CGFloat = 300
    static let row: CGFloat = NookDesign.Size.row                              // 32
    static let search: CGFloat = 44                                           // the tab row's height
    static let inset: CGFloat = NookDesign.Spacing.md                          // 8
    static let rowRadius: CGFloat = NookDesign.Radius.xl - inset               // 8, concentric
    static let visibleRows = 12
}

private struct AlborTabListEntry: Identifiable {
    let item: Item
    /// Set for a tab of another space.
    let space: SpaceRecord?
    var id: UUID { item.id }
}

/// A bookmark or a page from the history, which Add opens in a pane of its own.
private struct AlborTabListPlace: Identifiable {
    let id: UUID
    let title: String
    let url: URL
    let icon: AlborIconName
}

struct AlborTabList: View {
    @Binding var isPresented: Bool
    /// Set in split view's Add (AlborSplitHeader): picks a tab for a new pane, or nil for a new page,
    /// rather than going to it. Only this space's tabs, less the panes there are; on a search also bookmarks
    /// and the history.
    var adding: ((UUID?) -> Void)? = nil
    /// With `adding`, from a tab's card: the tab the pick goes beside, which need not be the one you're on.
    var beside: UUID? = nil
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @State private var query = ""
    @State private var highlight: UUID?
    @State private var hovered: UUID?
    @State private var places: [AlborTabListPlace] = []
    @State private var closeHovered = false
    /// Rows scrolled under a resting pointer must not take the highlight from the keyboard.
    @State private var pointer = NSEvent.mouseLocation
    @State private var picture = AlborTabListPicture()
    @FocusState private var searching: Bool

    private var tabs: TabsController { browserManager.tabs }
    /// The highlight on "New page", which is no tab.
    private static let newPage = UUID()
    private var offersNewPage: Bool { adding != nil && query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let entries = self.entries
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                searchField(reader)
                // Smart Search's rule under its field: one card, not a box in a box.
                Rectangle()
                    .fill(NookDesign.Surface.hairline)
                    .frame(height: 0.5)
                if offersNewPage {
                    newPageRow
                        .padding([.horizontal, .top], AlborTabListMetrics.inset)
                }
                Group {
                    if entries.isEmpty, offersNewPage {
                        Color.clear.frame(height: 0)
                    } else if entries.isEmpty, !places.isEmpty {
                        Color.clear.frame(height: 0)
                    } else if entries.isEmpty {
                        Text("No tabs found")
                            .font(NookDesign.Font.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: AlborTabListMetrics.row)
                    } else {
                        list(entries)
                    }
                }
                .padding(AlborTabListMetrics.inset)
                if !places.isEmpty {
                    VStack(spacing: NookDesign.Spacing.rowGap) { ForEach(places) { placeRow($0) } }
                        .padding([.horizontal, .bottom], AlborTabListMetrics.inset)
                }
            }
            .frame(width: AlborTabListMetrics.width)
            .task(id: query) { await findPlaces() }
            .background(AlborTabListAnchor(picture: picture))
            // Calms the page showing through; past the edges so the popover's arrow has it too.
            .background(NookDesign.Surface.windowBackground.opacity(0.6).padding(-40))
            .onAppear {
                highlight = firstHighlight(in: entries)
                // The popover's window takes keys only after this pass.
                DispatchQueue.main.async {
                    searching = true
                    if let highlight { reader.scrollTo(highlight, anchor: .center) }
                }
            }
            .onChange(of: query) {
                picture.leave()
                pointer = NSEvent.mouseLocation
                highlight = firstHighlight(in: self.entries)
                if let highlight { reader.scrollTo(highlight) }
            }
        }
        .onDisappear { picture.leave() }
    }

    // MARK: Contents

    /// Every tab in the row's order, whether its folder is open or not.
    private func flatten(_ items: [Item]) -> [Item] {
        items.flatMap { ($0.isFolder ? [] : [$0]) + flatten(tabs.children(of: .folder(itemID: $0.id))) }
    }

    private var entries: [AlborTabListEntry] {
        let words = Self.folded(query).split(whereSeparator: \.isWhitespace)
        let current = windowState.spaceID
        let open = current.map { id in
            flatten(tabs.children(of: .pinned(spaceID: id)).filter(\.isFolder) + tabs.children(of: .tabs(spaceID: id)))
        } ?? []
        if adding != nil {
            // A tab outside the split can still join it, beside any of its pages.
            let panes = beside.map { windowState.split?.contains($0) == true } ?? true ? windowState.split : nil
            let kept = current.map { flatten(tabs.favorites(of: $0)) + flatten(tabs.children(of: .pinned(spaceID: $0))) } ?? []
            let shown = Set(open.map(\.id))
            return (open + kept.filter { !shown.contains($0.id) })
                .filter { $0.id != beside && panes?.contains($0.id) != true && matches($0, words) }
                .map { AlborTabListEntry(item: $0, space: nil) }
        }
        guard !words.isEmpty else { return open.map { AlborTabListEntry(item: $0, space: nil) } }

        func kept(_ id: UUID) -> [Item] {
            flatten(tabs.favorites(of: id)) + flatten(tabs.children(of: .pinned(spaceID: id)))
        }
        let shown = Set(open.map(\.id))
        var all = (open + (current.map(kept) ?? []).filter { !shown.contains($0.id) }).map { AlborTabListEntry(item: $0, space: nil) }
        // A private window's switchable spaces are its own, so a search never leaves it.
        for space in tabs.switchableSpaces(for: windowState) where space.id != current && !space.isAgent {
            let items = flatten(tabs.children(of: .tabs(spaceID: space.id))) + kept(space.id)
            all += items.map { AlborTabListEntry(item: $0, space: space) }
        }
        return all.filter { matches($0.item, words) }
    }

    private func matches(_ item: Item, _ words: [Substring]) -> Bool {
        let address = tabs.currentURL(for: item)?.absoluteString ?? ""
        let text = Self.folded("\(tabs.title(for: item)) \(address) \(address.removingPercentEncoding ?? "")")
        return words.allSatisfy { text.contains($0) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private func firstHighlight(in entries: [AlborTabListEntry]) -> UUID? {
        // From another tab's card, the tab you're on is the likely one.
        if beside != nil, offersNewPage, let open = windowState.selectedItemID, entries.contains(where: { $0.id == open }) { return open }
        if offersNewPage { return Self.newPage }
        if query.trimmingCharacters(in: .whitespaces).isEmpty,
           let open = windowState.selectedItemID, entries.contains(where: { $0.id == open }) {
            return open
        }
        return entries.first?.id
    }

    // MARK: Search

    /// Straight on the panel, as in Smart Search, its icon and text in line with the rows' (owner,
    /// 22 Dec 2026: the boxed field didn't look cohesive).
    private func searchField(_ reader: ScrollViewProxy) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(.search)
                // A plain colour: in a popover `.secondary` is vibrant, which draws a Canvas as a box.
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            TextField(adding == nil ? "Search tabs" : "Search tabs, bookmarks and history", text: $query)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.body)
                .focused($searching)
                .onSubmit {
                    if highlight == Self.newPage { return addNewPage() }
                    if let entry = entries.first(where: { $0.id == highlight }) { open(entry) }
                    else if let place = places.first(where: { $0.id == highlight }) ?? places.first { open(place) }
                }
                .onKeyPress(.downArrow) { move(1, reader) }
                .onKeyPress(.upArrow) { move(-1, reader) }
                .onExitCommand { isPresented = false }
            if !query.isEmpty {
                Button { query = "" } label: {
                    AlborIcon(.circleX, size: 14, filled: true).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .contentShape(AlborHitArea())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, AlborTabListMetrics.inset + NookDesign.Spacing.rowPadding)
        .frame(height: AlborTabListMetrics.search)
        .contentShape(Rectangle())
        .onTapGesture { searching = true }
    }

    private func move(_ step: Int, _ reader: ScrollViewProxy) -> KeyPress.Result {
        let ids = (offersNewPage ? [Self.newPage] : []) + entries.map(\.id) + places.map(\.id)
        guard !ids.isEmpty else { return .handled }
        let index = ids.firstIndex { $0 == highlight }
        let next = ids[min(ids.count - 1, max(0, index.map { $0 + step } ?? 0))]
        pointer = NSEvent.mouseLocation
        highlight = next
        reader.scrollTo(next)
        picture.show(tabs.session(for: next)?.switcherSnapshot)
        return .handled
    }

    // MARK: Rows

    private func list(_ entries: [AlborTabListEntry]) -> some View {
        let shown = min(entries.count, AlborTabListMetrics.visibleRows)
        let gap = NookDesign.Spacing.rowGap
        return ScrollView {
            LazyVStack(spacing: gap) {
                ForEach(entries) { entry in
                    row(entry).id(entry.id)
                }
            }
        }
        .frame(height: CGFloat(shown) * AlborTabListMetrics.row + CGFloat(shown - 1) * gap)
        .onHoverTracking { if !$0 { picture.leave() } }
    }

    private var newPageRow: some View {
        let shape = NookDesign.Radius.shape(AlborTabListMetrics.rowRadius)
        return Button(action: addNewPage) {
            HStack(spacing: NookDesign.Spacing.md) {
                AlborIcon(.plus).frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                Text("New page").font(NookDesign.Font.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(nsColor: .labelColor))   // not `.primary`: see `searchField`
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: AlborTabListMetrics.row)
            .background(shape.fill(highlight == Self.newPage ? NookDesign.Surface.selection : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHoverTracking { inside in
            guard inside else { return }
            pointer = NSEvent.mouseLocation
            highlight = Self.newPage
            picture.leave()
        }
    }

    private func findPlaces() async {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard adding != nil, !words.isEmpty else { places = []; return }
        // A page open in a tab is in the list already.
        let open = Set(entries.compactMap { tabs.currentURL(for: $0.item) })
        var found = AlborBookmarkStore.shared.search(words, in: windowState.spaceID, limit: 4).compactMap { mark in
            mark.url.map { AlborTabListPlace(id: mark.id, title: mark.title, url: $0, icon: .bookmark) }
        }.filter { !open.contains($0.url) }
        if !windowState.isIncognito {
            let past = await browserManager.historyManager.searchHistory(query: words, limit: 12).entries
            guard !Task.isCancelled else { return }
            for entry in past where found.count < 8 && !open.contains(entry.url) && !found.contains(where: { $0.url == entry.url }) {
                found.append(AlborTabListPlace(id: entry.id, title: entry.title.isEmpty ? entry.url.absoluteString : entry.title, url: entry.url, icon: .clock))
            }
        }
        places = found
        if highlight == nil || !(entries.map(\.id) + found.map(\.id)).contains(highlight!) { highlight = firstHighlight(in: entries) ?? found.first?.id }
    }

    private func placeRow(_ place: AlborTabListPlace) -> some View {
        let shape = NookDesign.Radius.shape(AlborTabListMetrics.rowRadius)
        return Button { open(place) } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                HistoryFavicon(url: place.url).clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                Text(place.title).font(NookDesign.Font.body).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AlborIcon(place.icon, size: 14).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: AlborTabListMetrics.row)
            .background(shape.fill(highlight == place.id ? NookDesign.Surface.selection : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(place.title), \(place.icon == .bookmark ? "bookmark" : "history")")
        .onHoverTracking { inside in
            let now = NSEvent.mouseLocation
            guard inside, now != pointer else { return }
            pointer = now
            highlight = place.id
            picture.leave()
        }
    }

    private func open(_ place: AlborTabListPlace) {
        picture.leave()
        isPresented = false
        if let beside { tabs.select(beside, in: windowState) }
        browserManager.splitManager.add(place.url, title: place.title, in: windowState)
    }

    private func addNewPage() {
        picture.leave()
        isPresented = false
        adding?(nil)
    }

    private func row(_ entry: AlborTabListEntry) -> some View {
        let item = entry.item
        let session = tabs.session(for: item.id)
        let title = tabs.title(for: item)
        let isOpen = windowState.selectedItemID == item.id
        let unloaded = session?.isUnloaded ?? true
        // As in the sidebar: a pinned or favourite page is unloaded, never deleted from here.
        let synced = tabs.isSynced(item.id)
        let closes = adding == nil && hovered == item.id && !(synced && unloaded)
        let shape = NookDesign.Radius.shape(AlborTabListMetrics.rowRadius)

        return Button { open(entry) } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    .opacity(unloaded ? NookDesign.Surface.unloadedOpacity : 1)
                Text(title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let space = entry.space {
                    Text(space.name)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, NookDesign.Spacing.rowPadding)
            .padding(.trailing, NookDesign.Spacing.rowPadding
                     + (closes ? NookDesign.Size.rowButton + NookDesign.Spacing.xs : 0))
            .frame(height: AlborTabListMetrics.row)
            // The picked row has the tabs' highlight; the tab you're on, when it isn't picked, a faint one.
            .background(shape.fill(highlight == item.id ? NookDesign.Surface.selection
                                   : isOpen ? NookDesign.Surface.fill : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.space.map { "\(title), \($0.name)" } ?? title)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        // Beside the row's button, not inside it, so closing doesn't also open the tab.
        .overlay(alignment: .trailing) {
            if closes { closeButton(item.id, unload: synced) }
        }
        .onHoverTracking { inside in
            if inside {
                hovered = item.id
                let now = NSEvent.mouseLocation
                guard now != pointer else { return }
                pointer = now
                highlight = item.id
                picture.rest(on: tabs.session(for: item.id)?.switcherSnapshot)
            } else if hovered == item.id {
                hovered = nil
            }
        }
    }

    private func closeButton(_ id: UUID, unload: Bool) -> some View {
        Button {
            picture.leave()
            if unload {
                tabs.unload(id)
            } else {
                // The highlight stays at the same place in the list.
                let index = entries.firstIndex { $0.id == id } ?? 0
                tabs.remove(id)
                let left = entries
                if highlight == id { highlight = left.isEmpty ? nil : left[min(index, left.count - 1)].id }
            }
            HoverResync.request(after: NookDesign.Motion.tabCloseDuration)
        } label: {
            AlborIcon(unload ? .minus : .close, size: 13)
                .foregroundStyle(Color(nsColor: .labelColor))   // not `.primary`: see `searchField`
                .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                .background(closeHovered ? NookDesign.Surface.fillPressed : .clear)
                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                .contentShape(AlborHitArea())
        }
        .buttonStyle(.plain)
        .help(unload ? "Put to Sleep" : "Close")
        .accessibilityLabel(unload ? "Put to Sleep" : "Close")
        .onHoverTracking { closeHovered = $0 }
        .onDisappear { closeHovered = false }
        .padding(.trailing, NookDesign.Spacing.sm)
    }

    private func open(_ entry: AlborTabListEntry) {
        picture.leave()
        isPresented = false
        if let adding { return adding(entry.id) }
        if let space = entry.space { tabs.setSpace(space.id, in: windowState) }
        tabs.select(entry.id, in: windowState)
    }
}

// MARK: - Picture

/// A click-through panel to the left of the popover, level with its top. Outside the popover, it
/// can come and go without the list moving under the pointer.
@MainActor
private final class AlborTabListPicture {
    /// The popover's content, to place the panel against.
    weak var anchor: NSView?
    private var panel: NSPanel?
    private var pending: Task<Void, Never>?
    /// Past the first rest: the next row's picture comes at once.
    private var warm = false

    private static let restDelay: Duration = .milliseconds(350)

    func rest(on image: NSImage?) {
        pending?.cancel()
        guard !warm else { return present(image) }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            self?.show(image)
        }
    }

    func show(_ image: NSImage?) {
        pending?.cancel()
        warm = true
        present(image)
    }

    func leave() {
        pending?.cancel()
        warm = false
        remove()
    }

    private func remove() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func present(_ image: NSImage?) {
        guard let image, let anchor, let window = anchor.window, window.isVisible else { return remove() }
        let view = AlborTabListPictureView(image: image)
        let panel = self.panel ?? makePanel()
        if let host = panel.contentView as? NSHostingView<AlborTabListPictureView> {
            host.rootView = view
        } else {
            panel.contentView = NSHostingView(rootView: view)
        }
        let size = AlborTabListPictureView.size
        let list = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        var x = list.minX - AlborTabCardMetrics.gap - size.width
        if x < screen.minX { x = list.maxX + AlborTabCardMetrics.gap }   // no room on the left
        panel.setFrame(NSRect(x: x, y: max(screen.minY, list.maxY - size.height),
                              width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        panel.appearance = window.effectiveAppearance
        panel.level = window.level
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true   // the window's own: a drawn one would be cut at the panel's edge
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        self.panel = panel
        return panel
    }
}

/// The tab card's thumbnail on its own, at the card's metrics.
private struct AlborTabListPictureView: View {
    let image: NSImage

    static let size = CGSize(width: AlborTabCardMetrics.width,
                             height: AlborTabCardMetrics.thumbnailHeight + 2 * AlborTabCardMetrics.inset)

    var body: some View {
        let outer = NookDesign.Radius.shape(AlborTabCardMetrics.radius)
        let inner = NookDesign.Radius.shape(AlborTabCardMetrics.innerRadius)
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: AlborTabCardMetrics.width - 2 * AlborTabCardMetrics.inset,
                   height: AlborTabCardMetrics.thumbnailHeight, alignment: .top)
            .clipShape(inner)
            .overlay(inner.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
            .padding(AlborTabCardMetrics.inset)
            .nookFloatingSurface(in: outer)
            .accessibilityHidden(true)
    }
}

private struct AlborTabListAnchor: NSViewRepresentable {
    let picture: AlborTabListPicture

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        picture.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { picture.anchor = view }
}
