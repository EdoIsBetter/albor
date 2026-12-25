// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotes.swift
//  Albor
//
//  The notes panel (spacing plan §5): a column beside the page in the AI panel's own look, without a box
//  (owner, 23 Dec 2026). It shows the note of this space, this site or this page, opens and closes with it,
//  and holds the list of every note (AlborNotesList). Storage: AlborNotesStore. Text: AlborNotesEditor.
//

import AlborYabPanel
import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookWeb
import NookUI
import YabDesign

// MARK: - Per-window state

enum AlborNotesScope: String, CaseIterable {
    case space, site, page

    var title: String {
        switch self {
        case .space: "This space"
        case .site: "This site"
        case .page: "This page"
        }
    }
}

/// Albor's own per-window UI state, kept out of Nook's window state so upstream merges stay easy.
@MainActor @Observable
final class AlborWindowUI {
    private static var all: [UUID: AlborWindowUI] = [:]
    static func of(_ windowID: UUID) -> AlborWindowUI {
        if let ui = all[windowID] { return ui }
        let ui = AlborWindowUI()
        all[windowID] = ui
        return ui
    }

    var libraryPanel: AlborLibrarySection?
    var notesOpen = false { didSet { if notesOpen != oldValue { notesOpenChanged() } } }
    /// Albor (owner, 12 Dec 2026): a page's own full screen (YouTube's player) fills the window:
    /// no sidebar, toolbar or card, and the window goes full screen (AlborPageFullScreen).
    var pageFullScreen = false
    /// The bookmark the ⌘D card shows, while it's open.
    var bookmarkCardID: UUID?
    /// The host the lock's panel (AlborSiteInfo) was opened for, while it's open.
    var siteInfoHost: String?
    /// That panel is on its second page, "All settings for this site".
    var siteInfoAll = false
    /// The ⌘D bookmark card is open: the field's hover buttons stay shown under it.
    var bookmarkCardOpen: Bool { bookmarkCardID != nil }
    /// The field's split button has its list of tabs open: the same.
    var splitListOpen = false
    /// Full screen: the window background goes solid (no desktop to show through).
    var fullScreen = false
    /// The toolbar is dark, for the window buttons when they sit on it.
    var toolbarDark = false
    /// The toolbar's colour now; edge to edge, the panels beside the page take it.
    var toolbarColor = Color(nsColor: NookDesign.Surface.alborWin)
    /// The row of tabs across the top is hidden (⌘S); the window's top edge brings it out as a card.
    var rowHidden = UserDefaults.standard.bool(forKey: AlborTabLayout.rowHiddenKey)
    /// A panel of that row is open (its list of tabs, New Space), so its card stays out.
    var rowHeldOpen = false
    /// The pointer is over the window buttons (they show; Zen's resting dots hide).
    var lightsHover = false
    /// The toolbar's address field, in window coordinates: the address panel grows from it.
    var addressFrame: CGRect = .zero
    var notesScope: AlborNotesScope = .space { didSet { if notesScope != oldValue { notesScopeChanged() } } }
    /// A note opened from the list that belongs somewhere else than the place the panel is on.
    var notePicked: String?
    /// The list of notes shows in place of the note; and the folder it is in.
    var notesListOpen = false
    var notesFolder: String?
    /// Counts the times the list was left for another place, not for one of its notes.
    var notesJump = 0
    /// The New Folder form is over the column, with these notes ticked as it opens.
    var notesFolderForm: Set<String>?
    /// New notes not written yet, by place; the folder a new note goes into.
    var noteDrafts: [String: String] = [:]
    var noteDraftFolders: [String: String] = [:]
    @ObservationIgnored private var blankNotes: [String: String] = [:]
    /// Where the window is, and the spaces, sites and tabs whose notes are open.
    @ObservationIgnored private var notesPlace = AlborNotesPlace()
    @ObservationIgnored private var notesOpenAt: Set<String> = []
    @ObservationIgnored private var followingPlace = false
    var notesWidth: CGFloat = AlborNotesMetrics.defaultWidth
}

