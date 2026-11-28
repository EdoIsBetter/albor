// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNewTabPage.swift
//  Albor
//
//  The brand moment (spacing plan §5c, wireframe "New tab"): the gold Dawn mark, a greeting,
//  one search field, a faint big mark and paper grain. Shown in the page card whenever the space
//  has no tab showing.
//

import SwiftUI
import UniformTypeIdentifiers
import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import NookSettings

enum AlborNewTab {
    // Wireframe "New tab" (round-1.src.html), sizes measured on the glyph, not the SVG's box.
    static let gold = Color(red: 0xEE / 255, green: 0xB0 / 255, blue: 0x48 / 255)   // #EEB048, the only gold
    static let paperLight = Color(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF9 / 255) // #FFFDF9, the warm surface
    /// The SVG's glyph spans x 14–106, y 22.33–97.67 of its 120 box: the box is 120/92 of the glyph.
    static let boxPerGlyph: CGFloat = 120 / 92
    static let mark: CGFloat = 76
    static let markSlackBelow: CGFloat = mark * boxPerGlyph * (120 - 97.67) / 120
    static let markToGreeting: CGFloat = 14
    static let greetingToField: CGFloat = 18
    static let field: CGFloat = 44
    static let fieldRadius: CGFloat = NookDesign.Radius.control   // 14 (brand v2 soft control)
    /// Shortcut tiles under the field: the space's favorites (brand v2 sketch).
    static let fieldToShortcuts: CGFloat = 18
    static let shortcutTile: CGFloat = 44
    static let shortcutWidth: CGFloat = 56     // tile + room for its caption
    static let shortcutGap: CGFloat = 10
    static let shortcutCaptionGap: CGFloat = 6
    static let maxShortcuts = 6
    /// The Customize chip: 28 tall, 12 from the card's bottom-right corner.
    static let customizeHeight: CGFloat = 28
    static let customizeInset: CGFloat = 12
    static let noteMaxLines = 4
    // Placement from the user's reference (Dia's new tab): the field about half the page wide,
    // its centre at 42% of the page's height, the mark just above.
    static let fieldWidthShare: CGFloat = 0.49
    static let fieldMinWidth: CGFloat = 400
    static let fieldMaxWidth: CGFloat = 600
    static let fieldCentre: CGFloat = 0.42
    static let fieldSideMargin: CGFloat = 48
    /// The big mark: 520 on its glyph box, its box's right edge 150 and bottom 210 past the card.
    static let watermark: CGFloat = 520
    static let watermarkPastRight: CGFloat = 150
    static let watermarkPastBottom: CGFloat = 210

    /// The URL a new tab opens on: blank, marked so the page card shows the new tab page over it.
    static let url = URL(string: "about:blank#albor-new-tab")!

    static func isNewTab(_ url: URL?) -> Bool {
        (url?.absoluteString.hasPrefix("about:blank") ?? false) && !AlborSettingsTab.isSettings(url)
    }

    /// New Tab / ⌘T: a real tab in the sidebar, showing the new tab page, its field focused.
    @MainActor static func open(in window: BrowserWindowState?, tabs: TabsController) {
        guard let window else { return }
        _ = tabs.open(url: url, in: window, placement: .newTab, title: "New Tab")
    }
}

/// What the new tab page shows; set from its Customize panel, kept for every window.
enum AlborNewTabBackground: String, CaseIterable {
    case paper, colour, photo, plain
    var title: String {
        switch self {
        case .paper: "Paper"
        case .colour: "Colour"
        case .photo: "Photo"
        case .plain: "Plain"
        }
    }
}

enum AlborNewTabKeys {
    static let background = "albor.newTab.background"
    static let greeting = "albor.newTab.greeting"
    static let name = "albor.newTab.name"
    static let clock = "albor.newTab.clock"
    static let shortcuts = "albor.newTab.shortcuts"
    static let note = "albor.newTab.note"
    static let watermark = "albor.newTab.watermark"
    static let photoVersion = "albor.newTab.photoVersion"

    /// The chosen photo, copied into Application Support so it survives the original moving.
    static var photoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("new-tab-photo")
    }
}

