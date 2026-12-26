// Licensed under GPL-3.0. See LICENSE.
//
//  AlborBookmarkCard.swift
//  Albor
//
//  The address field's star and the ⌘D card (docs/albor/bookmarks-spec.md, card A "classic"):
//  ⌘D or a click on an empty star saves the page to the space's bookmarks and opens the card;
//  on a saved page (gold star) it opens the card to rename, refile or remove it.
//
//  Spacing: the star is a button inside the field, 28 pt (24 in the top-tabs field), r12/r10,
//  as the field's other buttons. Card: 300 wide, 12 padding, 32 pt controls and buttons (r12), 8 between
//  controls, 12 between the title, the fields and the buttons.
//

import AppKit
import NookDesign
import NookSettings
import NookUI
import NookWeb
import SwiftUI

extension Notification.Name {
    /// ⌘D in a window: the object is that window's id.
    static let alborBookmarkPage = Notification.Name("AlborBookmarkPage")
}

struct AlborBookmarkStar: View {
    var size: CGFloat = 28
    @Environment(\.alborSpaceTint) private var starTint   // Albor: saved star in the space colour

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var hovering = false

    /// Albor (owner, 6 Dec 2026): the card is an in-window glass panel, like the site menu.
    private var cardFor: UUID? {
        get { AlborWindowUI.of(windowState.id).bookmarkCardID }
        nonmutating set { AlborWindowUI.of(windowState.id).bookmarkCardID = newValue }
    }

    private var store: AlborBookmarkStore { .shared }

    private var page: (url: URL, title: String)? {
        guard let session = browserManager.tabs.selectedSession(in: windowState) else { return nil }
        let url = session.url
        guard url.scheme == "http" || url.scheme == "https" else { return nil }
        return (url, session.title)
    }

    private var saved: AlborBookmark? {
        guard let page else { return nil }
        return store.bookmark(for: page.url, in: windowState.bookmarkSpaceID)
    }

    var body: some View {
        if page != nil {
            let isSaved = saved != nil
            Button(action: toggleCard) {
                AlborIcon(.star, size: size > 26 ? 14 : 13, filled: isSaved)
                    .foregroundStyle(isSaved ? (starTint.map { NookDesign.Surface.readable($0) } ?? NookDesign.Surface.dawn) : Color.secondary)
                    .frame(width: size, height: size)
                    .background(NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius).fill(hovering ? NookDesign.Surface.fill : .clear))
                    .contentShape(NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .alborHelp(isSaved ? "Edit bookmark" : "Bookmark this page", .bookmarkPage)
            .anchorPreference(key: AlborBookmarkAnchorKey.self, value: .bounds) { $0 }
            .onReceive(NotificationCenter.default.publisher(for: .alborBookmarkPage)) { note in
                guard note.object as? UUID == windowState.id else { return }
                toggleCard()
            }
        }
    }

    /// Saves the page if it isn't saved yet, then shows the card; a second press closes it.
    private func toggleCard() {
        if cardFor != nil { cardFor = nil; return }
        guard let page, let space = windowState.bookmarkSpaceID else { return }
        let old = saved
        let mark = old ?? store.addLink(title: page.title, url: page.url, in: space)
        AlborWindowUI.of(windowState.id).bookmarkIsNew = old == nil
        cardFor = mark.id
    }
}

/// Card A: name, folder, Remove / Done.
struct AlborBookmarkCard: View {
    let bookmarkID: UUID
    let spaceID: UUID
    let isNew: Bool
    let onClose: () -> Void

    @Environment(\.alborSpaceTint) private var spaceTint
    @Environment(\.alborSpaceAccent) private var spaceAccent
    @State private var name = ""
    @State private var newFolderName = ""
    @State private var makingFolder = false
    @FocusState private var nameFocused: Bool

    private var store: AlborBookmarkStore { .shared }
    private var mark: AlborBookmark? { store.records[bookmarkID] }

