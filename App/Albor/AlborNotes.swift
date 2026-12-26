// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotes.swift
//  Albor
//
//  The notes panel (spacing plan §5): a column beside the page in the AI panel's own look, without a box
//  (owner, 23 Dec 2026). It opens on the last note you had open; one attached to a site or a page opens and
//  closes with it (owner, 25 Dec 2026). It holds the list of every note (AlborNotesList). Storage: AlborNotesStore. Text: AlborNotesEditor.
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
    /// Set only while the tabs change between the side and the top (`AlborTabLayout.move`).
    var tabsOnTopNow: Bool?
    var notesOpen = false { didSet { if notesOpen != oldValue { notesOpenChanged() } } }
    /// Albor (owner, 12 Dec 2026): a page's own full screen (YouTube's player) fills the window:
    /// no sidebar, toolbar or card, and the window goes full screen (AlborPageFullScreen).
    var pageFullScreen = false
    /// The bookmark the ⌘D card shows, while it's open.
    var bookmarkCardID: UUID?
    /// That card was opened by saving the page, not to edit an older bookmark.
    var bookmarkIsNew = false
    /// The translate card is open; it closes itself once the page is done; the pointer is on its button.
    var translateCardOpen = false
    var translateCardLeaves = false
    var translateButtonHover = false
    /// The application menu (⋯) is open.
    var appMenuOpen = false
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
    /// The note on show: one of the store's, or a new one with nothing written yet.
    var noteShown = UUID().uuidString { didSet { if noteShown != oldValue { lectureSetup = nil } } }
    /// The note whose card to start a lecture is open, and the notes showing their transcript.
    var lectureSetup: String?
    var transcriptsShown: Set<String> = []
    /// The list of notes shows in place of the note; and the folder it is in.
    var notesListOpen = false
    var notesFolder: String?
    /// The New Folder form is over the column, with these notes ticked as it opens.
    var notesFolderForm: Set<String>?
    /// What a note not written yet will have: its folder, and the site or page it is attached to.
    var noteDraftFolders: [String: String] = [:]
    var noteDraftPlaces: [String: String] = [:]
    /// Where the window is, and the sites and pages where Notes was closed by hand: there it stays closed.
    private(set) var notesPlace = AlborNotesPlace()
    @ObservationIgnored private var notesShutAt: Set<String> = []
    @ObservationIgnored private var followingPlace = false
    var notesWidth: CGFloat = AlborNotesMetrics.defaultWidth
}

// MARK: - Open with its place

/// Where a window is: its space, its tab, and that tab's site and page as a note is attached to them.
struct AlborNotesPlace: Equatable {
    var space: UUID?
    var tab: UUID?
    var site: String?
    var page: String?

    init(space: UUID? = nil, tab: UUID? = nil, url: URL? = nil) {
        self.space = space
        self.tab = tab
        guard let url, let scheme = url.scheme, ["http", "https", "file"].contains(scheme) else { return }
        page = Self.tidy("page:" + url.absoluteString)
        if scheme != "file", let host = url.host(), !host.isEmpty { site = "site:" + host }
    }

    /// The closest first.
    var places: [String] { [page, site].compactMap { $0 } }

    /// A page's address without the spot in it (#part), which changes as you read. "#/" and "#!" are pages of their own.
    static func tidy(_ place: String) -> String {
        guard place.hasPrefix("page:"), let hash = place.firstIndex(of: "#") else { return place }
        let part = place[place.index(after: hash)...]
        return part.hasPrefix("/") || part.hasPrefix("!") ? place : String(place[..<hash])
    }
}

/// Owner, 25 Dec 2026: a note attached to a site or a page opens when you go there and closes when you leave.
/// Any other note stays as it is, wherever you go; and closed by hand on a site, Notes stays closed there.
extension AlborWindowUI {
    func notesMoved(to place: AlborNotesPlace) {
        let old = notesPlace
        guard place != old else { return }
        notesPlace = place
        guard place.places != old.places else { return }
        let next = noteHere
        var open = notesOpen
        if notesOpen {
            // Only a note that belongs to where you were gives way; the list, a form and other notes stay.
            guard !notesListOpen, notesFolderForm == nil, let own = attachment(of: noteShown),
                  old.places.contains(own), !place.places.contains(own) else { return }
            open = next != nil
        } else {
            // The library's panel has the column: its notes wait.
            guard libraryPanel == nil, let next, let own = next.attached, !old.places.contains(own),
                  notesShutAt.isDisjoint(with: [own]) else { return }
            open = true
        }
        followingPlace = true
        defer { followingPlace = false }
        let follow = {
            if let next { self.show(next.id) }
            self.notesOpen = open
        }
        // A space slides in, so its column does too. A tab is there at once.
        if old.space != place.space { withAnimation(YabPanelMotion.panel(open: open), follow) } else { follow() }
    }