struct AlborNewTabPage: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.alborSpaceTint) private var spaceTint
    @State private var query = ""
    @State private var showCustomize = false
    @State private var fieldFrame: CGRect = .zero
    @Environment(CommandPalette.self) private var commandPalette
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    @AppStorage(AlborNewTabKeys.background) private var background = AlborNewTabBackground.colour.rawValue
    @AppStorage(AlborNewTabKeys.greeting) private var showGreeting = true
    @AppStorage(AlborNewTabKeys.name) private var name = ""
    @AppStorage(AlborNewTabKeys.clock) private var showClock = false
    @AppStorage(AlborNewTabKeys.shortcuts) private var showShortcuts = true
    @AppStorage(AlborNewTabKeys.note) private var showNote = false
    @AppStorage(AlborNewTabKeys.watermark) private var showWatermark = true
    @AppStorage(AlborNewTabKeys.photoVersion) private var photoVersion = 0

    private var backgroundMode: AlborNewTabBackground { AlborNewTabBackground(rawValue: background) ?? .paper }

    var body: some View {
        GeometryReader { geo in
            let side = AlborNewTab.watermark * AlborNewTab.boxPerGlyph   // the SVG box around a 520 glyph
            ZStack {
                backdrop
                // The faint big mark, bleeding off the bottom right. Darker than the card, so it
                // recedes (wireframe: #888 at 6% on light).
                if showWatermark && backgroundMode != .photo {
                    Image("AlborMark")
                        .resizable()
                        .renderingMode(.template)
                        .foregroundStyle(scheme == .dark ? Color.black.opacity(0.22) : Color(white: 0x88 / 255).opacity(0.06))
                        .frame(width: side, height: side)
                        .position(x: geo.size.width + AlborNewTab.watermarkPastRight - AlborNewTab.watermark / 2,
                                  y: geo.size.height + AlborNewTab.watermarkPastBottom - AlborNewTab.watermark / 2)
                        .allowsHitTesting(false)
                }

                // The field's centre sits at 42% of the card; mark (or clock) and greeting hang
                // above it, shortcuts and the space's note below it.
                field(width: fieldWidth(for: geo.size.width))
                    .overlay(alignment: .top) {
                        heading
                            .fixedSize()
                            // The stack's bottom lands 18 above the field's top.
                            .alignmentGuide(.top) { d in d[.bottom] + AlborNewTab.greetingToField }
                    }
                    .overlay(alignment: .bottom) {
                        below(width: fieldWidth(for: geo.size.width))
                            // Its top lands 18 below the field's bottom.
                            .alignmentGuide(.bottom) { d in d[.top] - AlborNewTab.fieldToShortcuts }
                    }
                    .position(x: geo.size.width / 2, y: geo.size.height * AlborNewTab.fieldCentre)

                customizeButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(AlborNewTab.customizeInset)
            }
            .clipped()
        }
        .onAppear { focused = true }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            switch note.object as? String {
            case "newtab-customize": showCustomize = true
            case "newtab-field": commandPalette.openFromAddressField(nil, frame: fieldFrame, prefill: "jen", inline: true)
            case "newtab-all":
                background = AlborNewTabBackground.colour.rawValue
                showClock = true; showNote = true; showGreeting = true; name = "Edo"
            case "newtab-reset":
                background = AlborNewTabBackground.colour.rawValue
                showClock = false; showNote = false; name = ""
            default: break
            }
        }
        #endif
    }

    // MARK: Pieces

    @ViewBuilder
    private var backdrop: some View {
        let base = scheme == .dark ? NookDesign.Surface.raised : AlborNewTab.paperLight
        switch backgroundMode {
        case .paper:
            base.overlay(paper)
        case .colour:
            // Morning light in the space colour from the top (brand: tints only as glow, ≤35%).
            base.overlay(paper)
                // Gentle by default (28 Nov 2026): about half the strength it had.
                .overlay(LinearGradient(colors: [(spaceTint ?? AlborNewTab.gold).opacity(scheme == .dark ? 0.16 : 0.12), .clear],
                                        startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7)))
        case .photo:
            if let image = NSImage(contentsOf: AlborNewTabKeys.photoURL) {
                base.overlay(Image(nsImage: image).resizable().scaledToFill())
                    // A veil keeps the greeting and field readable on any photo.
                    .overlay((scheme == .dark ? Color.black : Color.white).opacity(0.28))
                    .id(photoVersion)
            } else {
                base.overlay(paper)
            }
        case .plain:
            base
        }
    }

    /// Fine paper grain over the whole card (brand brief: finer and lighter on new tab).
    private var paper: some View {
        Image("AlborPaper")
            .resizable(resizingMode: .tile)
            .opacity(scheme == .dark ? 0.16 : 0.3)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var heading: some View {
        VStack(spacing: 0) {
            if showClock {
                // The clock takes the mark's place; it updates each minute.
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 56, weight: .light, design: .rounded))
                        .monospacedDigit()
                }
            } else {
                Image("AlborMark")
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(AlborNewTab.gold)
                    .frame(width: AlborNewTab.mark * AlborNewTab.boxPerGlyph, height: AlborNewTab.mark * AlborNewTab.boxPerGlyph)
            }
            if showGreeting || showClock {
                Text(headline)
                    .font(.system(size: showClock ? 15 : 24, weight: showClock ? .medium : .semibold))
                    .foregroundStyle(showClock ? .secondary : .primary)
                    // From the glyph's own bottom edge, not the SVG box's.
                    .padding(.top, showClock ? 2 : AlborNewTab.markToGreeting - AlborNewTab.markSlackBelow)
            }
        }
    }

    private var headline: String {
        let hello = name.trimmingCharacters(in: .whitespaces).isEmpty ? greeting : "\(greeting), \(name.trimmingCharacters(in: .whitespaces))"
        guard showClock else { return hello }
        let date = Date().formatted(.dateTime.weekday(.wide).day().month(.wide))
        return showGreeting ? "\(hello) · \(date)" : date
    }

    private func below(width: CGFloat) -> some View {
        VStack(spacing: AlborNewTab.fieldToShortcuts) {
            if showShortcuts { shortcuts.fixedSize() }
            if showNote { AlborNewTabNote(width: width) }
        }
    }

    private var customizeButton: some View {
        Button { showCustomize.toggle() } label: {
            Label { Text("Customize") } icon: { AlborIcon(.wand, size: 14) }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: AlborNewTab.customizeHeight)
        }
        .buttonStyle(AlborNewTabChipStyle())
        .popover(isPresented: $showCustomize, arrowEdge: .top) {
            AlborNewTabCustomize()
        }
        .help("Customize the new tab page")
    }

    private func fieldWidth(for page: CGFloat) -> CGFloat {
        let wanted = min(max(page * AlborNewTab.fieldWidthShare, AlborNewTab.fieldMinWidth), AlborNewTab.fieldMaxWidth)
        return min(wanted, page - AlborNewTab.fieldSideMargin * 2)
    }

    private func field(width: CGFloat) -> some View {
        let shape = NookDesign.Radius.shape(AlborNewTab.fieldRadius)
        return HStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(.search, size: 15).foregroundStyle(.secondary)
            TextField("Search or enter address", text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(open)
                // Typing hands over to the address panel, grown on this field: the same
                // suggestions and Ask Albor as the toolbar's.
                .onChange(of: query) { _, text in
                    guard !text.isEmpty, !commandPalette.isVisible else { return }
                    commandPalette.openFromAddressField(nil, frame: fieldFrame, prefill: text, inline: true)
                    query = ""
                }
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, AlborNewTab.fieldRadius)
        .frame(width: width, height: AlborNewTab.field)
        // The whole field's frame: the address panel opens exactly on it, as the field grown.
        .background(GeometryReader { geo in
            Color.clear.onChange(of: geo.frame(in: .global), initial: true) { _, frame in
                fieldFrame = frame
                // Grown, it follows the field (a resize, the sidebar or library opening).
                if commandPalette.isVisible && commandPalette.alborInline { commandPalette.alborAnchorFrame = frame }
            }
        })
        .contentShape(shape)
        .onTapGesture { commandPalette.openFromAddressField(nil, frame: fieldFrame, inline: true) }
        // Albor brand v2: a soft filled control in the space colour.
        .nookControlSurface(in: shape)
        // While it is grown, the panel is the field: this one steps aside.
        .opacity(commandPalette.isVisible && commandPalette.alborInline ? 0 : 1)
        // The page going (another tab, another space) takes the grown field with it.
        .onDisappear { if commandPalette.isVisible && commandPalette.alborInline { commandPalette.close() } }
    }

    /// The space's favorites as soft tiles; clicking one opens it, as its sidebar tile does.
    @ViewBuilder
    private var shortcuts: some View {
        let items = windowState.spaceID.map { browserManager.tabs.favorites(of: $0) } ?? []
        if !items.isEmpty {
            HStack(alignment: .top, spacing: AlborNewTab.shortcutGap) {
                ForEach(items.prefix(AlborNewTab.maxShortcuts), id: \.id) { item in
                    AlborShortcutTile(item: item)
                }
            }
        }
    }

    /// Same as the address bar: a URL opens, anything else searches with the chosen engine.
    private func open() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
        guard let url = URL(string: normalizeURL(text, queryTemplate: template)) else { return }
        // Loads in this tab, as typing in a browser's new tab does.
        let onNewTab = AlborNewTab.isNewTab(browserManager.tabs.selectedSession(in: windowState)?.url)
        _ = browserManager.tabs.open(url: url, in: windowState, placement: onNewTab ? .replaceCurrent : .newTab)
        query = ""
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}