    var body: some View {
        // Refined (owner, 25 Dec 2026): one title; the names of the fields sit quietly beside them, on one
        // column; no line over the buttons. 12 around and between the parts, 8 between the two fields.
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            HStack(spacing: NookDesign.Spacing.md) {
                AlborIcon(.star, size: 14, filled: true).foregroundStyle(NookDesign.Surface.readable(spaceTint ?? NookDesign.Surface.dawn))
                Text(isNew ? "Bookmark saved" : "Edit bookmark")
            }
            .font(NookDesign.Font.title)

            VStack(spacing: NookDesign.Spacing.md) {
                field("Name") {
                    TextField("Name", text: $name)
                        .textFieldStyle(.plain)
                        .focused($nameFocused)
                        .onSubmit(done)
                        .modifier(CardControl())
                }

                field("Folder") {
                    if makingFolder {
                        HStack(spacing: NookDesign.Spacing.sm) {
                            TextField("New folder", text: $newFolderName)
                                .textFieldStyle(.plain)
                                .onSubmit(makeFolder)
                                .modifier(CardControl())
                            Button("Add", action: makeFolder).buttonStyle(CardButton(primary: false))
                        }
                    } else {
                        Menu {
                            Button("Bookmarks") { store.move(bookmarkID, to: nil, in: spaceID) }
                            ForEach(folders(), id: \.id) { folder in
                                Button(String(repeating: "    ", count: folder.depth) + folder.title) {
                                    store.move(bookmarkID, to: folder.id, in: spaceID)
                                }
                            }
                            Divider()
                            Button("New Folder…") { makingFolder = true }
                        } label: {
                            HStack(spacing: NookDesign.Spacing.md) {
                                AlborIcon(.folderClosed, size: 14)
                                Text(folderTitle).lineLimit(1)
                                Spacer(minLength: 0)
                                AlborIcon(.chevronsUpDown, size: 12).foregroundStyle(.secondary)
                            }
                            .modifier(CardControl(hoverable: true))
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: NookDesign.Spacing.md) {
                Spacer(minLength: 0)
                Button("Remove") {
                    store.delete(bookmarkID)
                    onClose()
                }
                .buttonStyle(CardButton(primary: false))
                Button("Done", action: done)
                    .buttonStyle(CardButton(primary: true, tint: spaceAccent))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: AlborPanelMetrics.width)
        .onAppear {
            name = mark?.title ?? ""
            nameFocused = true
        }
    }

    /// A field with its name before it. The names share a column, so the fields line up.
    private func field<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Text(name)
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            content()
        }
    }

    private var folderTitle: String {
        guard let parent = mark?.parentID, let folder = store.records[parent], !folder.deleted else { return "Bookmarks" }
        return folder.title
    }

    /// The space's folders, depth first, for the menu.
    private func folders() -> [(id: UUID, title: String, depth: Int)] {
        var out: [(UUID, String, Int)] = []
        func walk(_ parent: UUID?, _ depth: Int) {
            for child in store.children(of: parent, in: spaceID) where child.isFolder {
                out.append((child.id, child.title, depth))
                walk(child.id, depth + 1)
            }
        }
        walk(nil, 0)
        return out.map { (id: $0.0, title: $0.1, depth: $0.2) }
    }

    private func makeFolder() {
        let title = newFolderName.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { makingFolder = false; return }
        let folder = store.addFolder(title: title, in: spaceID, folder: mark?.parentID)
        store.move(bookmarkID, to: folder.id, in: spaceID)
        newFolderName = ""
        makingFolder = false
    }

    private func done() {
        let title = name.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty, title != mark?.title { store.rename(bookmarkID, to: title) }
        onClose()
    }
}

/// A 32 pt soft tile (r12), as the site menu's footer chip.
private struct CardControl: ViewModifier {
    var hoverable = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.md)
        content
            .font(NookDesign.Font.body)
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(height: NookDesign.Size.row)
            .background(hoverable && hovering ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill, in: shape)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(NookDesign.Motion.hover(hovering), value: hovering)
    }
}

/// A 32 pt button (r12): a soft tile, or the main action in the space colour.
private struct CardButton: ButtonStyle {
    let primary: Bool
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        CardButtonBody(configuration: configuration, primary: primary, tint: tint)
    }
}

private struct CardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    let tint: Color?
    @State private var hovering = false

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.md)
        configuration.label
            .font(primary ? NookDesign.Font.label : NookDesign.Font.body)
            .foregroundStyle(primary ? NookDesign.Surface.onAction(accent: tint) : Color.primary)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .frame(height: NookDesign.Size.row)
            .background {
                if primary {
                    shape.fill(NookDesign.Surface.action(accent: tint)).opacity(hovering ? 0.9 : 1)
                } else {
                    shape.fill(configuration.isPressed || hovering ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
                }
            }
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hovering = $0 }
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
            .animation(NookDesign.Motion.hover(hovering), value: hovering)
    }
}

// MARK: - Card panel

