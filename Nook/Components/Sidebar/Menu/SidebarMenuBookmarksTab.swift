// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuBookmarksTab.swift
//  Albor
//
//  The library's Bookmarks (docs/albor/bookmarks-spec.md): this space's bookmarks as a folder
//  tree (every space's, one folder each, when Settings merges them), search across them, a click
//  to open, drag to reorder or file into a folder, and a menu to rename or delete.
//  Rows follow the Archive page: rowPadding sides, sm above and below, md radius, rowGap apart.
//

import AppKit
import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI

struct SidebarMenuBookmarksTab: View {
    var floatingHeader = true
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var browserManager: BrowserManager
    @AppStorage(AlborBookmarkStore.mergedKey) private var merged = false
    let onOpen: () -> Void
    @State private var text = ""
    @State private var expanded: Set<UUID> = []

    private var store: AlborBookmarkStore { .shared }

    /// The spaces whose bookmarks show: this one, or every space when merged.
    private var spaces: [SpaceRecord] {
        let all = browserManager.tabs.orderedSpaces.filter { !$0.isAgent }
        guard merged else { return all.filter { $0.id == windowState.spaceID } }
        return all
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: NookDesign.Spacing.rowGap) {
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    let hits = store.search(text, in: windowState.spaceID, limit: 200)
                    if hits.isEmpty { empty("No bookmarks match.") }
                    ForEach(hits) { mark in
                        BookmarkRow(mark: mark, depth: 0, subtitle: subtitle(for: mark), expanded: $expanded, open: open)
                    }
                } else if spaces.allSatisfy({ store.children(of: nil, in: $0.id).isEmpty }) {
                    empty("Bookmarks you save with ⌘D or the star in the address field show up here.")
                } else if merged {
                    ForEach(spaces) { space in
                        SpaceFolderRow(space: space, expanded: $expanded)
                        if expanded.contains(space.id) { tree(nil, in: space.id, depth: 1) }
                    }
                } else if let space = windowState.spaceID {
                    tree(nil, in: space, depth: 0)
                }
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .padding(.bottom, NookDesign.Spacing.md)
        }
        .alborTopFade(!floatingHeader)
        .nookScrollHeader(floating: floatingHeader) {
            HStack(spacing: NookDesign.Spacing.sm) {
                SidebarMenuSearchField(prompt: "Search Bookmarks", text: $text)
                Button { newFolder() } label: { Label { Text("New Folder") } icon: { AlborIcon(.folder) } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(NookIconButtonStyleAlbor())
                    .help("New Folder")
                    .disabled(windowState.spaceID == nil)
            }
            .padding(NookDesign.Spacing.md)
        }
        .onAppear { if merged, let id = windowState.spaceID { expanded.insert(id) } }
    }

    /// A folder's children, folders open below themselves.
    private func tree(_ parent: UUID?, in space: UUID, depth: Int) -> AnyView {
        AnyView(ForEach(store.children(of: parent, in: space)) { mark in
            BookmarkRow(mark: mark, depth: depth, subtitle: nil, expanded: $expanded, open: open)
            if mark.isFolder, expanded.contains(mark.id) {
                tree(mark.id, in: space, depth: depth + 1)
            }
        })
    }

    private func subtitle(for mark: AlborBookmark) -> String {
        let path = store.path(of: mark.id).map(\.title)
        let host = mark.url?.host ?? ""
        return path.isEmpty ? host : path.joined(separator: " › ") + " · " + host
    }

    private func empty(_ message: String) -> some View {
        VStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(.bookmark, size: 28).foregroundStyle(.tertiary)
            Text(message)
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal)
    }

    private func open(_ url: URL) {
        browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
        onOpen()
    }

    private func newFolder() {
        guard let space = windowState.spaceID,
              let name = AlborBookmarkPrompt.ask(title: "New Folder", value: "New Folder") else { return }
        store.addFolder(title: name, in: space)
    }
}

/// Merged view: a space as a top-level folder.
private struct SpaceFolderRow: View {
    let space: SpaceRecord
    @Binding var expanded: Set<UUID>
    @State private var hovered = false

