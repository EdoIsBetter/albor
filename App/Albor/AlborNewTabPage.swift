// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNewTabPage.swift
//  Albor
//
//  The brand moment (spacing plan §5c, wireframe "New tab"): the gold Dawn mark, a greeting,
//  one search field, a faint big mark and paper grain. Shown in the page card whenever the space
//  has no tab showing.
//

import AlborYabPanel
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import NookSettings

enum AlborNewTab {
    // Wireframe "New tab" (round-1.src.html), sizes measured on the glyph, not the SVG's box.
    static let gold = Color(red: 0xEE / 255, green: 0xB0 / 255, blue: 0x48 / 255)   // #EEB048, the only gold
    static let paperLight = Color.white // neutral (owner, 12 Dec 2026; was warm #FFFDF9)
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
    /// The page's coordinate space, for dragging one widget onto another (AlborPaperDrag).
    static let pageSpace = "albor.newTab.page"

    static let watermark: CGFloat = 520
    static let watermarkPastRight: CGFloat = 150
    static let watermarkPastBottom: CGFloat = 210

    /// The URL a new tab opens on: blank, marked so the page card shows the new tab page over it.
    static let url = URL(string: "about:blank#albor-new-tab")!

    static func isNewTab(_ url: URL?) -> Bool {
        (url?.absoluteString.hasPrefix("about:blank") ?? false) && !AlborSettingsTab.isSettings(url) && !AlborArtifactTab.isArtifact(url)
    }