/// Where the star sits, so the card can hang off it.
struct AlborBookmarkAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The ⌘D card in the window, as the site menu: glass, its arrow at the star, growing from it.
struct AlborBookmarkCardOverlay: View {
    let anchor: Anchor<CGRect>?

    @Environment(BrowserWindowState.self) private var windowState
    @State private var appeared = false

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }

    var body: some View {
        GeometryReader { proxy in
            if let id = ui.bookmarkCardID, let space = windowState.bookmarkSpaceID, let anchor {
                let star = proxy[anchor]
                let place = AlborPanelMetrics.place(under: star, in: proxy.size)
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }

                    AlborBookmarkCard(bookmarkID: id, spaceID: space, isNew: ui.bookmarkIsNew) { close() }
                        .alborPanelSurface(arrowX: place.arrowX)
                        .fixedSize()
                        .scaleEffect(appeared ? 1 : 0.88, anchor: place.growth)
                        .opacity(appeared ? 1 : 0)
                        .onAppear {
                            withAnimation(NookDesign.Motion.panel) { appeared = true }
                        }
                        .onDisappear { appeared = false }
                        .offset(x: place.origin.x, y: place.origin.y)
                }
                .transition(.opacity)
                .onExitCommand { close() }
                .onChange(of: windowState.selectedItemID) { _, _ in close() }
            }
        }
        .ignoresSafeArea()
    }

    private func close() {
        withAnimation(NookDesign.Motion.panelOut) {
            ui.bookmarkCardID = nil
        }
    }
}

// MARK: - Bookmarks menu

/// The menu bar's list: the space's bookmarks (every space's, one submenu each, when merged),
/// folders as submenus. Picking one opens it in a new tab.
struct AlborBookmarkMenuItems: View {
    let window: BrowserWindowState
    let tabs: TabsController

    private var store: AlborBookmarkStore { .shared }

    var body: some View {
        let spaces = tabs.orderedSpaces.filter { !$0.isAgent }
        if AlborBookmarkStore.isMerged {
            if !spaces.isEmpty { Divider() }
            ForEach(spaces) { space in
                Menu(space.name) { items(nil, in: space.id) }
            }
        } else if let space = window.bookmarkSpaceID, !store.children(of: nil, in: space).isEmpty {
            Divider()
            items(nil, in: space)
        }
    }

    private func items(_ parent: UUID?, in space: UUID) -> AnyView {
        AnyView(ForEach(store.children(of: parent, in: space)) { mark in
            if mark.isFolder {
                Menu(mark.title) { items(mark.id, in: space) }
            } else if let url = mark.url {
                Button(mark.title) { tabs.open(url: url, in: window, placement: .newTab) }
            }
        })
    }
}

// MARK: - Bookmarks bar visibility

/// Settings › Appearance and ⇧⌘B: the bar shows once the space has bookmarks, unless hidden.
enum AlborBookmarksBar {
    static let hiddenKey = "albor.bookmarks.barHidden"
    static var isHidden: Bool {
        get { UserDefaults.standard.bool(forKey: hiddenKey) }
        set { UserDefaults.standard.set(newValue, forKey: hiddenKey) }
    }
}

// MARK: - Bookmarks bar

/// The bookmarks bar (spec option 1): each bookmark as its site icon and name, folders as menus,
/// what doesn't fit under ». 28 pt tall, 24 pt items (r10, concentric in the bar's 2 pt inset).
/// A click opens in this tab, ⌘-click in a new one.
struct AlborBookmarksBarView: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    /// Settings › Appearance › Icons only on the bookmarks bar.
    @AppStorage(AlborPrefs.Key.bookmarksIconsOnly) private var iconsOnly = false

    static let height: CGFloat = 28
    static let item: CGFloat = 24
    static let gap: CGFloat = 2
    static let overflowWidth: CGFloat = 28

    var body: some View {
        let marks = windowState.bookmarkSpaceID.map { AlborBookmarkStore.shared.children(of: nil, in: $0) } ?? []
        GeometryReader { geo in
            let split = fit(marks, in: geo.size.width)
            HStack(spacing: Self.gap) {
                ForEach(split.shown) { mark in AlborBookmarkChip(mark: mark, iconsOnly: iconsOnly) }
                Spacer(minLength: 0)
                if !split.hidden.isEmpty {
                    Menu {
                        ForEach(split.hidden) { mark in AlborBookmarkMenuEntry(mark: mark) }
                    } label: {
                        Text("»").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: Self.overflowWidth, height: Self.item)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More bookmarks")
                }
            }
            .padding(.horizontal, Self.gap)
            .frame(height: Self.height)
        }
        .frame(height: Self.height)
    }

    /// The bookmarks that fit in `width`, in order; the rest go under ».
    private func fit(_ marks: [AlborBookmark], in width: CGFloat) -> (shown: [AlborBookmark], hidden: [AlborBookmark]) {
        let room = width - Self.gap * 2
        var used: CGFloat = 0
        for (index, mark) in marks.enumerated() {
            let w = AlborBookmarkChip.width(for: mark, iconsOnly: iconsOnly) + (index > 0 ? Self.gap : 0)
            let reserve = index < marks.count - 1 ? Self.overflowWidth + Self.gap : 0
            if used + w + reserve > room { return (Array(marks[..<index]), Array(marks[index...])) }
            used += w
        }
        return (marks, [])
    }
}