    fileprivate func notesOpenChanged() {
        if !notesOpen { notesListOpen = false; notesFolderForm = nil; lectureSetup = nil }
        guard !followingPlace else { return }
        if notesOpen { AlborCoach.shared.used(.notes) }   // Albor: first Notes
        if notesOpen {
            notesShutAt.subtract(notesPlace.places)
            show((noteHere ?? AlborNotesStore.shared.lastOpen)?.id ?? UUID().uuidString)
        } else {
            notesShutAt.formUnion(notesPlace.places)
        }
    }

    // MARK: Which note

    /// The note this page opens, else this site.
    private var noteHere: AlborNote? { notesPlace.places.lazy.compactMap { AlborNotesStore.shared.current(for: $0) }.first }

    /// The site or page a note, written or not yet, is attached to.
    func attachment(of id: String) -> String? {
        AlborNotesStore.shared.note(id).map(\.attached) ?? noteDraftPlaces[id]
    }

    func attach(_ id: String, to place: String?) {
        noteDraftPlaces[id] = place
        AlborNotesStore.shared.attach(id, to: place)
    }

    func show(_ id: String) {
        noteShown = id
        AlborNotesStore.shared.opened(id)
    }

    func newNote(folder: String? = nil) {
        let id = UUID().uuidString
        noteDraftFolders[id] = folder
        show(id)
        notesListOpen = false
    }

    func openNote(_ note: AlborNote) {
        show(note.id)
        notesListOpen = false
    }

    /// After a note was deleted or put away: the one this page or site opens, else the last one.
    func noteGone(_ id: String) {
        guard noteShown == id else { return }
        let others = [noteHere, AlborNotesStore.shared.lastOpen].compactMap { $0 }
            + AlborNotesStore.shared.notes.filter { !$0.archived }.sorted { $0.updated > $1.updated }
        show(others.first { $0.id != id }?.id ?? UUID().uuidString)
    }
}

/// Tells the window's notes where it is.
struct AlborNotesPlaceWatcher: ViewModifier {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    func body(content: Content) -> some View {
        let place = AlborNotesPlace(space: windowState.spaceID, tab: windowState.selectedItemID,
                                    url: browserManager.tabs.selectedSession(in: windowState)?.url)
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
    /// The transcript's own.
    @State private var reader = AlborNoteEditor()
    /// The cursor was in your own words when the transcript came up.
    @State private var typing = false
    @State private var formatOpen = false
    @State private var listShown = false
    @State private var naming = false
    @State private var tools: CGFloat = 144
    @State private var clicks: Any?
    @State private var frame: CGRect = .zero

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }
    private var store: AlborNotesStore { .shared }

    private var accent: NSColor { usesDefaultTheme ? NookDesign.Surface.alborNeutralTint : NSColor(browserManager.accentColor) }

