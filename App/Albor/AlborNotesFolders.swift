// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotesFolders.swift
//  Albor
//
//  A folder of notes as the AI panel has a project of chats (owner, 24 Dec 2026: "the same as in the ai
//  panel"): big circles over the cards, a screen of its own with a field for a new note at its foot, notes
//  dragged onto a circle, and two fingers across a row for Folder, Pin and Archive.
//  Adapted from Yab (Apache-2.0): ChatPinnedProjects and ChatListRowBody (ChatProjectViews.swift),
//  ChatProjectScreen.swift, ChatMoves, ChatSwipe and ChatSwipeActions (ChatProjectMoves.swift), with the
//  sizes they have there. See THIRD_PARTY_NOTICES.md.
//

import AppKit
import NookWeb
import SwiftUI
import YabDesign
import AlborYabPanel

extension AlborNoteFolder {
    /// A folder made before folders had faces wears the plain one.
    var face: String { emoji ?? "icon:folder" }
    var color: String { tint ?? "blue" }
}

// MARK: - The circles over the cards

/// The folders three a row, big circles; a note let go over one goes in, the circle lifted to take it.
struct AlborFolderCircles: View {
    let folders: [AlborNoteFolder]
    let space: Namespace.ID
    let open: (String) -> Void
    @State private var dropping: String?

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 3), spacing: 16) {
            ForEach(folders) { folder in
                Button { open(folder.id) } label: {
                    VStack(spacing: 6) {
                        YabProjectCircle(emoji: folder.face, tint: folder.color, size: 72)
                            .matchedGeometryEffect(id: folder.id, in: space)
                        Text(folder.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(AlborFolderMenu(folder: folder))
                .takesNotes(into: folder.id, over: Binding(get: { dropping == folder.id },
                                                           set: { dropping = $0 ? folder.id : dropping == folder.id ? nil : dropping }))
                .scaleEffect(dropping == folder.id && !YabPanelMotion.still ? 1.08 : 1)
                .animation(YabPanelMotion.menu, value: dropping)
                .accessibilityLabel("Folder \(folder.name)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 32)
        .padding(.bottom, 16)
    }
}

/// Rename, Change Icon and Delete, on a right click of a folder wherever it shows.
struct AlborFolderMenu: ViewModifier {
    let folder: AlborNoteFolder
    /// Where the circle is in the view, for the picker to hang from it; nil is the whole view.
    var circle: CGRect?
    @State private var choosing = false

    func body(content: Content) -> some View {
        let store = AlborNotesStore.shared
        content
            .contextMenu {
                Button("Rename…", systemImage: "pencil") { Self.rename(folder) }
                // Once the menu has gone, so its own end doesn't take the picker with it.
                Button("Change Icon…", systemImage: "photo") { DispatchQueue.main.async { choosing = true } }
                Button("Delete Folder", systemImage: "trash", role: .destructive) { store.deleteFolder(folder.id) }
            }
            .popover(isPresented: $choosing, attachmentAnchor: .rect(circle.map { .rect($0) } ?? .bounds), arrowEdge: .bottom) {
                YabIconPicker(mark: folder.face) { store.setFolderIcon(folder.id, $0); choosing = false } close: { choosing = false }
            }
    }

    static func rename(_ folder: AlborNoteFolder) {
        if let name = AlborBookmarkPrompt.ask(title: "Rename Folder", value: folder.name) { AlborNotesStore.shared.renameFolder(folder.id, name) }
    }
}

// MARK: - Dragging

@MainActor enum AlborNoteMoves {
    static let prefix = "albor-note:"

    static func dragged(_ note: AlborNote) -> NSItemProvider { NSItemProvider(object: (prefix + note.id) as NSString) }

    static func drop(_ providers: [NSItemProvider], on folder: String) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { text, _ in
            guard let text = text as? String, text.hasPrefix("albor-note:") else { return }
            let id = String(text.dropFirst("albor-note:".count))
            DispatchQueue.main.async { AlborNotesStore.shared.move(id, toFolder: folder) }
        }
        return true
    }

    /// Every folder, a tick on the one it is in, then New Folder… and Remove from Folder.
    static func menu(for note: AlborNote, ui: AlborWindowUI) -> NSMenu {
        let store = AlborNotesStore.shared, menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ symbol: String?, _ run: @escaping () -> Void) -> NSMenuItem {
            let item = AlborNoteMenuItem(title, run: run)
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            menu.addItem(item)
            return item
        }
        for folder in store.folders {
            add(folder.name, nil) { store.move(note.id, toFolder: folder.id) }.state = note.folder == folder.id ? .on : .off
        }
        if !store.folders.isEmpty { menu.addItem(.separator()) }
        _ = add("New Folder…", "folder.badge.plus") { ui.notesFolderForm = [note.id] }
        if store.folder(note.folder) != nil { _ = add("Remove from Folder", "folder") { store.move(note.id, toFolder: nil) } }
        return menu
    }
}

private final class AlborNoteMenuItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}

extension View {
    /// A folder's circle or card takes a note let go over it.
    func takesNotes(into folder: String, over: Binding<Bool>) -> some View {
        onDrop(of: [.plainText, .utf8PlainText], isTargeted: over) { AlborNoteMoves.drop($0, on: folder) }
    }
}

// MARK: - Two fingers across a row

/// A row slid open: Folder, Pin and Archive under it. One row at a time; a press anywhere shuts it.
@MainActor @Observable
final class AlborNoteSwipe {
    static let shared = AlborNoteSwipe()

    private(set) var id: String?
    private(set) var offset: CGFloat = 0
    /// Each row's own view, to find the one under the fingers.
    @ObservationIgnored var rows: [String: Anchor] = [:]
    @ObservationIgnored private var tracking: String?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var watchers = 0

    static let button: CGFloat = 66
    static let width: CGFloat = button * 3

    final class Anchor { weak var view: NSView? }

    func shut() {
        guard id != nil else { return }
        withAnimation(YabPanelMotion.menu) { offset = 0; id = nil }
    }

    func open(_ note: String) { withAnimation(YabPanelMotion.menu) { id = note; offset = -Self.width } }

    func watch() {
        watchers += 1
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.take(event) }
        }
    }

    func unwatch() {
        watchers = max(0, watchers - 1)
        guard watchers == 0, let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        tracking = nil
        offset = 0
        id = nil
    }

    private func row(at event: NSEvent) -> String? {
        rows.first { _, box in
            guard let view = box.view, view.window === event.window else { return false }
            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }?.key
    }

    private func take(_ event: NSEvent) -> NSEvent? {
        if event.type == .leftMouseDown {
            // A press on the open row's buttons is theirs; anywhere else shuts it.
            if let id, row(at: event) != id { shut() }
            return event
        }
        // Momentum after the fingers left: the row has settled already.
        if event.momentumPhase != [] { return tracking != nil ? nil : event }
        switch event.phase {
        case .began:
            tracking = nil
            return event
        case .changed:
            if tracking == nil {
                // Across, not down the list, and over a row.
                guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.5, let hit = row(at: event) else {
                    if id != nil, abs(event.scrollingDeltaY) > 2 { shut() }
                    return event
                }
                tracking = hit
                if id != hit { offset = 0 }
                id = hit
            }
            let next = offset + event.scrollingDeltaX
            // Past the buttons it gives, as a rubber band.
            offset = next < -Self.width ? -Self.width + (next + Self.width) / 3 : min(0, next)
            return nil
        case .ended, .cancelled:
            guard tracking != nil else { return event }
            tracking = nil
            withAnimation(YabPanelMotion.menu) {
                if offset < -Self.width / 2 { offset = -Self.width } else { offset = 0; id = nil }
            }
            return nil
        default:
            return event
        }
    }
}