// MARK: - Open with its place

/// Where a window is: its space, its tab and that tab's site.
struct AlborNotesPlace: Equatable {
    var space: UUID?
    var tab: UUID?
    var host: String?

    /// What an open panel is tied to, by its scope: the space, the site, or the tab (its page can change).
    func anchor(_ scope: AlborNotesScope) -> String? {
        switch scope {
        case .space: space.map { "space:\($0.uuidString)" }
        case .site: host.map { "site:\($0)" }
        case .page: tab.map { "tab:\($0.uuidString)" }
        }
    }
}

/// Owner, 23 Dec 2026: Notes closes when you leave the space, site or tab it is set to, and opens again when
/// you come back. Each remembers for itself, in each window.
extension AlborWindowUI {
    func notesMoved(to place: AlborNotesPlace) {
        let old = notesPlace
        guard place != old else { return }
        notesPlace = place
        // Opened with nothing to tie it to (a new tab), it takes the first page that comes.
        if notesOpen, old.tab == place.tab, old.anchor(notesScope) == nil, let now = place.anchor(notesScope) { notesOpenAt.insert(now) }
        let scope = [AlborNotesScope.page, .site, .space].first { place.anchor($0).map(notesOpenAt.contains) ?? false }
        // Still the same space, site or tab: nothing moves, not even a note picked from the list.
        if notesOpen, let scope, scope == notesScope, old.anchor(scope) == place.anchor(scope) { return }
        // The library's panel has the column: its notes wait.
        if !notesOpen, libraryPanel != nil { return }
        followingPlace = true
        defer { followingPlace = false }
        let follow = {
            if let scope { self.notesScope = scope }
            self.notesOpen = scope != nil
        }
        // A space slides in, so its column does too. A tab is there at once.
        if old.space != place.space { withAnimation(YabPanelMotion.panel(open: scope != nil), follow) } else { follow() }
        notePicked = nil
        if notesListOpen { notesJump += 1 }   // another place: its note is there at once
        notesListOpen = false
        notesFolderForm = nil
    }

    fileprivate func notesOpenChanged() {
        guard !followingPlace else { return }
        forgetPlace()
        if notesOpen, let anchor = notesPlace.anchor(notesScope) { notesOpenAt.insert(anchor) }
        if !notesOpen { notePicked = nil; notesListOpen = false; notesFolderForm = nil }
    }

    fileprivate func notesScopeChanged() {
        guard !followingPlace else { return }
        notePicked = nil
        guard notesOpen else { return }
        forgetPlace()
        if let anchor = notesPlace.anchor(notesScope) { notesOpenAt.insert(anchor) }
    }

    private func forgetPlace() {
        for scope in AlborNotesScope.allCases { if let anchor = notesPlace.anchor(scope) { notesOpenAt.remove(anchor) } }
    }

    // MARK: Which note

    /// The note on show for a place: one picked from the list, a new one, the place's own, or a blank one.
    func noteID(for place: String) -> String {
        let store = AlborNotesStore.shared
        if let id = notePicked, store.note(id) != nil { return id }
        if let id = noteDrafts[place] { return id }
        if let id = store.current(for: place)?.id { return id }
        if let id = blankNotes[place], store.note(id) == nil { return id }
        let id = UUID().uuidString
        blankNotes[place] = id
        return id
    }

    func newNote(for place: String, folder: String?) {
        let id = UUID().uuidString
        notePicked = nil
        noteDrafts[place] = id
        noteDraftFolders[id] = folder
        notesListOpen = false
    }

    func openNote(_ note: AlborNote, at place: String?) {
        if let own = note.place, own == place {
            notePicked = nil
            noteDrafts[own] = nil
            AlborNotesStore.shared.show(note.id)
        } else {
            notePicked = note.id
        }
        notesListOpen = false
    }

    /// After a note was deleted or put away: the panel goes back to the place's own.
    func noteGone(_ id: String) {
        if notePicked == id { notePicked = nil }
        noteDrafts = noteDrafts.filter { $0.value != id }
    }
}