    /// New Tab / ⌘T: a real tab in the sidebar, showing the new tab page, its field focused.
    @MainActor static func open(in window: BrowserWindowState?, tabs: TabsController) {
        guard let window else { return }
        // Albor (owner, 12 Dec 2026): from a full screen video, ⌘T leaves it and shows the new tab.
        AlborPageFullScreen.leave(window)
        _ = tabs.open(url: url, in: window, placement: .newTab, title: "New Tab")
        // Albor (owner, 12 Dec 2026): typing right after ⌘T goes into the search box. The last
        // page kept the keyboard, and a page already on screen doesn't get onAppear again.
        NotificationCenter.default.post(name: .alborFocusNewTabField, object: window.id)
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

/// The three ways the page can be laid out (owner, 6 Dec 2026; sketch docs/albor/sketches/newtab-layout.html).
///  - quiet: the field alone in the middle; the time top left, widgets in the other corners.
///  - columns: greeting, field and favourites on the left; widgets in a column on the right.
///  - lock: the time large at the top, the field under it, then the widgets in one row.
/// Favourites sit in a small dock at the bottom in quiet and lock.
enum AlborNewTabLayout: String, CaseIterable {
    case quiet, columns, lock
    var title: String {
        switch self {
        case .quiet: "Quiet"
        case .columns: "Columns"
        case .lock: "Lock screen"
        }
    }
    /// Older values (below, sides, free) read as quiet.
    static func from(_ raw: String) -> AlborNewTabLayout { AlborNewTabLayout(rawValue: raw) ?? .quiet }
}

/// Spacing for the three layouts (spacing plan §5d, rewritten 6 Dec 2026).
enum AlborNewTabSpace {
    /// Quiet: corners 40 from the sides, 34 from the top, 64 from the bottom (clear of the dock and
    /// Customize); the field's centre at 46%.
    static let corner: CGFloat = 40
    static let cornerTop: CGFloat = 34
    static let cornerBottom: CGFloat = 64
    static let quietFieldCentre: CGFloat = 0.46
    static let stackGap: CGFloat = 22          // between widgets sharing a corner or a column
    /// Columns: the left column starts 9% in and 22% down; the right one 66% in, 25% wide.
    static let columnsLeft: CGFloat = 0.09
    static let columnsTop: CGFloat = 0.22
    static let columnsLeftWidth: CGFloat = 0.46
    static let columnsRight: CGFloat = 0.66
    static let columnsRightWidth: CGFloat = 0.25
    static let columnsMinPage: CGFloat = 860   // narrower pages fall back to quiet
    static let quietMinPage: CGFloat = 600     // narrower ones show the time and one widget
    /// Lock: the stack centred above the dock, 4% high; 32 to the field, 32 to the widget row; widgets 44 apart.
    static let lockBottom: CGFloat = 64        // the dock's room
    static let lockLift: CGFloat = 0.04        // optical centre: 4% above the middle
    static let lockTime: CGFloat = 84
    static let lockGap: CGFloat = 32
    static let lockWidgetGap: CGFloat = 44
    /// The dock: 34 tiles, 8 apart, 20 from the bottom.
    static let dockTile: CGFloat = 34
    static let dockGap: CGFloat = 8
    static let dockBottom: CGFloat = 20
}

struct AlborNewTabPage: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.alborSpaceTint) private var spaceTint
    @State private var query = ""
    @State private var showCustomize = false
    @State private var editingName = false
    @State private var fieldFrame: CGRect = .zero
    /// Where each widget is drawn now, by id, for dragging one onto another.
    @State private var widgetFrames: [String: CGRect] = [:]
    @Environment(CommandPalette.self) private var commandPalette
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    @AppStorage(AlborNewTabKeys.background) private var background = AlborNewTabBackground.colour.rawValue
    @AppStorage(AlborNewTabKeys.greeting) private var showGreeting = true
    @AppStorage(AlborNewTabKeys.name) private var name = ""
    @AppStorage(AlborNewTabKeys.shortcuts) private var showShortcuts = false   // Albor (owner, 19 Dec 2026): a fresh new tab is the field and the clock; the rest is opt-in from Customize.
    @AppStorage(AlborNewTabKeys.note) private var showNote = false
    @AppStorage(AlborNewTabKeys.watermark) private var showWatermark = true
    @AppStorage(AlborNewTabKeys.photoVersion) private var photoVersion = 0
    // Albor: widgets (docs/albor/widgets-plan.md). Read here so the page redraws when Customize changes them.
    @AppStorage(AlborWidgetKeys.enabled) private var widgetsOn = true
    @AppStorage(AlborWidgetKeys.layout) private var layoutValue = AlborNewTabLayout.quiet.rawValue
    @AppStorage(AlborWidgetKeys.order) private var orderValue = ""
    @AppStorage(AlborWidgetKeys.weather) private var wWeather = false
    @AppStorage(AlborWidgetKeys.today) private var wToday = false
    @AppStorage(AlborWidgetKeys.focus) private var wFocus = false
    @AppStorage(AlborWidgetKeys.countdown) private var wCountdown = false
    @AppStorage(AlborWidgetKeys.reading) private var wReading = false

    private var backgroundMode: AlborNewTabBackground { AlborNewTabBackground(rawValue: background) ?? .paper }

    /// Turned-on widgets in their order. Touching the stored values redraws the page when they change.
    private var widgets: [AlborPaperWidget] {
        _ = (widgetsOn, orderValue, wWeather, wToday, wFocus, wCountdown, wReading)
        return AlborPaperWidget.shown
    }