private struct AlborBookmarkChip: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    let mark: AlborBookmark
    let iconsOnly: Bool
    @State private var hovering = false

    static let titleFont = NSFont.systemFont(ofSize: 11)
    static let maxTitle: CGFloat = 110   // Albor (polish, 12 Dec 2026): was 140

    /// Padding 8 each side, 14 pt icon, 5 to the title (capped at 140), a chevron for folders.
    static func width(for mark: AlborBookmark, iconsOnly: Bool) -> CGFloat {
        let text = (mark.title as NSString).size(withAttributes: [.font: titleFont]).width
        let title = iconsOnly && !mark.isFolder ? 0 : 5 + min(ceil(text), maxTitle)
        return 8 + 14 + title + (mark.isFolder ? 13 : 0) + 8
    }

    var body: some View {
        let shape = NookDesign.Radius.shape(10)
        Group {
            if mark.isFolder {
                Menu {
                    ForEach(AlborBookmarkStore.shared.children(of: mark.id, in: mark.spaceID)) { child in
                        AlborBookmarkMenuEntry(mark: child)
                    }
                } label: { label }
                .menuStyle(.button)
                .menuIndicator(.hidden)
            } else {
                Button(action: open) { label }
            }
        }
        .buttonStyle(.plain)
        .background(hovering ? NookDesign.Surface.fill : .clear, in: shape)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .help(mark.url?.absoluteString ?? mark.title)
        .contextMenu {
            if let url = mark.url {
                Button("Open in New Tab") { browserManager.tabs.open(url: url, in: windowState, placement: .newTab) }
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    browserManager.alborToastLinkCopied()   // Albor
                }
            }
            Button("Rename…") {
                if let name = AlborBookmarkPrompt.ask(title: "Rename", value: mark.title) {
                    AlborBookmarkStore.shared.rename(mark.id, to: name)
                }
            }
            Divider()
            Button(mark.isFolder ? "Delete Folder" : "Delete", role: .destructive) { AlborBookmarkStore.shared.delete(mark.id) }
        }
    }

    private var label: some View {
        HStack(spacing: 5) {
            if mark.isFolder {
                AlborIcon(.folderClosed, size: 13).frame(width: 14, height: 14)
            } else if let url = mark.url {
                HistoryFavicon(url: url).frame(width: 14, height: 14)
            }
            if !(iconsOnly && !mark.isFolder) {
                Text(mark.title).font(.system(size: 11)).lineLimit(1).frame(maxWidth: Self.maxTitle, alignment: .leading)
            }
            if mark.isFolder {
                AlborIcon(.chevronDown, size: 10).frame(width: 8)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .frame(height: AlborBookmarksBarView.item)
        .fixedSize()
    }

    private func open() {
        guard let url = mark.url else { return }
        let newTab = NSEvent.modifierFlags.contains(.command)
            || browserManager.tabs.controllableSession(in: windowState) == nil
        browserManager.tabs.open(url: url, in: windowState, placement: newTab ? .newTab : .replaceCurrent)
    }
}

/// A bookmark inside a menu (a folder's, or the bar's overflow): links open in this tab.
private struct AlborBookmarkMenuEntry: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    let mark: AlborBookmark

    var body: some View {
        if mark.isFolder {
            Menu(mark.title) {
                ForEach(AlborBookmarkStore.shared.children(of: mark.id, in: mark.spaceID)) { child in
                    AlborBookmarkMenuEntry(mark: child)
                }
            }
        } else if let url = mark.url {
            Button(mark.title) {
                let placement: TabsController.Placement = browserManager.tabs.controllableSession(in: windowState) == nil ? .newTab : .replaceCurrent
                browserManager.tabs.open(url: url, in: windowState, placement: placement)
            }
        }
    }
}