    var body: some View {
        // No box of its own: the panels share one card (AlborSidePanelGround; owner, 24 Dec 2026).
        let id = ui.noteShown
        let note = store.note(id)
        // Ramble types into your own words, so it brings them up and keeps them up.
        let rambling = AlborRamble.shared.isActive && AlborRamble.shared.isAt(.notes, in: windowState.window)
        let tabbed = note?.transcript != nil, transcript = tabbed && !rambling && ui.transcriptsShown.contains(id)
        // The AI panel's own move: the note flies out of its card, and back into it.
        YabCardZoom(showsList: listShown, id: id, isNew: note == nil, title: note?.title ?? "New note") {
            AlborNotesList(close: close)
        } pane: {
                VStack(spacing: 0) {
                    head(id: id, note: note)
                    if tabbed {
                        AlborNoteTabs(transcript: transcript) { on in
                            if on { ui.transcriptsShown.insert(id) } else { ui.transcriptsShown.remove(id) }
                        }
                        .id(id)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                    // Your own words stay behind the transcript: the cursor, the place in them and Undo.
                    ZStack {
                        Group {
                            AlborNoteTextEditor(editor: editor, text: note?.text ?? "", runs: note?.runs ?? [],
                                                placeholder: "Write a note", accent: accent,
                                                inset: AlborNotesMetrics.side, note: id,
                                                played: { play(id, from: $0) }) { text, runs in
                                store.write(text, runs, to: id, place: ui.noteDraftPlaces[id], folder: ui.noteDraftFolders[id])
                            }
                            .id(id)
                            .background(AlborNoteHeard(editor: editor))
                            // Under the placeholder of an empty note.
                            .overlay(alignment: .topLeading) {
                                if (note?.text ?? "").isEmpty, !rambling, ui.lectureSetup != id, records(id), note?.transcript == nil,
                                   AlborLectures.shared.lectures[id] == nil {
                                    Button { ui.lectureSetup = id } label: {
                                        HStack(spacing: 6) { AlborLectureDot(on: true); Text("Record a lecture") }
                                    }
                                    .buttonStyle(.yab(.secondary, .regular, capsule: true))
                                    .focusable(false)
                                    .padding(.leading, AlborNotesMetrics.side)
                                    // The text's own inset, its first line, then 14.
                                    .padding(.top, 4 + (19.6 * editor.zoom).rounded() + 14)
                                }
                            }
                            // Owner, 24 Dec 2026: at the foot of the note, where it is always in sight; it opens into a bar.
                            .overlay(alignment: .bottomTrailing) {
                                AlborNoteFormatBar(editor: editor, asked: $formatOpen, room: width - 2 * AlborNoteFormatBar.margin)
                                    .padding(AlborNoteFormatBar.margin)
                                    .onChange(of: formatOpen) { _, on in watchClicks(on) }
                                    .onDisappear { watchClicks(false) }
                            }
                        }
                        .opacity(transcript ? 0 : 1)
                        .allowsHitTesting(!transcript)
                        .accessibilityHidden(transcript)
                        if transcript {
                            AlborNoteTextEditor(editor: reader, text: note?.transcript ?? "", runs: note?.transcriptRuns ?? [],
                                                placeholder: AlborLectures.shared.current == id ? "The words appear here as they are said." : "",
                                                accent: accent, inset: AlborNotesMetrics.side, note: id + "#transcript",
                                                played: { play(id, from: $0) }, editable: false) { _, _ in }
                            .id(id + "#transcript")
                        }
                    }
                    if ui.lectureSetup == id, AlborLectures.shared.lectures[id] == nil {
                        AlborLectureSetup(start: { start($0, tab: $1, into: id) }, close: { ui.lectureSetup = nil })
                    } else {
                        AlborLectureCard(id: id)
                    }
                }
                .coordinateSpace(.named("notes"))   // the stage is a view of its own
        }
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
        .alborSpot("notes")
        .coordinateSpace(.named("notes"))
        .environment(\.alborIconLine, AlborNotesMetrics.iconLine)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onChange(of: id) { _, _ in formatOpen = false; typing = false }
        // One size for both, whichever it was changed in.
        .onChange(of: transcript) { _, on in
            formatOpen = false
            if on { reader.setZoom(editor.zoom) } else { editor.setZoom(reader.zoom) }
            // What is typed must not go into words you can't see.
            guard let view = editor.view, let window = view.window else { return }
            if on, window.firstResponder === view { typing = true; window.makeFirstResponder(nil) }
            if !on, typing { typing = false; window.makeFirstResponder(view) }
        }
        .onChange(of: rambling) { _, on in if on { ui.transcriptsShown.remove(ui.noteShown) } }
        // A summary or study notes went into your own words.
        .onChange(of: AlborLectures.shared.written.count) { ui.transcriptsShown.remove(AlborLectures.shared.written.id) }
        .onChange(of: ui.notesListOpen) { _, _ in formatOpen = false }
        .onChange(of: ui.notesFolderForm) { _, _ in formatOpen = false }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { debug($0.object as? String ?? "") }
        #endif
    }

    private var width: CGFloat { ui.fittedNotesWidth(in: .of(windowState.id), settings: nookSettings, card: !flush) }

    private func close() { withAnimation(YabPanelMotion.panel(open: false)) { ui.notesOpen = false } }

    // MARK: Lectures

    /// Whether one can be started now.
    private func records(_ id: String) -> Bool { AlborLectures.available && AlborLectures.shared.current == nil }

    /// A note has one lecture: asked for another, a new note takes it.
    private func record(_ id: String) {
        if AlborLectures.shared.lectures[id] != nil || store.note(id)?.transcript != nil { ui.newNote() }
        ui.lectureSetup = ui.noteShown
    }

    private func start(_ source: AlborLecture.Source, tab: UUID? = nil, into id: String) {
        ui.lectureSetup = nil
        let browserManager = browserManager, place = ui.noteDraftPlaces[id], folder = ui.noteDraftFolders[id]
        Task { await AlborLectures.shared.start(source, into: id, place: place, folder: folder, hush: tab.map { AlborTabHush($0, in: browserManager) }, tabs: { browserManager.alborTabSoundProcess }) }
    }

    private func play(_ id: String, from seconds: Double) -> Bool {
        AlborLectures.shared.hasAudio(id) && AlborLectures.shared.play(id, from: seconds)
    }

    // MARK: Head

    private func head(id: String, note: AlborNote?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                AlborNoteTitle(id: id, ui: ui, naming: $naming) { focusSoon() }
                    .id(id)
                    .frame(height: 20)
                    .yabZoom(.head)
                AlborNoteWhere(id: id, ui: ui)
            }
            .padding(.trailing, naming ? 0 : tools + 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) { HStack(spacing: 0) {
                // Owner, 16 Dec 2026: Ramble, talk and it's written here, tidied into paragraphs and lists.
                AlborMicButton(surface: .notes, insert: { editor.append($0) }, yab: true, side: 36)
                    .rambleSurface(.notes)
                AlborNotesHeadButton(title: "Your Notes", symbol: "clock") { ui.notesListOpen = true }
                Menu {
                    Button("New Note", systemImage: "square.and.pencil") { ui.newNote(); focusSoon() }
                    if AlborLectures.available { Button("Record a Lecture", systemImage: "waveform") { record(id) }.disabled(!records(id)) }
                    Divider()
                    if let note { AlborNoteMenu(note: note) } else { AlborNoteAttach(id: id, ui: ui) }
                } label: {
                    AlborNotesSymbol("ellipsis", size: 15).frame(width: 36, height: 36).contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.yab(.quiet, .large, tint: YabDesign.Palette.ink, icon: .round))
                .menuIndicator(.hidden)
                .fixedSize()
                .focusable(false)
                .accessibilityLabel("More")
                .alborSpot("notes-menu")
            }
            .modifier(AlborGlassCapsule())
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tools = $0 }
            .modifier(AlborStepsAside(away: naming)) }   // while you type the title it has their room
            AlborNotesHeadButton(title: "Close Notes", symbol: "xmark", size: 14, alone: true, action: close)
        }
        .padding(.leading, AlborNotesMetrics.side)
        .padding(.trailing, AlborNotesMetrics.sideButtons)
        .frame(height: AlborNotesMetrics.head)
    }

    private func focusSoon() { DispatchQueue.main.async { editor.focus() } }

    // MARK: Format

    /// The bar stays while you work in the note; a click outside the column, or Esc, puts it away.
    private func watchClicks(_ on: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        guard on else { return }
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
            guard event.window === windowState.window else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event }
                formatOpen = false
                return nil
            }
            let height = event.window?.contentView?.bounds.height ?? 0
            if !frame.contains(CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)) {
                formatOpen = false
            }
            return event
        }
    }

    #if DEBUG
    /// `notes-type:<words>` types into the note (⏎ for Return, ⇥ for Tab, ⌫ for Delete);
    /// `notes-keys:<words>` presses the keys themselves; `notes-press:<what>`
    /// presses a format on the whole note's selection; `notes-format`, `notes-list`, `notes-new`,
    /// `notes-zoom:<n>`, `notes-tab:<transcript|notes>`, `notes-lecture-setup`, `notes-dump`.
    private func debug(_ word: String) {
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
        // `notes-lecture:<recording>` plays a file into the recorder, into the shown note; without one it stops.
        // `notes-write:<summary|study>`.
        case "notes-lecture":
            let id = ui.noteShown
            if value.isEmpty { AlborLectures.shared.stop() } else if value == "tabs" { start(.tabs, tab: windowState.selectedItemID, into: id) } else {
                let place = ui.noteDraftPlaces[id], folder = ui.noteDraftFolders[id]
                Task { await AlborLectures.shared.debugStart(file: value, into: id, place: place, folder: folder) }
            }
        case "notes-lecture-pause": AlborLectures.shared.phase == .paused ? AlborLectures.shared.resume() : AlborLectures.shared.pause()
        case "notes-lecture-tabs":   // how every tab with a page sounds
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
            let lines = browserManager.tabs.sessions.map { s in
                let pages = browserManager.webViewCoordinator?.getAllWebViews(for: s.itemID) ?? []
                return "\(s.url.absoluteString.prefix(60)) plays=\(browserManager.alborPlaysSound(s)) native=\(pages.map(\.alborPlaysSound)) icon=\(s.isAudioMuted) muted=\(pages.map(\.isMuted)) here=\(s.itemID == windowState.selectedItemID)"
            }
            try? lines.joined(separator: "\n").write(toFile: directory + "/lecture-tabs.txt", atomically: true, encoding: .utf8)
        case "notes-lecture-setup": if ui.lectureSetup == nil { record(ui.noteShown) } else { ui.lectureSetup = nil }
        case "notes-tab": if value == "transcript" { ui.transcriptsShown.insert(ui.noteShown) } else { ui.transcriptsShown.remove(ui.noteShown) }
        case "notes-audio":
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
            try? AlborLectures.shared.debugAudio(value, ui.noteShown).write(toFile: directory + "/lecture.txt", atomically: true, encoding: .utf8)
        case "notes-write": AlborLectures.shared.write(value == "study" ? .study : .summary, for: ui.noteShown)
        case "notes-list": ui.notesListOpen.toggle()
        case "notes-folder" where !value.isEmpty:   // that folder's screen, made if there is none
            ui.notesFolder = (store.folders.first { $0.name == value } ?? store.createFolder(value, emoji: "icon:folder", tint: YabProjectCircle.next(after: store.folders.last?.tint))).id
            ui.notesListOpen = true
        // `notes-drop:<folder>`: the shown note let go over that folder, as the drag would.
        case "notes-drop":
            if let note = store.note(ui.noteShown), let folder = store.folders.first(where: { $0.name == value }) {
                _ = AlborNoteMoves.drop([AlborNoteMoves.dragged(note)], on: folder.id)
            }
        case "notes-back": ui.notesFolder = nil
        case "notes-folder": ui.notesFolderForm = ui.notesFolderForm == nil ? [] : nil
        case "notes-new": ui.newNote()
        // `notes-attach:<site|page|off>` as its ⋯ menu does; `notes-show:<title>` opens that note; `notes-state` says what is open.
        case "notes-attach": ui.attach(ui.noteShown, to: value == "site" ? ui.notesPlace.site : value == "page" ? ui.notesPlace.page : nil)
        case "notes-show": if let note = store.notes.first(where: { $0.title == value }) { ui.openNote(note) }
        case "notes-state":
            let title = store.note(ui.noteShown)?.title ?? "new", own = ui.attachment(of: ui.noteShown) ?? "nothing"
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
            try? "\(title) | \(own) | here \(ui.notesPlace.places)".write(toFile: directory + "/notes-state.txt", atomically: true, encoding: .utf8)
        case "notes-zoom": if let zoom = Double(value) { editor.setZoom(zoom) }
        case "notes-dump":
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
            try? (store.whole(of: ui.noteShown) ?? "none").write(toFile: directory + "/notes.txt", atomically: true, encoding: .utf8)
        default: break
        }
    }
    #endif
}