/// Tells the window's notes where it is.
struct AlborNotesPlaceWatcher: ViewModifier {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    func body(content: Content) -> some View {
        let place = AlborNotesPlace(space: windowState.spaceID, tab: windowState.selectedItemID,
                                    host: browserManager.tabs.selectedSession(in: windowState)?.url.host())
        content.onChange(of: place, initial: true) { _, now in AlborWindowUI.of(windowState.id).notesMoved(to: now) }
    }
}

extension AlborWindowUI {
    /// The column as wide as asked, less what the page and an open AI panel need of a small window.
    /// Over the AI panel (`stacks`) it is as wide as that.
    func fittedNotesWidth(in layout: AlborPanelLayout, settings: NookSettingsService, card: Bool) -> CGFloat {
        guard let window = layout.windowWidth else { return notesWidth }
        if layout.stacks(settings: settings) { return min(layout.primaryWidth, layout.room(taken: card ? 4 : 0)) - 8 }
        let ai = layout.aiOpen ? AlborNotesMetrics.widths.lowerBound : 0
        return min(notesWidth, max(AlborNotesMetrics.widths.lowerBound, window - layout.tabRail - ai - AlborPanelLayout.pageRoom))
    }
}

enum AlborNotesMetrics {
    /// The AI panel's own widths, from its narrowest.
    static let widths = AlborAIColumn.widths
    static let defaultWidth = AlborAIColumn.widths.lowerBound
    static let head: CGFloat = 60            // the AI panel's head, 6 from the column's top
    static let headTop: CGFloat = 6
    static let side: CGFloat = 16            // the title and the words
    static let sideButtons: CGFloat = 12
    // The library's side panel:
    static let header: CGFloat = 40          // the toolbar's band: centre y 27
    static let inset: CGFloat = 6            // close button from the right (28 centred in 40)
    static let textInset: CGFloat = 8
    static let gap: CGFloat = NookDesign.Chrome.pageInset   // window edge, and page ↔ notes
    /// Every icon's line, from 10 up, whatever its size: the AI panel's head icons (2 on the 24 grid, drawn 20).
    static let iconLine: CGFloat = 20 * 2 / 24
}

/// Yab's symbol with the line the panel asks for (`alborIconLine`), as AlborIcon takes it.
struct AlborNotesSymbol: View {
    let name: String
    let size: CGFloat
    var weight: Font.Weight = .medium
    @Environment(\.alborIconLine) private var line

    init(_ name: String, size: CGFloat, weight: Font.Weight = .medium) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    /// The tiny marks beside words (the chevrons, a card's pin) keep their own finer line, as in the AI panel.
    var body: some View { Symbol(name, size: size, weight: weight, stroke: size < 10 ? nil : line) }
}

/// Several round buttons on one glass, as in the AI panel's head.
struct AlborGlassCapsule: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    func body(content: Content) -> some View {
        content.background {
            if #available(macOS 26.0, *), !solid {
                Color.clear.yabGlass(.regular, role: .control, in: Capsule())
            } else {
                Capsule().fill(YabDesign.Palette.ink.opacity(0.07))
            }
        }
    }
}

struct AlborNotesHeadButton: View {
    let title: String
    let symbol: String
    var size: CGFloat = 15
    /// Alone on its own glass (close, back), or one of several on a shared one.
    var alone = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { AlborNotesSymbol(symbol, size: size) }
            .buttonStyle(.yab(alone ? .glass : .quiet, .large, tint: alone ? nil : YabDesign.Palette.ink, icon: .round))
            .focusable(false)
            .accessibilityLabel(title)
            .alborHelp(title)
    }
}

// MARK: - Panel