/// Only a place to measure from: every press goes through it.
private struct AnchorView: NSViewRepresentable {
    let box: AlborNoteSwipe.Anchor
    final class Pass: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> NSView { let view = Pass(); box.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) { box.view = view }
}

private struct SwipeActions: View {
    let note: AlborNote
    let ui: AlborWindowUI
    let shown: CGFloat
    @State private var anchor = AlborNoteSwipe.Anchor()

    var body: some View {
        let store = AlborNotesStore.shared
        HStack(spacing: 0) {
            action("Folder", "folder", Color(red: 0x5E / 255.0, green: 0x5C / 255.0, blue: 0xE6 / 255.0)) {
                AlborNoteSwipe.shared.shut()
                guard let view = anchor.view else { return }
                AlborNoteMoves.menu(for: note, ui: ui).popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
            }
            .background(AnchorView(box: anchor))
            action(note.pinned ? "Unpin" : "Pin", note.pinned ? "pin.slash" : "pin", Color(red: 1, green: 0x9F / 255.0, blue: 0x0A / 255.0)) {
                AlborNoteSwipe.shared.shut()
                store.pin(note.id, !note.pinned)
            }
            action("Archive", "archivebox", Color(red: 0x8E / 255.0, green: 0x8E / 255.0, blue: 0x93 / 255.0)) {
                AlborNoteSwipe.shared.shut()
                store.archive(note.id, true)
                ui.noteGone(note.id)
            }
        }
        .frame(width: max(shown, 0), alignment: .trailing)
        .clipped()
    }