// MARK: - My notes and the transcript

/// Two tabs on one glass, the chosen one a capsule inset in it. It starts its own slide (see AlborNoteFormatBar.asked).
private struct AlborNoteTabs: View {
    let transcript: Bool
    let pick: (Bool) -> Void
    @State private var at = false

    var body: some View {
        HStack(spacing: 0) {
            tab("My notes", false)
            tab("Transcript", true)
        }
        .background {
            GeometryReader { space in
                Capsule().fill(YabDesign.Palette.ink.opacity(0.1))
                    .frame(width: space.size.width / 2)
                    .offset(x: at ? space.size.width / 2 : 0)
            }
        }
        .padding(2)
        .modifier(AlborGlassCapsule())
        .onChange(of: transcript, initial: true) { was, now in
            if was == now { at = now } else { withAnimation(YabPanelMotion.still ? nil : .spring(duration: 0.36, bounce: 0.2)) { at = now } }
        }
    }

    private func tab(_ name: String, _ value: Bool) -> some View {
        Button { pick(value) } label: {
            Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(YabDesign.Palette.ink)
                .frame(maxWidth: .infinity).frame(height: 28)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(transcript == value ? .isSelected : [])
    }
}

// MARK: - The title

/// Owner, 25 Dec 2026: click the title to change it. Return goes on to the note, Esc leaves the title as it was,
/// a click anywhere else keeps it. Emptied, the note goes by its first line again.
/// One field all along, so nothing is swapped for it when you click: the words stay where they are.
private struct AlborNoteTitle: NSViewRepresentable {
    let id: String
    let ui: AlborWindowUI
    @Binding var naming: Bool
    let next: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 16, weight: .semibold)
        field.textColor = NSColor(YabDesign.Palette.ink)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("Note title")
        field.delegate = context.coordinator
        field.begins = { [weak field, weak coordinator = context.coordinator] in if let field { coordinator?.begin(field) } }
        context.coordinator.watch(field)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.title = self
        guard !field.editing else { return }
        let note = AlborNotesStore.shared.note(id)
        let words = note.map { $0.isBlank ? "" : $0.title } ?? ""
        if field.stringValue != words { field.stringValue = words }
        field.hint(typing: false)
    }

    static func dismantleNSView(_ field: Field, coordinator: Coordinator) {
        coordinator.finish(field)
        coordinator.forget()
    }

    final class Field: NSTextField {
        var begins: () -> Void = {}
        fileprivate(set) var editing = false
        /// Only a click or `edit` starts it: opening Notes never puts the cursor here.
        private var asked = false
        override var acceptsFirstResponder: Bool { asked || editing }

        func edit() {
            asked = true
            defer { asked = false }
            window?.makeFirstResponder(self)
        }

        override func mouseDown(with event: NSEvent) {
            guard !editing else { return super.mouseDown(with: event) }
            edit()
            currentEditor()?.mouseDown(with: event)   // the cursor goes where you clicked
        }

        override func becomeFirstResponder() -> Bool {
            begins()
            guard super.becomeFirstResponder() else { return false }
            // Not the whole title selected, even for a moment.
            currentEditor()?.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
            return true
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

        func hint(typing: Bool) {
            placeholderAttributedString = NSAttributedString(string: "New note", attributes: [
                .font: font as Any, .foregroundColor: NSColor(typing ? YabDesign.Palette.faint : YabDesign.Palette.ink)])
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var title: AlborNoteTitle
        private var before = ""
        private var isNew = false
        private var clicks: Any?
        private var words: Any?

        init(_ title: AlborNoteTitle) { self.title = title }

        func begin(_ field: Field) {
            guard !field.editing else { return }
            field.editing = true
            let note = AlborNotesStore.shared.note(title.id)
            isNew = note == nil
            before = note.map { $0.name ?? ($0.isBlank ? "" : $0.title) } ?? ""
            if field.stringValue != before { field.stringValue = before }
            field.hint(typing: true)
            title.naming = true
            clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak field] event in
                MainActor.assumeIsolated {
                    guard let self, let field else { return }
                    if event.window !== field.window || !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) { self.finish(field) }
                }
                return event
            }
        }

        /// Keeps what was typed, and leaves the field.
        func finish(_ field: Field) {
            guard field.editing else { return }
            field.editing = false
            if let clicks { NSEvent.removeMonitor(clicks) }
            clicks = nil
            let typed = field.stringValue, store = AlborNotesStore.shared
            // Not a note that was deleted meanwhile.
            if typed != before, isNew || store.note(title.id) != nil {
                store.name(title.id, typed, place: title.ui.noteDraftPlaces[title.id], folder: title.ui.noteDraftFolders[title.id])
            }
            if field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
            field.stringValue = store.note(title.id).map { $0.isBlank ? "" : $0.title } ?? ""
            field.hint(typing: false)
            title.naming = false
        }

        func controlTextDidEndEditing(_ note: Notification) { if let field = note.object as? Field { finish(field) } }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard let field = control as? Field else { return false }
            switch command {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                finish(field)
                title.next()
            case #selector(NSResponder.cancelOperation(_:)):
                field.stringValue = before
                finish(field)
            default: return false
            }
            return true
        }

        func watch(_ field: Field) {
            #if DEBUG
            // `notes-title` starts it; `notes-title:<words>` types (⏎ Return, ⎋ Esc, ⌫ all of it); `notes-title-end` is a click elsewhere.
            words = NotificationCenter.default.addObserver(forName: .alborDebugCommand, object: nil, queue: .main) { [weak self, weak field] note in
                let word = note.object as? String ?? ""
                MainActor.assumeIsolated {
                    guard let self, let field, field.window != nil else { return }
                    if word == "notes-title" { field.edit() }
                    if word == "notes-title-end" { self.finish(field) }
                    guard word.hasPrefix("notes-title:"), let editor = field.currentEditor() as? NSTextView else { return }
                    for c in word.dropFirst("notes-title:".count) {
                        switch c {
                        case "⏎": editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                        case "⎋": editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                        case "⌫": editor.selectAll(nil); editor.deleteBackward(nil)
                        default: editor.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0))
                        }
                    }
                }
            }
            #endif
        }

        func forget() { if let words { NotificationCenter.default.removeObserver(words) }; words = nil }
    }
}