struct AlborNotesPanel: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookUsesDefaultSpaceTheme) private var usesDefaultTheme
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborFlushPanels) private var flush
    @State private var editor = AlborNoteEditor()
    @State private var formatOpen = false
    @State private var listShown = false
    @State private var formatX: CGFloat = 0
    @State private var clicks: Any?
    @State private var frame: CGRect = .zero

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }
    private var store: AlborNotesStore { .shared }

    /// What the panel's note belongs to, by scope; nil when the scope has nothing to attach to.
    private var place: String? {
        let url = browserManager.tabs.selectedSession(in: windowState)?.url
        switch ui.notesScope {
        case .space: return windowState.spaceID.map { "space:\($0.uuidString)" }
        case .site: return url?.host().map { "site:\($0)" }
        case .page: return url.map { "page:\($0.absoluteString)" }
        }
    }

    private var accent: NSColor { usesDefaultTheme ? NookDesign.Surface.alborNeutralTint : NSColor(browserManager.accentColor) }

    var body: some View {
        // No box of its own: the panels share one card (AlborSidePanelGround; owner, 24 Dec 2026).
        let place = self.place
        let id = ui.notePicked ?? place.map { ui.noteID(for: $0) }
        let note = store.note(id)
        // The AI panel's own move: the note flies out of its card, and back into it.
        YabCardZoom(showsList: listShown, id: id ?? "", isNew: note == nil, title: note?.title ?? "New note") {
            AlborNotesList(place: place, close: close)
        } pane: {
                VStack(spacing: 0) {
                    head(id: id, note: note, place: place)
                    if let id {
                        AlborNoteTextEditor(editor: editor, text: note?.text ?? "", runs: note?.runs ?? [],
                                            placeholder: "Write a note for \(ui.notesScope.title.lowercased())", accent: accent,
                                            inset: AlborNotesMetrics.side) { text, runs in
                            store.write(text, runs, to: id, place: place, folder: ui.noteDraftFolders[id])
                        }
                        .id(id)
                        .background(AlborNoteHeard(editor: editor))
                    } else {
                        Text("Open a page to keep notes for it.")
                            .font(.system(size: 13))
                            .foregroundStyle(YabDesign.Palette.muted)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .coordinateSpace(.named("notes"))   // the stage is a view of its own
        }
        .id(ui.notesJump)
        // Closing forgets the list; the panel slides away with what it showed.
        .onChange(of: ui.notesListOpen, initial: true) { _, on in if ui.notesOpen { listShown = on } }
        .yabVeiled(ui.notesFolderForm != nil)
        // Over the whole column and out of its button, as on the AI page.
        .overlay {
            ZStack {
                if let picked = ui.notesFolderForm { AlborNotesFolderForm(ui: ui, picked: picked).transition(.yabSheet) }
            }
            .animation(YabPanelMotion.screen, value: ui.notesFolderForm != nil)
        }
        .padding(.top, AlborNotesMetrics.headTop)
        .padding(.bottom, NookDesign.Chrome.pageInset)
        .frame(width: width)
        .coordinateSpace(.named("notes"))
        .overlay(alignment: .topLeading) { formatPanel }
        .environment(\.alborIconLine, AlborNotesMetrics.iconLine)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onChange(of: id) { _, _ in formatOpen = false }
        .onChange(of: ui.notesListOpen) { _, _ in formatOpen = false }
        .onChange(of: ui.notesFolderForm) { _, _ in formatOpen = false }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { debug($0.object as? String ?? "", place) }
        #endif
    }

    private var width: CGFloat { ui.fittedNotesWidth(in: .of(windowState.id), settings: nookSettings, card: !flush) }

    private func close() { withAnimation(YabPanelMotion.panel(open: false)) { ui.notesOpen = false } }

    // MARK: Head

    private func head(id: String?, note: AlborNote?, place: String?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(note?.title ?? "New note")
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: 20)
                    .yabZoom(.head)
                Menu {
                    ForEach(AlborNotesScope.allCases, id: \.self) { scope in
                        Toggle(scope.title, isOn: Binding(get: { ui.notePicked == nil && ui.notesScope == scope },
                                                          set: { _ in ui.notePicked = nil; ui.notesScope = scope }))
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(ui.notePicked != nil ? AlborNotesList.name(of: note?.place, tabs: browserManager.tabs) : ui.notesScope.title).lineLimit(1)
                        AlborNotesSymbol("chevron.up.chevron.down", size: 8, weight: .semibold)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(YabDesign.Palette.muted)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .focusable(false)
                .frame(height: 16)
                .accessibilityLabel("Notes for")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if id != nil {
                    AlborNotesHeadButton(title: "Format", symbol: "textformat.size") {
                        withAnimation(YabPanelMotion.menu) { formatOpen.toggle() }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("notes")).midX } action: { formatX = $0 }
                    // Owner, 16 Dec 2026: Ramble, talk and it's written here, tidied into paragraphs and lists.
                    AlborMicButton(surface: .notes, insert: { editor.append($0) }, yab: true, side: 36)
                        .rambleSurface(.notes)
                }
                AlborNotesHeadButton(title: "Your Notes", symbol: "clock") { ui.notesListOpen = true }
                Menu {
                    Button("New Note", systemImage: "square.and.pencil") { if let place { ui.newNote(for: place, folder: nil); focusSoon() } }
                        .disabled(place == nil)
                    if let note { Divider(); AlborNoteMenu(note: note) }
                } label: {
                    AlborNotesSymbol("ellipsis", size: 15).frame(width: 36, height: 36).contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.yab(.quiet, .large, tint: YabDesign.Palette.ink, icon: .round))
                .menuIndicator(.hidden)
                .fixedSize()
                .focusable(false)
                .accessibilityLabel("More")
            }
            .modifier(AlborGlassCapsule())
            AlborNotesHeadButton(title: "Close Notes", symbol: "xmark", size: 14, alone: true, action: close)
        }
        .padding(.leading, AlborNotesMetrics.side)
        .padding(.trailing, AlborNotesMetrics.sideButtons)
        .frame(height: AlborNotesMetrics.head)
    }

    private func focusSoon() { DispatchQueue.main.async { editor.focus() } }

    // MARK: Format

    @ViewBuilder private var formatPanel: some View {
        if formatOpen {
            let width = AlborNoteFormatPanel.width
            let x = min(max(formatX - width / 2, 8), self.width - width - 8)
            AlborNoteFormatPanel(editor: editor)
                .frame(width: width)
                .alborPanelSurface(notchX: formatX - x)
                .offset(x: x, y: AlborNotesMetrics.headTop + (AlborNotesMetrics.head + 36) / 2 + AlborPanelMetrics.gap)
                .transition(.yabMenu(anchor: UnitPoint(x: (formatX - x) / width, y: 0)))
                // It stays while you work in the note; a click outside the column, or Esc, puts it away.
                .onAppear {
                    clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
                        guard event.window === windowState.window else { return event }
                        if event.type == .keyDown {
                            guard event.keyCode == 53 else { return event }
                            withAnimation(YabPanelMotion.menu) { formatOpen = false }
                            return nil
                        }
                        let height = event.window?.contentView?.bounds.height ?? 0
                        if !frame.contains(CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)) {
                            withAnimation(YabPanelMotion.menu) { formatOpen = false }
                        }
                        return event
                    }
                }
                .onDisappear { if let clicks { NSEvent.removeMonitor(clicks) }; clicks = nil }
        }
    }

    #if DEBUG
    /// `notes-type:<words>` types into the note (⏎ for Return, ⇥ for Tab, ⌫ for Delete);
    /// `notes-keys:<words>` presses the keys themselves; `notes-press:<what>`
    /// presses a format on the whole note's selection; `notes-format`, `notes-list`, `notes-new`,
    /// `notes-scope:<space|site|page>`, `notes-zoom:<n>`, `notes-dump`.
    private func debug(_ word: String, _ place: String?) {
        guard word.hasPrefix("notes-") else { return }
        let value = word.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
        switch word.split(separator: ":").first.map(String.init) ?? "" {
        case "notes-type":
            guard let view = editor.view else { return }
            for c in value {
                switch c {
                case "⏎": view.insertNewline(nil)
                case "⇥": view.insertTab(nil)
                case "⌫": view.deleteBackward(nil)
                default: view.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0))
                }
            }
        case "notes-keys":   // the same as real key presses; ⌘ before a letter holds Command
            guard let view = editor.view, let window = view.window else { return }
            window.makeFirstResponder(view)
            var command = false
            for c in value {
                if c == "⌘" { command = true; continue }
                let (words, code): (String, UInt16) = switch c { case "⏎": ("\r", 36); case "⇥": ("\t", 48); case "⌫": ("\u{7f}", 51); default: (String(c), 0) }
                if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: words, charactersIgnoringModifiers: words, isARepeat: false, keyCode: code) {
                    // In a window behind others no shortcut arrives, so the note is handed it.
                    if command { DispatchQueue.main.async { _ = view.takesKey(key) } } else { NSApp.postEvent(key, atStart: false) }
                }
                command = false
            }
        case "notes-press":
            switch value {
            case "all": editor.view?.selectAll(nil)
            case "undo": editor.view?.undo(nil)
            case "bold": editor.toggle(AlborNoteTraits.bold)
            case "italic": editor.toggle(AlborNoteTraits.italic)
            case "quote": editor.set(.quote)
            case "body": editor.set(nil)
            case "number": editor.toggle(AlborNoteList.number(1))
            case "check": editor.toggle(AlborNoteList.check(false))
            default: break
            }
        case "notes-markdown": editor.view?.insertMarkdown(value.replacingOccurrences(of: "⏎", with: "\n"))
        case "notes-format": formatOpen.toggle()
        case "notes-list": ui.notesListOpen.toggle()
        case "notes-folder": ui.notesFolderForm = ui.notesFolderForm == nil ? [] : nil
        case "notes-new": if let place { ui.newNote(for: place, folder: nil) }
        case "notes-scope": if let scope = AlborNotesScope(rawValue: value) { ui.notesScope = scope }
        case "notes-zoom": if let zoom = Double(value) { editor.setZoom(zoom) }
        case "notes-dump":
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"], let id = editor.view.flatMap({ _ in place.map { ui.noteID(for: $0) } }) else { return }
            try? (store.markdown(of: id) ?? "none").write(toFile: directory + "/notes.txt", atomically: true, encoding: .utf8)
        default: break
        }
    }
    #endif
}