/// One new-tab shortcut: a 44 soft tile with the site's icon, its name under it.
private struct AlborShortcutTile: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    let item: Item
    @State private var hovering = false

    var body: some View {
        let tile = NookDesign.Radius.shape(NookDesign.Radius.control)
        Button {
            browserManager.tabs.select(item.id, in: windowState)
        } label: {
            VStack(spacing: AlborNewTab.shortcutCaptionGap) {
                ItemFavicon(item: item, session: browserManager.tabs.session(for: item.id))
                    .frame(width: 20, height: 20)
                    .frame(width: AlborNewTab.shortcutTile, height: AlborNewTab.shortcutTile)
                    .nookControlSurface(in: tile)
                    .overlay(tile.fill(hovering ? NookDesign.Surface.fill : .clear))
                Text(browserManager.tabs.title(for: item))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: AlborNewTab.shortcutWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(browserManager.tabs.title(for: item))
    }
}

/// The Customize chip: a soft capsule, lighter on hover; its icon plays on hover.
private struct AlborNewTabChipStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.alborIconHover, hovering)
            .foregroundStyle(.secondary)
            .nookControlSurface(in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).fill(configuration.isPressed ? NookDesign.Surface.fillPressed : hovering ? NookDesign.Surface.fill : .clear))
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