    private func action(_ title: String, _ symbol: String, _ color: Color, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 4) {
                AlborNotesSymbol(symbol, size: 15)
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: max(AlborNoteSwipe.button, shown / 3))
        .accessibilityLabel(title)
    }
}

/// A note in its folder, as a chat in its project: its site's mark, its name and when, two lines of it.
private struct NoteRow: View {
    let note: AlborNote
    let ui: AlborWindowUI
    let open: () -> Void
    @State private var over = false
    @State private var anchor = AlborNoteSwipe.Anchor()

    var body: some View {
        let swipe = AlborNoteSwipe.shared
        let slid = swipe.id == note.id ? swipe.offset : 0
        ZStack(alignment: .trailing) {
            if slid < 0 { SwipeActions(note: note, ui: ui, shown: -slid) }
            row.offset(x: slid)
        }
        .clipped()
        .background(AnchorView(box: anchor))
        .onAppear { swipe.rows[note.id] = anchor }
        .onDisappear { if swipe.rows[note.id] === anchor { swipe.rows[note.id] = nil } }
    }

    private var row: some View {
        Button {
            if AlborNoteSwipe.shared.id != nil { AlborNoteSwipe.shared.shut() } else { open() }
        } label: {
            HStack(spacing: 10) {
                face
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(note.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                            .yabZoom(.title(note.id))
                        if note.pinned { AlborNotesSymbol("pin.fill", size: 9).foregroundStyle(YabDesign.Palette.muted).accessibilityLabel("Pinned") }
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            Text(Self.when(note.updated))
                            AlborNotesSymbol("chevron.right", size: 10)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(YabDesign.Palette.faint)
                    }
                    if !note.preview.isEmpty {
                        Text(note.preview)
                            .font(.system(size: 13))
                            .foregroundStyle(YabDesign.Palette.faint)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(.trailing, 8)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(YabDesign.Palette.hairline).frame(height: 0.5) }
            }
            // The AI panel's row keeps 26 here for its dot for a new answer, which a note never has.
            .padding(.horizontal, 12)
            .frame(height: 74)
            .contentShape(Rectangle())
            .background(YabDesign.Palette.ink.opacity(over ? 0.05 : 0))
            .yabZoom(.card(note.id))
        }
        .buttonStyle(YabCardPress())
        .onHover { over = $0 }
        .onDrag { AlborNoteMoves.dragged(note) }
        .contextMenu { AlborNoteMenu(note: note) }
    }

    private var face: some View {
        ZStack {
            Circle().fill(YabDesign.Palette.ink.opacity(0.08))
            if let icon = Self.icon(note.attached) {
                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            } else {
                AlborNotesSymbol("doc.text", size: 18).foregroundStyle(YabDesign.Palette.muted)
            }
        }
        .frame(width: 44, height: 44)
    }

    /// The icon of the site it is attached to, when Albor has it.
    private static func icon(_ place: String?) -> NSImage? {
        guard let place, let colon = place.firstIndex(of: ":") else { return nil }
        let value = String(place[place.index(after: colon)...])
        return URL(string: place.hasPrefix("site:") ? "https://" + value : value).flatMap { FaviconCache.shared.image(forPage: $0) }
    }

    /// "12:40", "Yesterday", "Tue", "12 Oct".
    private static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(.dateTime.hour().minute()) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.day().month())
    }
}