// MARK: - The Aa panel

struct AlborNoteFormatPanel: View {
    static let width: CGFloat = 264
    let editor: AlborNoteEditor

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                line("Title", .title, .system(size: 16, weight: .bold))
                line("Heading", .heading, .system(size: 14, weight: .semibold))
                line("Body", nil, .system(size: 13))
            }
            HStack(spacing: 4) {
                trait("Bold", "bold", .bold, "⌘B")
                trait("Italic", "italic", .italic, "⌘I")
                trait("Underline", "underline", .underline, "⌘U")
                trait("Strikethrough", "strikethrough", .strike, "⇧⌘X")
            }
            HStack(spacing: 4) {
                list("Bulleted List", "list.bullet", .bullet)
                list("Numbered List", "list.number", .number(1))
                list("Checklist", "checklist", .check(false))
                cell("Quote", on: editor.kind == .quote) { editor.set(editor.kind == .quote ? nil : .quote) } label: {
                    AlborNotesSymbol("text.quote", size: 13)
                }
            }
            Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth)
            HStack(spacing: 4) {
                Text("Text size").font(.system(size: 13)).padding(.leading, 8)
                Spacer(minLength: 0)
                cell("Smaller", on: false, width: 32) { editor.step(-1) } label: { AlborNotesSymbol("minus", size: 13) }
                    .disabled(editor.zoom <= AlborNoteEditor.zooms.lowerBound)
                Button { editor.setZoom(1) } label: {
                    Text("\(Int((editor.zoom * 100).rounded()))%").font(.system(size: 13)).monospacedDigit().frame(width: 44, height: 32)
                }
                .buttonStyle(.plain)
                .alborHelp("Back to 100%")
                cell("Larger", on: false, width: 32) { editor.step(1) } label: { AlborNotesSymbol("plus", size: 13) }
                    .disabled(editor.zoom >= AlborNoteEditor.zooms.upperBound)
            }
        }
        .padding(8)
    }

    private func line(_ name: String, _ kind: AlborNoteKind?, _ font: Font) -> some View {
        cell(name, on: editor.kind == kind && editor.list == nil) { editor.set(kind) } label: { Text(name).font(font) }
    }
    private func trait(_ name: String, _ symbol: String, _ trait: AlborNoteTraits, _ keys: String) -> some View {
        cell("\(name) \(keys)", on: editor.traits.contains(trait)) { editor.toggle(trait) } label: {
            AlborNotesSymbol(symbol, size: 13)
        }
    }
    private func list(_ name: String, _ symbol: String, _ list: AlborNoteList) -> some View {
        cell(name, on: list.isLike(editor.list)) { editor.toggle(list) } label: { AlborNotesSymbol(symbol, size: 13) }
    }

    private func cell<Label: View>(_ name: String, on: Bool, width: CGFloat? = nil, action: @escaping () -> Void,
                                   @ViewBuilder label: () -> Label) -> some View {
        Button(action: action, label: label)
            .buttonStyle(FormatCell(on: on, width: width))
            .focusable(false)
            .accessibilityLabel(name)
            .accessibilityAddTraits(on ? .isSelected : [])
            .alborHelp(name)
    }

    /// 32 tall, r8: 8 inside the panel's 16.
    private struct FormatCell: ButtonStyle {
        let on: Bool
        let width: CGFloat?
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        func makeBody(configuration: Configuration) -> some View {
            let shape = NookDesign.Radius.shape(8)
            configuration.label
                .frame(minWidth: width, maxWidth: width ?? .infinity, minHeight: 32, maxHeight: 32)
                .background(shape.fill(Color.primary.opacity(on ? 0.14 : configuration.isPressed ? 0.1 : hovering && enabled ? 0.06 : 0)))
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.35)
                .onHover { hovering = $0 }
        }
    }
}