/// This space's note on the new tab page; a click opens the notes panel on it.
private struct AlborNewTabNote: View {
    @Environment(BrowserWindowState.self) private var windowState
    let width: CGFloat
    @State private var hovering = false

    var body: some View {
        let text = windowState.spaceID.map { AlborNotesStore.shared.text(for: "space:\($0.uuidString)") } ?? ""
        let shape = NookDesign.Radius.shape(NookDesign.Radius.control)
        Button {
            let ui = AlborWindowUI.of(windowState.id)
            ui.notesScope = .space
            withAnimation(NookDesign.Motion.standard) { ui.notesOpen = true }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    AlborIcon(.notes, size: 14).environment(\.alborIconHover, hovering)
                    Text("This space's note").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                Text(text.isEmpty ? "Write a note for this space" : text)
                    .font(.system(size: 13))
                    .foregroundStyle(text.isEmpty ? .tertiary : .primary)
                    .lineLimit(AlborNewTab.noteMaxLines)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(width: width, alignment: .leading)
            .nookControlSurface(in: shape)
            .overlay(shape.fill(hovering ? NookDesign.Surface.fill : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The Customize panel: what the new tab page shows.
private struct AlborNewTabCustomize: View {
    @AppStorage(AlborNewTabKeys.background) private var background = AlborNewTabBackground.colour.rawValue
    @AppStorage(AlborNewTabKeys.greeting) private var showGreeting = true
    @AppStorage(AlborNewTabKeys.name) private var name = ""
    @AppStorage(AlborNewTabKeys.clock) private var showClock = false
    @AppStorage(AlborNewTabKeys.shortcuts) private var showShortcuts = true
    @AppStorage(AlborNewTabKeys.note) private var showNote = false
    @AppStorage(AlborNewTabKeys.watermark) private var showWatermark = true
    @AppStorage(AlborNewTabKeys.photoVersion) private var photoVersion = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New tab").font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 8) {
                label("Background")
                Picker("Background", selection: $background) {
                    ForEach(AlborNewTabBackground.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if background == AlborNewTabBackground.photo.rawValue {
                    Button("Choose photo…", action: choosePhoto)
                        .buttonStyle(AlborSecondaryButtonStyle())
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                label("Show")
                row("Greeting", $showGreeting)
                if showGreeting {
                    TextField("Your name (optional)", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .nookControlSurface(in: NookDesign.Radius.shape(10))
                }
                row("Clock and date", $showClock)
                row("Favorites as shortcuts", $showShortcuts)
                row("This space's note", $showNote)
                row("Albor mark in the corner", $showWatermark)
            }
            .font(.system(size: 13))
        }
        .padding(16)
        .frame(width: 300)
    }

    /// Label on the left, switch on the right edge.
    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let dest = AlborNewTabKeys.photoURL
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            photoVersion += 1
        } catch {
            NSSound.beep()
        }
    }
}
