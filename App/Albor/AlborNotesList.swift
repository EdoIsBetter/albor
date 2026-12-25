// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotesList.swift
//  Albor
//
//  Every note as a card, two to a row, with folders among them (owner, 23 Dec 2026: "like the AI panel").
//  Sizes and order are the AI panel's list of chats (Yab, Apache-2.0: ChatColumn.swift ChatHistory,
//  ChatHistoryCard, ProjectListCard, ChatCards). See THIRD_PARTY_NOTICES.md.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI
import YabDesign
import AlborYabPanel

struct AlborNotesList: View {
    /// The place the panel is on: where a new note goes.
    let place: String?
    let close: () -> Void

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var query = ""
    @State private var archive = false

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }
    private var store: AlborNotesStore { .shared }

    var body: some View {
        let folder = archive ? nil : store.folder(ui.notesFolder)
        // The list, a folder and the archive trade places as the AI panel's list and a project do.
        ZStack {
            screen(folder)
                .id(archive ? "archive" : folder?.id ?? "")
                .transition(.yabHaze(depth: archive || folder != nil ? 1.03 : 0.97))
        }
        .animation(YabPanelMotion.screen, value: archive ? "archive" : folder?.id ?? "")
    }

    private func screen(_ folder: AlborNoteFolder?) -> some View {
        let notes = store.list(folder: folder?.id, archived: archive, query: query)
        let folders = archive || folder != nil ? [] : store.folders.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let away = store.notes.filter { $0.archived && !$0.isBlank }.count
        return VStack(spacing: 0) {
            head(folder)
            search
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 2), spacing: 10) {
                    ForEach(folders) { FolderCard(folder: $0) { ui.notesFolder = $0; query = "" } }
                    ForEach(notes) { note in
                        NoteCard(note: note, place: Self.name(of: note.place, tabs: browserManager.tabs),
                                 folder: folder == nil ? store.folder(note.folder)?.name : nil) { ui.openNote(note, at: place) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                if notes.isEmpty, folders.isEmpty {
                    Text(!query.isEmpty ? "No note says that" : archive ? "Notes you archive come here and stay."
                         : folder != nil ? "This folder is empty. Drag a note onto it, or start a new one." : "Your notes come here.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(YabDesign.Palette.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(24)
                }
                if !archive, folder == nil, query.isEmpty, away > 0 {
                    Button { archive = true } label: {
                        HStack(spacing: 6) {
                            AlborNotesSymbol("archivebox", size: 13)
                            Text("Archived")
                            Spacer(minLength: 0)
                            Text("\(away)").monospacedDigit()
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(YabDesign.Palette.muted)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .yabZoom(.list)
        }
    }

    private func head(_ folder: AlborNoteFolder?) -> some View {
        HStack(spacing: 8) {
            if archive || folder != nil {
                AlborNotesHeadButton(title: "All Notes", symbol: "chevron.left", alone: true) { archive = false; ui.notesFolder = nil; query = "" }
            }
            Text(archive ? "Archived" : folder?.name ?? "Notes")
                .font(.system(size: 20, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if let place, !archive {
                    AlborNotesHeadButton(title: "New Note", symbol: "square.and.pencil") { ui.newNote(for: place, folder: folder?.id) }
                        .yabZoom(.newButton)
                }
                if folder == nil, !archive {
                    AlborNotesHeadButton(title: "New Folder", symbol: "folder.badge.plus") {
                        ui.notesFolderForm = []
                    }
                }
            }
            .modifier(AlborGlassCapsule())
            AlborNotesHeadButton(title: "Close Notes", symbol: "xmark", size: 14, alone: true, action: close)
        }
        .padding(.leading, archive || folder != nil ? 12 : AlborNotesMetrics.side)
        .padding(.trailing, AlborNotesMetrics.sideButtons)
        .frame(height: AlborNotesMetrics.head)
    }

    private var search: some View {
        HStack(spacing: 6) {
            AlborNotesSymbol("magnifyingglass", size: 12).foregroundStyle(.secondary)
            TextField("Search notes…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onExitCommand { query = "" }
            if !query.isEmpty {
                Button { query = "" } label: { AlborNotesSymbol("xmark.circle.fill", size: 12).foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .modifier(AlborGlassCapsule())
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    /// The space's name, the site, or the page's site and path.
    static func name(of place: String?, tabs: TabsController) -> String {
        guard let place, let colon = place.firstIndex(of: ":") else { return "Any place" }
        let value = String(place[place.index(after: colon)...])
        switch place[..<colon] {
        case "space": return UUID(uuidString: value).flatMap { tabs.space($0)?.name } ?? "Deleted space"
        case "page":
            guard let url = URL(string: value), let host = url.host() else { return value }
            return bare(host) + (url.path() == "/" ? "" : url.path())
        default: return bare(value)
        }
    }
    private static func bare(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
}

// MARK: - Cards

private struct CardGround: ViewModifier {
    let over: Bool
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: YabDesign.Radius.card, style: .continuous)
        content
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
            .background {
                if #available(macOS 26.0, *), !solid {
                    Color.clear.yabGlass(.regular.interactive(), role: .control, in: shape)
                        .overlay(shape.fill(YabDesign.Palette.ink.opacity(over ? 0.04 : 0)))
                } else {
                    shape.fill(YabDesign.Palette.ink.opacity(over ? 0.08 : 0.05))
                }
            }
            .contentShape(shape)
    }
}

private struct NoteCard: View {
    let note: AlborNote
    let place: String
    let folder: String?
    let open: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(note.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .yabZoom(.title(note.id))
                    if note.pinned { AlborNotesSymbol("pin.fill", size: 9).foregroundStyle(YabDesign.Palette.muted).accessibilityLabel("Pinned") }
                }
                if !note.preview.isEmpty {
                    Text(note.preview)
                        .font(.system(size: 12))
                        .foregroundStyle(YabDesign.Palette.muted)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.map { "\($0) · \(place)" } ?? place).lineLimit(1).truncationMode(.middle)
                    Text(note.updated, format: Calendar.current.isDateInToday(note.updated) ? .dateTime.hour().minute() : .dateTime.day().month())
                }
                .font(.system(size: 11.5))
                .foregroundStyle(YabDesign.Palette.faint)
            }
            .modifier(CardGround(over: over))
            .yabZoom(.card(note.id))
        }
        .buttonStyle(YabCardPress())
        .onHover { over = $0 }
        .draggable("albor-note:" + note.id)
        .contextMenu { AlborNoteMenu(note: note) }
    }
}

private struct FolderCard: View {
    let folder: AlborNoteFolder
    let open: (String) -> Void
    @EnvironmentObject private var browserManager: BrowserManager
    @State private var over = false
    @State private var dropping = false
    @State private var choosing = false

    var body: some View {
        let store = AlborNotesStore.shared
        let notes = store.list(folder: folder.id)
        Button { open(folder.id) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let emoji = folder.emoji {
                        YabProjectCircle(emoji: emoji, tint: folder.tint ?? "blue", size: 32)
                    } else {
                        AlborNotesSymbol("folder", size: 15)
                            .foregroundStyle(YabDesign.Palette.muted)
                            .frame(width: 32, height: 32)
                            .background(YabDesign.Palette.ink.opacity(0.08), in: Circle())
                    }
                }
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    YabIconPicker(mark: folder.emoji ?? "") { store.setFolderIcon(folder.id, $0); choosing = false } close: { choosing = false }
                }
                Text(folder.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(notes.count == 1 ? "1 note" : "\(notes.count) notes")
                    .font(.system(size: 11.5))
                    .foregroundStyle(YabDesign.Palette.faint)
            }
            .modifier(CardGround(over: over || dropping))
        }
        .buttonStyle(YabCardPress())
        .onHover { over = $0 }
        .dropDestination(for: String.self) { items, _ in
            let ids = items.filter { $0.hasPrefix("albor-note:") }.map { String($0.dropFirst("albor-note:".count)) }
            ids.forEach { store.move($0, toFolder: folder.id) }
            return !ids.isEmpty
        } isTargeted: { dropping = $0 }
        .contextMenu {
            Button("Rename…", systemImage: "pencil") {
                if let name = AlborBookmarkPrompt.ask(title: "Rename Folder", value: folder.name) { store.renameFolder(folder.id, name) }
            }
            // Once the menu has gone, so its own end doesn't take the picker with it.
            Button("Change Icon…", systemImage: "photo") { DispatchQueue.main.async { choosing = true } }
            Button("Delete Folder", systemImage: "trash", role: .destructive) { store.deleteFolder(folder.id) }
        }
        .accessibilityLabel("Folder \(folder.name)")
    }
}

/// What can be done with a note, in the panel's ⋯ and on its card.
struct AlborNoteMenu: View {
    let note: AlborNote
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let store = AlborNotesStore.shared
        Button("Rename…", systemImage: "pencil") {
            if let name = AlborBookmarkPrompt.ask(title: "Rename Note", value: note.title) { store.rename(note.id, name) }
        }
        Button(note.pinned ? "Unpin" : "Pin", systemImage: note.pinned ? "pin.slash" : "pin") { store.pin(note.id, !note.pinned) }
        Menu("Move to Folder", systemImage: "folder") {
            ForEach(store.folders) { folder in
                Button(folder.name) { store.move(note.id, toFolder: folder.id) }.disabled(note.folder == folder.id)
            }
            if !store.folders.isEmpty { Divider() }
            if note.folder != nil { Button("No Folder") { store.move(note.id, toFolder: nil) } }
            Button("New Folder…") {
                AlborWindowUI.of(windowState.id).notesFolderForm = [note.id]
            }
        }
        Button(note.archived ? "Unarchive" : "Archive", systemImage: note.archived ? "tray.and.arrow.up" : "archivebox") {
            store.archive(note.id, !note.archived)
            if !note.archived { AlborWindowUI.of(windowState.id).noteGone(note.id) }
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive, action: delete)
    }

    private func delete() {
        let ui = AlborWindowUI.of(windowState.id), dialogs = browserManager.dialogManager
        dialogs.showDialog {
            StandardDialog(
                header: {
                    DialogHeader(icon: "trash.fill", title: "Delete This Note?",
                                 subtitle: "“\(note.title)” will be deleted for good. This can't be undone.")
                },
                content: { EmptyView() },
                footer: {
                    DialogFooter(rightButtons: [
                        DialogButton(text: "Cancel", variant: .secondary, action: { dialogs.closeDialog() }),
                        DialogButton(text: "Delete", iconName: "trash", variant: .primary, action: {
                            ui.noteGone(note.id)
                            AlborNotesStore.shared.delete(note.id)
                            dialogs.closeDialog()
                        }),
                    ])
                }
            )
        }
    }
}