/// A 28 × 28 r12 icon button (spacing plan: panel buttons), 32 on the toolbar.
struct NookIconButtonStyleAlbor: ButtonStyle {
    var on = false
    /// 12 off the toolbar; on it, `TopBarMetrics.buttonRadius`, concentric with the bar's corner.
    var radius: CGFloat = 12
    var side: CGFloat = 28   // 32 on the toolbar (`TopBarMetrics.control`)
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        configuration.label
            .environment(\.alborIconHover, hovering)
            .font(.system(size: 13, weight: .medium))
            .frame(width: side, height: side)
            .background {
                if on {
                    // Active is shown by frosted glass (owner, 24 Dec 2026; was a raised, outlined tile), never by colour.
                    Color.clear.nookFrostedControl(in: shape)
                } else if configuration.isPressed {
                    shape.fill(NookDesign.Surface.fillPressed)
                } else if hovering {
                    shape.fill(NookDesign.Surface.fill)
                }
            }
            .contentShape(shape)
            .onHover { hovering = $0 }
    }
}

/// The toolbar's notes button.
struct AlborNotesButton: View {
    @Environment(BrowserWindowState.self) private var windowState
    let color: Color
    var radius: CGFloat = TopBarMetrics.buttonRadius

    var body: some View {
        let ui = AlborWindowUI.of(windowState.id)
        Button {
            withAnimation(YabPanelMotion.panel(open: !ui.notesOpen)) { ui.notesOpen.toggle() }
        } label: { Label { Text("Notes") } icon: { AlborIcon(.notes, filled: ui.notesOpen, animated: false) } }   // still (owner, 12 Dec 2026)
        .labelStyle(.iconOnly)
        .foregroundStyle(color)
        .buttonStyle(NookIconButtonStyleAlbor(on: ui.notesOpen, radius: radius))
        .alborHelp("Notes")
    }
}
