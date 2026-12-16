// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotes.swift
//  Albor
//
//  The notes panel (spacing plan §5, wireframe "Notes open"): a flat card on the right that
//  pushes the page, one plain-text note per scope (this space / this site / this page).
//

import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI

// MARK: - Storage

/// Notes saved as one JSON file in Application Support, written shortly after typing stops.
@MainActor @Observable
final class AlborNotesStore {
    static let shared = AlborNotesStore()

    private(set) var notes: [String: String] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("notes.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            notes = decoded
        }
    }

    func text(for key: String) -> String { notes[key] ?? "" }

    func set(_ text: String, for key: String) {
        notes[key] = text.isEmpty ? nil : text
        saveTask?.cancel()
        saveTask = Task { [notes] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(notes) else { return }
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}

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
    var notesOpen = false
    /// Albor (owner, 12 Dec 2026): a page's own full screen (YouTube's player) fills the window:
    /// no sidebar, toolbar or card, and the window goes full screen (AlborPageFullScreen).
    var pageFullScreen = false
    /// The bookmark the ⌘D card shows, while it's open.
    var bookmarkCardID: UUID?
    /// The ⌘D bookmark card is open: the field's hover buttons stay shown under it.
    var bookmarkCardOpen: Bool { bookmarkCardID != nil }
    /// Ask Albor's full page is showing in the page card.
    var askOpen = false
    /// Full screen: the window background goes solid (no desktop to show through).
    var fullScreen = false
    /// The pointer is over the window buttons (they show; Zen's resting dots hide).
    var lightsHover = false
    /// The toolbar's address field, in window coordinates: the address panel grows from it.
    var addressFrame: CGRect = .zero
    var notesScope: AlborNotesScope = .space
    var notesWidth: CGFloat = AlborNotesMetrics.defaultWidth
}

enum AlborNotesMetrics {
    static let defaultWidth: CGFloat = 238
    static let minWidth: CGFloat = 200
    static let maxWidth: CGFloat = 480
    static let header: CGFloat = 40          // the toolbar's band: centre y 27
    static let inset: CGFloat = 6            // close button from the right (28 centred in 40)
    static let textInset: CGFloat = 8
    static let gap: CGFloat = NookDesign.Chrome.pageInset   // window edge, and page ↔ notes
}

// MARK: - Panel

struct AlborNotesPanel: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var dragStart: CGFloat?

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }
    private var store: AlborNotesStore { .shared }

    /// The note this panel edits, by scope; nil when the scope has nothing to attach to.
    private var key: String? {
        let url = browserManager.tabs.selectedSession(in: windowState)?.url
        switch ui.notesScope {
        case .space: return windowState.spaceID.map { "space:\($0.uuidString)" }
        case .site: return url?.host().map { "site:\($0)" }
        case .page: return url.map { "page:\($0.absoluteString)" }
        }
    }

    var body: some View {
        // Like Nook's AI panel: no card, straight on the window's background.
        VStack(spacing: 0) {
            header
            if let key {
                TextEditor(text: Binding(get: { store.text(for: key) }, set: { store.set($0, for: key) }))
                    .font(NookDesign.Font.body)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, AlborNotesMetrics.textInset - 5)   // TextEditor's own 5pt line inset
                    .padding(.top, 4)
                    .padding(.bottom, NookDesign.Chrome.pageInset)
                    .id(key)
            } else {
                Text("Open a page to keep notes for it.")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, AlborLayout.toolbarTop)
        .frame(width: ui.notesWidth)
        .overlay(alignment: .leading) { resizeHandle }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(AlborNotesScope.allCases, id: \.self) { scope in
                    Button(scope.title) { ui.notesScope = scope }
                }
            } label: {
                HStack(spacing: NookDesign.Spacing.xs) {
                    Text("Notes").font(NookDesign.Font.label)
                    Text(ui.notesScope.title.lowercased()).foregroundStyle(.secondary)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            Spacer(minLength: 0)
            // Owner, 16 Dec 2026: Ramble, talk and it's written here, tidied into paragraphs and lists.
            AlborMicButton(surface: .notes) { spoken in
                guard let key else { return }
                let current = store.text(for: key)
                store.set(current + (current.isEmpty || current.hasSuffix("\n") ? "" : "\n") + spoken, for: key)
            }
            .rambleSurface(.notes)
            Button {
                withAnimation(NookDesign.Motion.standard) { ui.notesOpen = false }
            } label: { Label { Text("Close Notes") } icon: { AlborIcon(.close) } }
            .nookIconButtons()   // the AI panel's close button
        }
        .padding(.leading, AlborNotesMetrics.textInset)
        .padding(.trailing, AlborNotesMetrics.inset)
        .frame(height: AlborNotesMetrics.header)
    }

    /// Drag the card's left edge; past the ends it gives a little and springs back (rubber band).
    private var resizeHandle: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if dragStart == nil { dragStart = ui.notesWidth }
                        let raw = (dragStart ?? ui.notesWidth) - value.translation.width
                        ui.notesWidth = Self.rubberBand(raw)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        withAnimation(NookDesign.Motion.spring) {
                            ui.notesWidth = min(max(ui.notesWidth, AlborNotesMetrics.minWidth), AlborNotesMetrics.maxWidth)
                        }
                    }
            )
    }

    private static func rubberBand(_ raw: CGFloat) -> CGFloat {
        let lo = AlborNotesMetrics.minWidth, hi = AlborNotesMetrics.maxWidth
        if raw < lo { return lo - (lo - raw) * 0.3 }
        if raw > hi { return hi + (raw - hi) * 0.3 }
        return raw
    }
}

/// A 28 × 28 r12 icon button (spacing plan: toolbar and panel buttons).
struct NookIconButtonStyleAlbor: ButtonStyle {
    var on = false
    /// 12 off the toolbar; on it, `TopBarMetrics.buttonRadius`, concentric with the bar's corner.
    var radius: CGFloat = 12
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        configuration.label
            .environment(\.alborIconHover, hovering)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 28, height: 28)
            .background {
                if on {
                    // Active is shown by raising (wireframe), never by colour.
                    shape.fill(NookDesign.Surface.raised)
                        .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                        .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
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
            withAnimation(NookDesign.Motion.standard) { ui.notesOpen.toggle() }
        } label: { Label { Text("Notes") } icon: { AlborIcon(.notes, filled: ui.notesOpen, animated: false) } }   // still (owner, 12 Dec 2026)
        .labelStyle(.iconOnly)
        .foregroundStyle(color)
        .buttonStyle(NookIconButtonStyleAlbor(on: ui.notesOpen, radius: radius))
        .alborHelp("Notes")
    }
}