    var body: some View {
        let open = expanded.contains(space.id)
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .rotationEffect(.degrees(open ? 90 : 0))
                .foregroundStyle(.secondary)
                .frame(width: 10)
            Circle().fill(space.accentColor).frame(width: 8, height: 8)
            Text(space.name).font(NookDesign.Font.label).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .padding(.vertical, NookDesign.Spacing.sm)
        .background(hovered ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onHoverTracking { hovered = $0 }
        .onTapGesture {
            withAnimation(NookDesign.Motion.standard) {
                if open { expanded.remove(space.id) } else { expanded.insert(space.id) }
            }
        }
        // Drop a bookmark on a space to move it there.
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init) else { return false }
            AlborBookmarkStore.shared.move(id, to: nil, in: space.id)
            return true
        }
    }
}

private struct BookmarkRow: View {
    let mark: AlborBookmark
    let depth: Int
    let subtitle: String?
    @Binding var expanded: Set<UUID>
    let open: (URL) -> Void
    @State private var hovered = false
    @State private var dropTarget = false

    private var store: AlborBookmarkStore { .shared }

    var body: some View {
        let isOpen = expanded.contains(mark.id)
        HStack(spacing: NookDesign.Spacing.md) {
            if mark.isFolder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: 10)
                AlborFolderIcon(open: isOpen).foregroundStyle(.secondary)
                    .environment(\.alborIconHover, hovered)   // plays on the whole row
            } else if let url = mark.url {
                HistoryFavicon(url: url)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(mark.title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                    .fixedSize()
                if let line = subtitle ?? (mark.isFolder ? nil : mark.url?.host) {
                    Text(line)
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .nookTrailingFade()
            if mark.isFolder {
                Text("\(store.children(of: mark.id, in: mark.spaceID).count)")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, CGFloat(depth) * 16)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .padding(.vertical, NookDesign.Spacing.sm)
        .background((hovered || dropTarget) ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .overlay {
            if dropTarget && mark.isFolder {
                NookDesign.Radius.shape(NookDesign.Radius.md).strokeBorder(NookDesign.Surface.dropBorderActive, lineWidth: 1)
            }
        }
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onHoverTracking { hovered = $0 }
        .onTapGesture(perform: activate)
        .draggable(mark.id.uuidString) {
            Label(mark.title, systemImage: mark.isFolder ? "folder" : "bookmark").padding(6)
        }
        // On a folder: file it inside. On a link: put it just before.
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init), id != mark.id else { return false }
            if mark.isFolder {
                store.move(id, to: mark.id, in: mark.spaceID)
                expanded.insert(mark.id)
            } else {
                let siblings = store.children(of: mark.parentID, in: mark.spaceID).filter { $0.id != id }
                store.move(id, to: mark.parentID, in: mark.spaceID, at: siblings.firstIndex { $0.id == mark.id })
            }
            return true
        } isTargeted: { dropTarget = $0 }
        .contextMenu {
            if let url = mark.url {
                Button("Open") { open(url) }
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
            } else {
                Button("New Folder Inside") {
                    if let name = AlborBookmarkPrompt.ask(title: "New Folder", value: "New Folder") {
                        store.addFolder(title: name, in: mark.spaceID, folder: mark.id)
                        expanded.insert(mark.id)
                    }
                }
            }
            Button("Rename…") {
                if let name = AlborBookmarkPrompt.ask(title: "Rename", value: mark.title) { store.rename(mark.id, to: name) }
            }
            if mark.url != nil {
                Button("Edit Address…") {
                    if let text = AlborBookmarkPrompt.ask(title: "Address", value: mark.url?.absoluteString ?? ""),
                       let url = URL(string: text), url.scheme != nil { store.setURL(mark.id, to: url) }
                }
            }
            Divider()
            Button(mark.isFolder ? "Delete Folder" : "Delete", role: .destructive) {
                withAnimation(NookDesign.Motion.standard) { store.delete(mark.id) }
            }
        }
    }

    private func activate() {
        if let url = mark.url { open(url); return }
        withAnimation(NookDesign.Motion.standard) {
            if expanded.contains(mark.id) { expanded.remove(mark.id) } else { expanded.insert(mark.id) }
        }
    }
}

/// A one-field question (rename, new folder, address).
enum AlborBookmarkPrompt {
    @MainActor static func ask(title: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(string: value)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}