// MARK: - A folder open

struct AlborNotesFolderScreen: View {
    let folder: AlborNoteFolder
    let space: Namespace.ID
    let ui: AlborWindowUI
    let close: () -> Void
    @State private var words = ""
    @FocusState private var focused: Bool

    private var accent: Color { Color(nsColor: .controlAccentColor) }   // the Mac's own, as in the AI panel

    var body: some View {
        let notes = AlborNotesStore.shared.list(folder: folder.id)
        VStack(spacing: 0) {
            if notes.isEmpty { empty } else {
                head
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(notes) { note in NoteRow(note: note, ui: ui) { ui.openNote(note) } }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .yabZoom(.list)
            }
            field
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onExitCommand(perform: back)
        .onAppear { AlborNoteSwipe.shared.watch() }
        .onDisappear { AlborNoteSwipe.shared.unwatch() }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            // `notes-send:<words>` types in the field and sends; `notes-swipe` slides the first row open.
            let command = note.object as? String ?? ""
            if command.hasPrefix("notes-send:") { words = String(command.dropFirst("notes-send:".count)); DispatchQueue.main.async(execute: send) }
            if command == "notes-swipe", let first = notes.first { AlborNoteSwipe.shared.open(first.id) }
        }
        #endif
    }

    private func back() { ui.notesFolder = nil }

    /// Back, New Note and Close, where the list has its own.
    private func buttons(new: Bool) -> some View {
        HStack(spacing: 8) {
            AlborNotesHeadButton(title: "All Notes", symbol: "chevron.left", alone: true, action: back)
            Spacer(minLength: 0)
            if new {
                AlborNotesHeadButton(title: "New Note", symbol: "square.and.pencil", alone: true) { ui.newNote(folder: folder.id) }
                    .yabZoom(.newButton)
            }
            AlborNotesHeadButton(title: "Close Notes", symbol: "xmark", size: 14, alone: true, action: close)
        }
        .padding(.horizontal, 12)
        .frame(height: AlborNotesMetrics.head)
    }

    private var head: some View {
        ZStack(alignment: .top) {
            buttons(new: true)
            VStack(spacing: 6) {
                YabProjectCircle(emoji: folder.face, tint: folder.color, size: 56)
                    .matchedGeometryEffect(id: folder.id, in: space)
                    .modifier(AlborFolderMenu(folder: folder))
                Button { AlborFolderMenu.rename(folder) } label: {
                    Text(folder.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .alborHelp("Rename")
                .padding(.horizontal, 12)
            }
            .padding(.top, 12)
        }
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(YabDesign.Palette.hairline).frame(height: 0.5) }
    }

    /// No note in it yet: its circle stays as big as the form had it, its name under, and the field waiting.
    private var empty: some View {
        VStack(spacing: 0) {
            buttons(new: false)
            YabProjectCircle(emoji: folder.face, tint: folder.color, size: 96)
                .matchedGeometryEffect(id: folder.id, in: space)
                .modifier(AlborFolderMenu(folder: folder))
            Button { AlborFolderMenu.rename(folder) } label: {
                Text(folder.name)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .alborHelp("Rename")
            .padding(.top, 12)
            .padding(.horizontal, 24)
            Text("Notes you start here stay in this folder. You can also drag a note onto its circle.")
                .font(.system(size: 13))
                .foregroundStyle(YabDesign.Palette.muted)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.top, 4)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    /// "New note in Lisbon Trip": what is typed and sent is a new note in it, open to go on with.
    private var field: some View {
        let ready = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            TextField("New note in " + folder.name, text: $words)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($focused)
                .onSubmit(send)
                .onExitCommand { if words.isEmpty { back() } else { words = "" } }
            Button(action: send) { AlborNotesSymbol("arrow.up", size: 13) }
                .buttonStyle(.yab(.primary, .small, tint: ready ? accent : .gray, icon: .round))
                .focusable(false)
                .disabled(!ready)
                .opacity(ready ? 1 : 0.35)
                .accessibilityLabel("New Note")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 36)
        .background { YabFieldGlass(shape: Capsule()) }
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private func send() {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let note = AlborNotesStore.shared.create(markdown: text, folder: folder.id)
        words = ""
        ui.openNote(note)
    }
}