/// The head's buttons, out of the title's way while you type it: into a blur towards the right, as the Aa bar's tools go,
/// and back the same way. They start their own animation (see AlborNoteFormatBar.asked).
private struct AlborStepsAside: ViewModifier {
    let away: Bool
    @State private var gone = false

    func body(content: Content) -> some View {
        content
            .blur(radius: gone ? 6 : 0)
            .scaleEffect(gone && !YabPanelMotion.still ? 0.9 : 1, anchor: .trailing)
            .opacity(gone ? 0 : 1)
            .offset(x: gone && !YabPanelMotion.still ? 14 : 0)
            .allowsHitTesting(!gone)
            .accessibilityHidden(gone)
            .onChange(of: away, initial: true) { was, now in
                if was == now { gone = now } else { withAnimation(now ? .easeOut(duration: 0.16) : .spring(duration: 0.36, bounce: 0.2)) { gone = now } }
            }
    }
}

// MARK: - Where a note is attached

/// Under the title: the site or page the note is attached to. Where this page and site have others too, how many,
/// and a menu to go between them.
private struct AlborNoteWhere: View {
    let id: String
    let ui: AlborWindowUI

    var body: some View {
        let place = ui.notesPlace, store = AlborNotesStore.shared
        let page = store.notes(attachedTo: [place.page].compactMap { $0 }), site = store.notes(attachedTo: [place.site].compactMap { $0 })
        let here = page + site
        let own = ui.attachment(of: id)
        Group {
            if let first = here.first, here.count > 1 || first.id != id {
                // A new note attached here, not written yet, is one of them.
                let count = here.count + (own.map(place.places.contains) == true && !here.contains { $0.id == id } ? 1 : 0)
                let many = count == 1 ? "1 note" : "\(count) notes"
                // Beside the buttons there is little room: the site's name goes before the number does.
                ViewThatFits(in: .horizontal) {
                    menu("\(AlborNotesList.name(of: place.site ?? place.page ?? "")) · \(many)", page: page, site: site)
                    menu("\(many) here", page: page, site: site)
                }
            } else if let own {
                Text(AlborNotesList.name(of: own)).lineLimit(1).truncationMode(.middle)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(YabDesign.Palette.muted)
        .frame(height: 16)
    }

    private func menu(_ label: String, page: [AlborNote], site: [AlborNote]) -> some View {
        Menu {
            if !page.isEmpty, !site.isEmpty {
                Section("This page") { rows(page) }
                Section("This site") { rows(site) }
            } else { rows(page + site) }
        } label: {
            HStack(spacing: 4) {
                Text(label).lineLimit(1)
                AlborNotesSymbol("chevron.up.chevron.down", size: 8, weight: .semibold)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .focusable(false)
        .accessibilityLabel("Notes attached here")
    }

    private func rows(_ notes: [AlborNote]) -> some View {
        ForEach(notes) { note in Toggle(note.title, isOn: Binding(get: { note.id == id }, set: { _ in ui.openNote(note) })) }
    }
}

/// Attach to This Site, Attach to This Page and Detach, in a note's menu.
struct AlborNoteAttach: View {
    let id: String
    let ui: AlborWindowUI

    var body: some View {
        let own = ui.attachment(of: id)
        if let site = ui.notesPlace.site, site != own { Button("Attach to This Site", systemImage: "globe") { ui.attach(id, to: site) } }
        if let page = ui.notesPlace.page, page != own { Button("Attach to This Page", systemImage: "link") { ui.attach(id, to: page) } }
        if let own { Button("Detach from \(AlborNotesList.name(of: own))", systemImage: "xmark") { ui.attach(id, to: nil) } }
    }
}

// MARK: - The Aa bar

/// Aa on its own round glass; a click draws the glass out into a bar, its buttons coming out of a blur from Aa's side.
struct AlborNoteFormatBar: View {
    static let margin: CGFloat = 12
    static let height: CGFloat = 36
    /// What the note keeps free under its last line: the button and the space around it.
    static let foot: CGFloat = height + 2 * margin
    static var motion: Animation? { YabPanelMotion.still ? nil : .spring(duration: 0.42, bounce: 0.24) }

    let editor: AlborNoteEditor
    /// Whether it should be open; `open` is what is drawn. The note is in a hosting view of its own, and an animation
    /// started outside that is lost on the way in: so the bar starts its own.
    @Binding var asked: Bool
    @State private var open = false
    /// The widest it can be. With less than `wide` the four lists share one button.
    let room: CGFloat
    private static let wide: CGFloat = 384

    var body: some View {
        let lists = room >= Self.wide
        HStack(spacing: 0) {
            if open {
                // 4 around: a 28 capsule in the 36 one, concentric.
                HStack(spacing: 2) {
                    style.modifier(Arrives(3))
                    line.modifier(Arrives(3))
                    HStack(spacing: 2) {
                        trait("Bold", "bold", .bold, "⌘B")
                        trait("Italic", "italic", .italic, "⌘I")
                        trait("Underline", "underline", .underline, "⌘U")
                        trait("Strikethrough", "strikethrough", .strike, "⇧⌘X")
                    }
                    .modifier(Arrives(2))
                    line.modifier(Arrives(1))
                    Group {
                        if lists {
                            HStack(spacing: 2) { ForEach(Self.lists, id: \.name) { list($0) } }
                        } else {
                            listMenu
                        }
                    }
                    .modifier(Arrives(1))
                }
                .padding(.leading, 4)
                .fixedSize()
            }
            Button { asked.toggle() } label: {
                ZStack {
                    if open { AlborNotesSymbol("xmark", size: 13).transition(Self.swap) }
                    else { AlborNotesSymbol("textformat.size", size: 15).transition(Self.swap) }
                }
            }
            .buttonStyle(.yab(.quiet, .large, tint: YabDesign.Palette.ink, icon: .round))
            .focusable(false)
            .accessibilityLabel(open ? "Close Format" : "Format")
            .alborHelp(open ? "Close" : "Format")
        }
        .frame(height: Self.height)
        .clipShape(Capsule())
        .modifier(AlborGlassCapsule())
        .onChange(of: asked, initial: true) { was, now in
            if was == now { open = now } else { withAnimation(Self.motion) { open = now } }
        }
    }

    private static var swap: AnyTransition { YabPanelMotion.still ? .opacity : AnyTransition(.blurReplace) }

    /// One after the other, the nearest to Aa first; all leave at once.
    private struct Arrives: ViewModifier {
        let order: Double
        init(_ order: Double) { self.order = order }
        func body(content: Content) -> some View {
            content.transition(AlborNoteFormatBar.arrives(order))
        }
    }
    private static func arrives(_ order: Double = 0) -> AnyTransition {
        YabPanelMotion.still ? .opacity : .asymmetric(
            insertion: .modifier(active: Haze(on: true), identity: Haze(on: false))
                .animation(.spring(duration: 0.36, bounce: 0.2).delay(0.03 + order * 0.035)),
            removal: .modifier(active: Haze(on: true), identity: Haze(on: false)).animation(.easeOut(duration: 0.14)))
    }
    private struct Haze: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            content.blur(radius: on ? 6 : 0).scaleEffect(on ? 0.8 : 1).opacity(on ? 0 : 1).offset(x: on ? 14 : 0)
        }
    }

    // MARK: What's in it

    private var line: some View {
        Rectangle().fill(NookDesign.Surface.hairline).frame(width: NookDesign.Size.hairlineWidth, height: 16).padding(.horizontal, 3)
    }

    private var styleName: String {
        switch editor.kind {
        case .title: "Title"
        case .heading: "Heading"
        case .quote: "Quote"
        default: "Body"
        }
    }

    private var style: some View {
        Menu {
            pick("Title", editor.kind == .title) { editor.set(.title) }
            pick("Heading", editor.kind == .heading) { editor.set(.heading) }
            pick("Body", editor.kind == nil && editor.list == nil) { editor.set(nil) }
            Divider()
            Section("Text Size: \(Int((editor.zoom * 100).rounded()))%") {
                Button("Larger", systemImage: "plus") { editor.step(1) }.disabled(editor.zoom >= AlborNoteEditor.zooms.upperBound)
                Button("Smaller", systemImage: "minus") { editor.step(-1) }.disabled(editor.zoom <= AlborNoteEditor.zooms.lowerBound)
                Button("Back to 100%") { editor.setZoom(1) }.disabled(editor.zoom == 1)
            }
        } label: {
            HStack(spacing: 4) {
                Text(styleName).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
                AlborNotesSymbol("chevron.up.chevron.down", size: 8, weight: .semibold)
            }
            .padding(.horizontal, 10)
        }
        .menuStyle(.button).buttonStyle(Cell(on: false, width: nil)).menuIndicator(.hidden).fixedSize().focusable(false)
        .accessibilityLabel("Text Style").alborHelp("Text style and size")
    }

    private struct Kind { let name: String, symbol: String, list: AlborNoteList? }
    /// Quote is a kind of line, not a list, but sits with them.
    private static let lists = [Kind(name: "Bulleted List", symbol: "list.bullet", list: .bullet),
                                Kind(name: "Numbered List", symbol: "list.number", list: .number(1)),
                                Kind(name: "Checklist", symbol: "checklist", list: .check(false)),
                                Kind(name: "Quote", symbol: "text.quote", list: nil)]

    private func isOn(_ kind: Kind) -> Bool { kind.list.map { $0.isLike(editor.list) } ?? (editor.kind == .quote) }
    private func press(_ kind: Kind) {
        if let list = kind.list { editor.toggle(list) } else { editor.set(editor.kind == .quote ? nil : .quote) }
    }

    private func list(_ kind: Kind) -> some View { cell(kind.name, kind.symbol, on: isOn(kind)) { press(kind) } }

    private var listMenu: some View {
        let current = Self.lists.first(where: isOn)
        return Menu {
            ForEach(Self.lists, id: \.name) { kind in
                Toggle(isOn: Binding(get: { isOn(kind) }, set: { _ in press(kind) })) { Text(kind.name) }
            }
        } label: {
            HStack(spacing: 4) {
                AlborNotesSymbol(current?.symbol ?? "list.bullet", size: 13)
                AlborNotesSymbol("chevron.up.chevron.down", size: 8, weight: .semibold)
            }
            .padding(.horizontal, 8)
        }
        .menuStyle(.button).buttonStyle(Cell(on: current != nil, width: nil)).menuIndicator(.hidden).fixedSize().focusable(false)
        .accessibilityLabel("Lists").alborHelp("Lists")
    }

    private func pick(_ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Toggle(name, isOn: Binding(get: { on }, set: { _ in action() }))
    }

    private func trait(_ name: String, _ symbol: String, _ trait: AlborNoteTraits, _ keys: String) -> some View {
        cell("\(name) \(keys)", symbol, on: editor.traits.contains(trait)) { editor.toggle(trait) }
    }

    private func cell(_ name: String, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { AlborNotesSymbol(symbol, size: 13) }
            .buttonStyle(Cell(on: on, width: 28))
            .focusable(false)
            .accessibilityLabel(name)
            .accessibilityAddTraits(on ? .isSelected : [])
            .alborHelp(name)
    }

    private struct Cell: ButtonStyle {
        let on: Bool
        let width: CGFloat?
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(YabDesign.Palette.ink)
                .frame(width: width, height: 28)
                .background(Capsule().fill(Color.primary.opacity(on ? 0.14 : configuration.isPressed ? 0.1 : hovering && enabled ? 0.06 : 0)))
                .contentShape(Capsule())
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