    var body: some View {
        GeometryReader { geo in
            let side = AlborNewTab.watermark * AlborNewTab.boxPerGlyph   // the SVG box around a 520 glyph
            let layout = effectiveLayout(page: geo.size.width)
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

                switch layout {
                case .quiet: quiet(geo.size)
                case .columns: columns(geo.size)
                case .lock: lock(geo.size)
                }

                if layout != .columns && showShortcuts {
                    dock
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, AlborNewTabSpace.dockBottom)
                }

                customizeButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(AlborNewTab.customizeInset)
            }
            .clipped()
            .coordinateSpace(name: AlborNewTab.pageSpace)
            .onPreferenceChange(AlborPaperFramesKey.self) { widgetFrames = $0 }
            .animation(NookDesign.Motion.spring, value: orderValue)
        }
        .onAppear {
            takeKeyboard()
            if widgetsOn && wReading {
                AlborReading.shared.refresh(history: browserManager.historyManager,
                                            openURLs: Set(browserManager.tabs.sessions.map(\.url.absoluteString)))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alborFocusNewTabField)) { note in
            if (note.object as? UUID) == windowState.id { takeKeyboard() }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            switch note.object as? String {
            case "newtab-customize": showCustomize = true
            case "customize-sheet": AlborCustomizeSnapshot.write(tint: spaceTint)
            case "newtab-field": commandPalette.openFromAddressField(nil, frame: fieldFrame, prefill: "jen", inline: true)
            case "newtab-all":
                background = AlborNewTabBackground.colour.rawValue
                showNote = true; showGreeting = true; name = "Edo"
            case "widgets-all":
                widgetsOn = true; wToday = true; wCountdown = true; wReading = true
            case "layout-quiet": layoutValue = AlborNewTabLayout.quiet.rawValue
            case "layout-columns": layoutValue = AlborNewTabLayout.columns.rawValue
            case "layout-lock": layoutValue = AlborNewTabLayout.lock.rawValue
            case "newtab-reset":
                background = AlborNewTabBackground.colour.rawValue
                showNote = false; name = ""
            default: break
            }
        }
        #endif
    }

    private func effectiveLayout(page: CGFloat) -> AlborNewTabLayout {
        let chosen = AlborNewTabLayout.from(layoutValue)
        return chosen == .columns && page < AlborNewTabSpace.columnsMinPage ? .quiet : chosen
    }

    // MARK: Layouts

    /// Quiet: the mark and field alone in the middle; the time top left; widgets in the other three
    /// corners (top right, bottom left, bottom right), a fourth and fifth under the time and the first.
    private func quiet(_ size: CGSize) -> some View {
        let width = min(max(size.width * 0.52, AlborNewTab.fieldMinWidth), AlborNewTab.fieldMaxWidth,
                        size.width - AlborNewTabSpace.corner * 2 - 56)
        let list = widgets
        // A pane of a split has no room for two corners side by side: the time and one widget stay.
        let narrow = size.width < AlborNewTabSpace.quietMinPage
        func at(_ i: Int) -> AlborPaperWidget? { i < list.count && (!narrow || i == 1) ? list[i] : nil }
        let s = AlborNewTabSpace.self
        return ZStack {
            field(width: width)
                .overlay(alignment: .bottom) {
                    if showNote {
                        AlborNewTabNote(width: width)
                            .alignmentGuide(.bottom) { d in d[.top] - AlborNewTab.fieldToShortcuts }
                    }
                }
                .position(x: size.width / 2, y: size.height * s.quietFieldCentre)

            // Top left: the time, then the fourth widget.
            VStack(alignment: .leading, spacing: s.stackGap) {
                timeBlock(size: AlborPaper.big, align: .leading)
                if let w = at(3) { slot(w, align: .leading, week: false) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, s.corner).padding(.top, s.cornerTop)

            VStack(alignment: .trailing, spacing: s.stackGap) {
                if let w = at(0) { slot(w, align: .trailing, week: true) }
                if let w = at(4) { slot(w, align: .trailing, week: false) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.trailing, s.corner).padding(.top, s.cornerTop)

            if let w = at(1) {
                slot(w, align: .leading, week: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, s.corner).padding(.bottom, s.cornerBottom)
            }
            if let w = at(2) {
                slot(w, align: .trailing, week: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, s.corner).padding(.bottom, s.cornerBottom)
            }
        }
    }

    /// Columns: the greeting, field, favourites and note on the left; widgets in a column on the right,
    /// a hairline between each.
    private func columns(_ size: CGSize) -> some View {
        let s = AlborNewTabSpace.self
        let leftWidth = min(size.width * s.columnsLeftWidth, 520)
        let rightWidth = max(size.width * s.columnsRightWidth, 220)
        let list = widgets
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                mark(40)
                Text(showGreeting ? AlborPaper.greeting(name: name) : "Hello")
                    .font(.system(size: 34, weight: .semibold))
                    .padding(.top, 14)
                    .onTapGesture { editingName = true }
                    .popover(isPresented: $editingName, arrowEdge: .bottom) { AlborGreetingNameEditor() }
                    .help("Click to add your name")
                TimelineView(.everyMinute) { context in
                    Text("\(AlborPaper.date) · \(context.date.formatted(.dateTime.hour().minute()))")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
                field(width: leftWidth).padding(.top, 24)
                if showShortcuts { shortcuts.fixedSize().padding(.top, AlborNewTab.fieldToShortcuts) }
                if showNote { AlborNewTabNote(width: leftWidth).padding(.top, AlborNewTab.fieldToShortcuts) }
            }
            .frame(width: leftWidth, alignment: .leading)
            .offset(x: size.width * s.columnsLeft, y: size.height * s.columnsTop)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element) { i, w in
                    if i > 0 { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5).padding(.vertical, s.stackGap / 2) }
                    slot(w, align: .leading, week: true)
                }
            }
            .frame(width: rightWidth, alignment: .leading)
            .offset(x: size.width * s.columnsRight, y: size.height * s.columnsTop)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Lock screen: the date and the time large at the top, the field under it, then every widget in
    /// one row (two when they don't fit), each with room for its whole content.
    private func lock(_ size: CGSize) -> some View {
        let s = AlborNewTabSpace.self
        let width = min(max(size.width * 0.52, AlborNewTab.fieldMinWidth), AlborNewTab.fieldMaxWidth, size.width - 96)
        let list = widgets
        return VStack(spacing: 0) {
            timeBlock(size: s.lockTime, align: .centre, captionFirst: true)
            field(width: width).padding(.top, s.lockGap)
            if showNote { AlborNewTabNote(width: width).padding(.top, AlborNewTab.fieldToShortcuts) }
            if !list.isEmpty {
                ViewThatFits(in: .horizontal) {
                    lockRow(list)
                    VStack(spacing: s.lockGap) {
                        lockRow(Array(list.prefix((list.count + 1) / 2)))
                        lockRow(Array(list.dropFirst((list.count + 1) / 2)))
                    }
                }
                .frame(maxWidth: size.width - 80)
                .padding(.top, s.lockGap)
            }
        }
        // Centred in the room above the dock, a little high (owner: too much empty space below the
        // widgets when it hung from the top).
        .padding(.bottom, s.lockBottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .offset(y: -size.height * s.lockLift)
    }

    private func lockRow(_ list: [AlborPaperWidget]) -> some View {
        HStack(alignment: .top, spacing: AlborNewTabSpace.lockWidgetGap) {
            ForEach(list, id: \.self) { slot($0, align: .leading, week: true) }
        }
        .fixedSize()
    }

    // MARK: Pieces

    /// The space's mark in its colour.
    private func mark(_ glyph: CGFloat) -> some View {
        Image("AlborMark")
            .resizable()
            .renderingMode(.template)
            .foregroundStyle(NookDesign.Surface.readable(spaceTint ?? AlborNewTab.gold))
            .frame(width: glyph * AlborNewTab.boxPerGlyph, height: glyph * AlborNewTab.boxPerGlyph)
            // The SVG box has slack around the glyph: draw the glyph's own size.
            .frame(width: glyph, height: glyph)
    }

    private func timeBlock(size: CGFloat, align: AlborPaperAlign, captionFirst: Bool = false) -> some View {
        let caption = showGreeting ? "\(AlborPaper.greeting(name: name)) · \(AlborPaper.date)" : AlborPaper.date
        return AlborPaperTime(size: size, caption: caption, align: align, captionFirst: captionFirst,
                              onCaptionTap: { if showGreeting { editingName = true } })
            .popover(isPresented: $editingName, arrowEdge: .bottom) { AlborGreetingNameEditor() }
            .help(showGreeting ? "Click the greeting to add your name" : "")
    }

    /// A widget in its place: drag it onto another to swap them.
    private func slot(_ widget: AlborPaperWidget, align: AlborPaperAlign, week: Bool) -> some View {
        widget.view(align: align, week: week, open: openWidgetURL)
            .modifier(AlborPaperDrag(widget: widget, frames: widgetFrames))
    }

    private func openWidgetURL(_ url: URL) {
        _ = browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
    }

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

    /// Takes the keyboard from the web page (which keeps it after ⌘T) and gives it to the search box.
    private func takeKeyboard() {
        DispatchQueue.main.async {
            if let window = windowState.window, window.firstResponder is WKWebView {
                window.makeFirstResponder(nil)
            }
            focused = true
        }
    }

    private func field(width: CGFloat) -> some View {
        let shape = NookDesign.Radius.shape(AlborNewTab.fieldRadius)
        // The voice shows under the words while you talk; not while the address panel stands in for the field.
        let voice = AlborRamble.shared.showsVoice(in: .search, window: windowState.window) && !commandPalette.isVisible
        return VStack(spacing: 0) {
        HStack(spacing: NookDesign.Spacing.md) {
            // The space's mark as the field's icon (layout sketch).
            mark(16)
            TextField(AlborRamble.shared.placeholder("Search or enter address", in: windowState.window), text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .onChange(of: focused) { _, now in AlborRamble.shared.search("newTab-\(windowState.id)", hasCursor: now) }
                .onDisappear { AlborRamble.shared.search("newTab-\(windowState.id)", hasCursor: false) }
                .onSubmit(open)
                // Typing hands over to the address panel, grown on this field: the same
                // suggestions and Ask Albor as the toolbar's.
                .onChange(of: query) { _, text in
                    guard !text.isEmpty, !commandPalette.isVisible else { return }
                    commandPalette.openFromAddressField(nil, frame: fieldFrame, prefill: text, inline: true)
                    query = ""
                }
                .alborHeard(after: query, font: NookDesign.Font.body, color: .primary, window: windowState.window)
            // Owner, 21 Dec 2026: the mic shows on the resting field too, not only once the panel is open.
            // 28 button in the 44 field: 8 all round, so its radius is 14 - 8.
            AlborMicButton(surface: .search, radius: AlborNewTab.fieldRadius - (AlborNewTab.field - 28) / 2, insert: { spoken in
                query += AlborRambleRules.fitted(spoken, after: query)
            }, voiceBelow: true)
            .rambleSurface(.search)
        }
        .font(NookDesign.Font.body)
        .padding(.leading, AlborNewTab.fieldRadius)
        .padding(.trailing, (AlborNewTab.field - 28) / 2)
        .frame(width: width, height: AlborNewTab.field)
            if voice {
                // As in the address panel: about 15 from the words, and nearly as much from the field's edge.
                AlborVoiceRow()
                    .padding(.horizontal, AlborNewTab.fieldRadius)
                    .padding(.top, -2)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .frame(width: width)
        .animation(NookDesign.Motion.quick, value: voice)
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
        // With the voice under it, it grows downward over what is below, as the panel does: the words stay where they are.
        .frame(height: AlborNewTab.field, alignment: .top)
        .zIndex(1)
        // The page going (another tab, another space) takes the grown field with it.
        .onDisappear { if commandPalette.isVisible && commandPalette.alborInline { commandPalette.close() } }
    }

    private var favorites: [Item] {
        windowState.spaceID.map { browserManager.tabs.favorites(of: $0) } ?? []
    }

    /// The space's favorites as soft tiles with captions (columns); clicking one opens it.
    @ViewBuilder
    private var shortcuts: some View {
        let items = favorites
        if !items.isEmpty {
            HStack(alignment: .top, spacing: AlborNewTab.shortcutGap) {
                ForEach(items.prefix(AlborNewTab.maxShortcuts), id: \.id) { item in
                    AlborShortcutTile(item: item)
                }
            }
        }
    }

    /// The space's favorites as a small dock at the bottom (quiet and lock): 34 tiles, no captions.
    @ViewBuilder
    private var dock: some View {
        let items = favorites
        if !items.isEmpty {
            HStack(spacing: AlborNewTabSpace.dockGap) {
                ForEach(items.prefix(8), id: \.id) { item in
                    AlborShortcutTile(item: item, compact: true)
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
}

/// Where each widget is drawn, by id, in the page's space.
struct AlborPaperFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Drag a widget and let go over another: the two swap places (and stay swapped in every layout).
/// Let go anywhere else and it springs back.
private struct AlborPaperDrag: ViewModifier {
    let widget: AlborPaperWidget
    let frames: [String: CGRect]
    @State private var offset: CGSize = .zero
    @State private var dragging = false

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { geo in
                Color.clear.preference(key: AlborPaperFramesKey.self,
                                       value: [widget.rawValue: geo.frame(in: .named(AlborNewTab.pageSpace))])
            })
            .scaleEffect(dragging ? 1.03 : 1)
            .opacity(dragging ? 0.85 : 1)
            .offset(offset)
            .zIndex(dragging ? 1 : 0)
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named(AlborNewTab.pageSpace))
                    .onChanged { value in
                        dragging = true
                        offset = value.translation
                    }
                    .onEnded { value in
                        if let own = frames[widget.rawValue] {
                            let point = CGPoint(x: own.midX + value.translation.width, y: own.midY + value.translation.height)
                            let target = frames
                                .filter { $0.key != widget.rawValue }
                                .min { distance($0.value, point) < distance($1.value, point) }
                            if let target, let other = AlborPaperWidget(rawValue: target.key),
                               target.value.insetBy(dx: -40, dy: -40).contains(point) {
                                AlborWidgetOrder.swap(widget, other)
                            }
                        }
                        withAnimation(NookDesign.Motion.spring) {
                            offset = .zero
                            dragging = false
                        }
                    }
            )
    }

    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(r.midX - p.x, r.midY - p.y) }
}


/// One new-tab shortcut: a 44 soft tile with the site's icon, its name under it.
private struct AlborShortcutTile: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    let item: Item
    /// The dock's tile: 34, radius 10, no caption (the name shows on hover).
    var compact = false
    @State private var hovering = false

    var body: some View {
        if compact { dockTile } else { fullTile }
    }

    private var dockTile: some View {
        let tile = NookDesign.Radius.shape(10)
        return Button {
            browserManager.tabs.select(item.id, in: windowState)
        } label: {
            ItemFavicon(item: item, session: browserManager.tabs.session(for: item.id))
                .frame(width: 18, height: 18)
                .frame(width: AlborNewTabSpace.dockTile, height: AlborNewTabSpace.dockTile)
                .nookFrostedControl(in: tile)
                .overlay(tile.fill(hovering ? NookDesign.Surface.fill : .clear))
                .contentShape(tile)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(browserManager.tabs.title(for: item))
    }

    private var fullTile: some View {
        let tile = NookDesign.Radius.shape(NookDesign.Radius.control)
        return Button {
            browserManager.tabs.select(item.id, in: windowState)
        } label: {
            VStack(spacing: AlborNewTab.shortcutCaptionGap) {
                ItemFavicon(item: item, session: browserManager.tabs.session(for: item.id))
                    .frame(width: 20, height: 20)
                    .frame(width: AlborNewTab.shortcutTile, height: AlborNewTab.shortcutTile)
                    .nookFrostedControl(in: tile)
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
            .nookFrostedControl(in: Capsule(style: .continuous))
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
            withAnimation(YabPanelMotion.panel(open: true)) { ui.notesOpen = true }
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

extension Notification.Name {
    /// Posted by New Tab / ⌘T with the window's id: the new tab page focuses its search box.
    static let alborFocusNewTabField = Notification.Name("alborFocusNewTabField")
}
