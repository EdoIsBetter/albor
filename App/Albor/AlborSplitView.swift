// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSplitView.swift
//  Albor
//
//  Split view's layout (owner, 23 Dec 2026, after Dia 1.62's Splits): no shared toolbar. A thin row
//  on the window's backdrop names the split, holds its minimised panes and adds another; under it
//  each page is a card of its own, with a whole toolbar (TopBarView with a `pane`).
//
//  The toolbars are SwiftUI and the pages AppKit (TabCompositorWrapper). Both take their places from
//  `SplitRecord.frames`, and both follow SwiftUI's animation, so a card moves in one piece.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

enum AlborSplitMetrics {
    static let gap: CGFloat = NookDesign.Chrome.splitGap          // 6
    /// Under the row's 40, so its 32 controls end 8 above the cards and the cards start at 50, as Dia's.
    static let headerFoot: CGFloat = NookDesign.Spacing.xs        // 4
    /// A coloured split is a card as a page is, a gap from the window on every side (owner, 23 Dec 2026), and
    /// its pages lie the same gap inside it. Edge to edge there is no gap to keep.
    @MainActor static func inset(_ split: SplitRecord?, in window: UUID, settings: NookSettingsService?) -> CGFloat {
        split?.color != nil && AlborLayout.pageIsCard(in: window, settings: settings) ? NookDesign.Chrome.pageInset : 0
    }
    /// The panes' corners, concentric with what they lie in.
    @MainActor static func radius(_ split: SplitRecord?, in window: UUID, settings: NookSettingsService?) -> CGFloat {
        NookDesign.Radius.card - inset(split, in: window, settings: settings)
    }
    /// The title's own: a logo that joins widens the pill, never cuts the title.
    static let nameWidth: CGFloat = 264
    static let stackedIcons = 6
    static let thumbnail = CGSize(width: 52, height: 28)
    static let thumbnailRadius: CGFloat = 8
    /// The site's icon over the thumbnail's corner, half its own size past it (owner, 23 Dec 2026, after Dia).
    static let badge: CGFloat = 16
    static let badgeOut: CGFloat = 6
    static let grip = CGSize(width: 20, height: TopBarMetrics.control)
    /// Narrower than these, a pane's toolbar leaves out the extensions, then the field's own buttons,
    /// then back, forward and reload, then minimise. Close always stays.
    static let widthForExtensions: CGFloat = 480
    static let widthForFieldButtons: CGFloat = 380
    static let widthForNavigation: CGFloat = 180
    static let widthForMinimise: CGFloat = 150
}

// MARK: - Moving in one piece

/// The panes' places as one animatable value, so AppKit's pages move with SwiftUI's toolbars.
struct AlborSplitFrames: VectorArithmetic {
    /// A place times its weight. A pane there all along weighs 1; one that just came grows from nothing, and
    /// divided by its weight is at its own place from the first frame.
    private struct Part: Equatable { var x = 0.0, width = 0.0, weight = 0.0 }
    private var parts: [UUID: Part] = [:]

    init(panes: [UUID: SplitRecord.Frame] = [:]) {
        parts = panes.mapValues { Part(x: $0.x, width: $0.width, weight: 1) }
    }

    var panes: [UUID: SplitRecord.Frame] {
        parts.compactMapValues { $0.weight > 0.001 ? SplitRecord.Frame(x: $0.x / $0.weight, width: $0.width / $0.weight) : nil }
    }

    static let zero = AlborSplitFrames()

    static func + (a: Self, b: Self) -> Self { merge(a, b, +) }
    static func - (a: Self, b: Self) -> Self { merge(a, b, -) }

    mutating func scale(by factor: Double) {
        parts = parts.mapValues { Part(x: $0.x * factor, width: $0.width * factor, weight: $0.weight * factor) }
    }

    var magnitudeSquared: Double { parts.values.reduce(0) { $0 + $1.x * $1.x + $1.width * $1.width + $1.weight * $1.weight } }

    private static func merge(_ a: Self, _ b: Self, _ op: (Double, Double) -> Double) -> Self {
        var result = AlborSplitFrames()
        for id in Set(a.parts.keys).union(b.parts.keys) {
            let one = a.parts[id] ?? Part(), two = b.parts[id] ?? Part()
            result.parts[id] = Part(x: op(one.x, two.x), width: op(one.width, two.width), weight: op(one.weight, two.weight))
        }
        return result
    }
}

/// Hands its content the places of this frame of the animation. (The pages' own representable was
/// given only the last ones.)
struct AlborSplitMotion<Content: View>: View, Animatable {
    var frames: AlborSplitFrames
    @ViewBuilder let content: (AlborSplitFrames) -> Content

    var animatableData: AlborSplitFrames {
        get { frames }
        set { frames = newValue }
    }

    var body: some View { content(frames) }
}

extension SplitRecord {
    func frames(in width: CGFloat) -> [UUID: Frame] { frames(in: Double(width), gap: Double(AlborSplitMetrics.gap)) }
    /// The same, `inset` from both ends of `width`.
    func frames(in width: CGFloat, inset: CGFloat) -> [UUID: Frame] {
        frames(in: max(1, width - inset * 2)).mapValues { Frame(x: $0.x + Double(inset), width: $0.width) }
    }
}

/// One view per shown pane, each at its pane's place.
struct AlborSplitColumns<Column: View>: View {
    let split: SplitRecord
    /// The pane, whether it is the first, whether it is the last, and the width it has or is going to: what
    /// fits is decided once, not on every step.
    @ViewBuilder let column: (UUID, Bool, Bool, CGFloat) -> Column
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        GeometryReader { proxy in
            let targets = split.frames(in: proxy.size.width)
            let shown = split.shown
            let covered = AlborSplitFlight.of(windowState.id).covered
            // As the pages under them: left to animate on its own, SwiftUI draws these a frame or two late.
            AlborSplitMotion(frames: AlborSplitFrames(panes: targets)) { frames in
                ZStack(alignment: .topLeading) {
                    ForEach(shown) { pane in
                        if let frame = frames.panes[pane.itemID] ?? targets[pane.itemID] {
                            column(pane.itemID, pane.id == shown.first?.id, pane.id == shown.last?.id, CGFloat(targets[pane.itemID]?.width ?? frame.width))
                                .frame(width: max(1, frame.width))
                                .offset(x: frame.x)
                                // A picture of it is on its way (AlborSplitFlight).
                                .opacity(covered.contains(pane.itemID) ? 0 : 1)
                                .transition(covered.contains(pane.itemID) ? .identity : .opacity)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        }
    }
}

extension View {
    /// A press anywhere on a pane's own parts makes it the pane in use, before the button under the
    /// pointer acts, so what acts on "the page" acts on this one.
    func alborSelectsPane(_ itemID: UUID?, tabs: TabsController, window: BrowserWindowState) -> some View {
        simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            guard let itemID, window.selectedItemID != itemID, window.shownSplit?.shows(itemID) == true else { return }
            tabs.select(itemID, in: window)
        }, including: itemID == nil ? .subviews : .all)
    }
}

// MARK: - The row above the cards

struct AlborSplitHeader: View {
    let split: SplitRecord
    /// The row of tabs is out over it.
    var covered = false
    /// Edge to edge, the gap a card would leave above (see `TopBarView.topInset`).
    var topInset: CGFloat = 0

    @AppStorage(AlborPrefs.Key.showSidebarButton) private var showSidebarButton = true
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var adding = false
    @State private var addHovered = false

    private var topTabs: Bool { tabLayout == AlborTabLayout.top.rawValue }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            if showSidebarButton, !topTabs, !windowState.isSidebarVisible {
                Button { browserManager.toggleSidebar(for: windowState) } label: {
                    Label { Text("Toggle Sidebar") } icon: { AlborIcon(.sidebarOpen).alborSpot("sidebar-button") }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyle(size: TopBarMetrics.control, radius: TopBarMetrics.buttonRadius))
                .alborHelp("Show sidebar", .toggleSidebar)
            }

            AlborSplitName(split: split).alborSpot("split-name")

            Spacer(minLength: 0)

            // What the shared toolbar carries that belongs to the window, not to a page.
            AlborToolsRow(gap: TopBarMetrics.gap) {
                AlborLectureChip(height: TopBarMetrics.buttonHeight)
                AlborGlanceChip(height: TopBarMetrics.buttonHeight)
                AlborFocusChip(height: TopBarMetrics.buttonHeight)
                AlborControlIndicator()
                if topTabs {
                    AlborUpdateChip(height: TopBarMetrics.buttonHeight)
                    AlborMediaButton(color: .primary)
                    AlborDownloadsButton(color: .primary)
                }
            }

            // One in hand keeps its place here, though the split has made room for it.
            let held = AlborSplitFlight.of(windowState.id).held, arriving = AlborSplitFlight.of(windowState.id).arriving
            let resting = split.panes.filter { ($0.isMinimized && $0.itemID != arriving) || $0.itemID == held }
            if !resting.isEmpty {
                HStack(spacing: NookDesign.Spacing.sm) {
                    ForEach(resting) { pane in
                        AlborSplitThumbnail(itemID: pane.itemID)
                            .transition(.opacity)
                    }
                }
            }

            HStack(spacing: TopBarMetrics.gap) {
                addButton.alborSpot("split-add")
                AlborAppMenuButton(color: .primary)
            }
        }
        .environment(\.alborIconStroke, 1.5)   // as the toolbar's
        .opacity(covered ? 0 : 1)
        .padding(.leading, lightsRoom)
        .padding(.horizontal, TopBarMetrics.horizontalPadding)
        .frame(height: TopBarMetrics.height + topInset)
        .padding(.bottom, AlborSplitMetrics.headerFoot)
        .task { AlborSplitPictures.prune { browserManager.tabs.item($0) != nil } }
        .onChange(of: colorScheme, initial: true) { _, scheme in
            // Edge to edge, the panels beside the page take the toolbar's ground: here the backdrop's.
            let ui = AlborWindowUI.of(windowState.id)
            ui.toolbarDark = scheme == .dark
            ui.toolbarColor = .clear
        }
    }

    private var addButton: some View {
        Button { adding.toggle() } label: {
            HStack(spacing: NookDesign.Spacing.xs) {
                // One shrinks away as the other grows out of the same place.
                ZStack {
                    let on = addHovered || adding, small = AlborSplitFlight.travels ? 0.3 : 1
                    AlborIcon(.plus, size: 14).scaleEffect(on ? small : 1).opacity(on ? 0 : 1)
                    AlborIcon(.split, size: 14).scaleEffect(on ? 1 : small).opacity(on ? 1 : 0)
                }
                .animation(.spring(response: 0.26, dampingFraction: 0.72), value: addHovered || adding)
                Text("Add").font(NookDesign.Font.body).fixedSize()
            }
        }
        .buttonStyle(AlborSplitPillStyle(on: adding, color: AlborSplitColor(split.color, dark: colorScheme == .dark)))
        .anchorPreference(key: AlborSplitThumbnailAnchors.self, value: .bounds) { [AlborSplitThumbnailAnchors.add: $0] }
        .onHoverTracking { addHovered = $0 }
        .help("Add a page to this split")
        .popover(isPresented: $adding, arrowEdge: .bottom) {
            AlborTabList(isPresented: $adding, adding: { browserManager.splitManager.add($0, in: windowState) })
                .environmentObject(browserManager)
                .environment(windowState)
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Self.probe)) { note in
            if note.object == nil { adding.toggle() }
        }
        #endif
    }

    #if DEBUG
    /// Opens Add, or with "hover" stands the logos apart, for a picture of either.
    static let probe = Notification.Name("AlborSplitAddProbe")
    #endif

    /// As the toolbar's: room for the window buttons when they sit on this line.
    private var lightsRoom: CGFloat {
        guard AlborLayout.lightsOnToolbar(in: windowState, settings: nookSettings) else { return 0 }
        return AlborLayout.afterLights - TopBarMetrics.horizontalPadding
            - (AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings) ? NookDesign.Chrome.pageInset : 0)
    }
}

/// The row's controls, bare as the toolbar's: a soft fill under the pointer and never a line (owner, 24 Dec 2026).
/// Only a split's own colour stays behind them.
struct AlborSplitPillStyle: ButtonStyle {
    var on = false
    var color: AlborSplitColor? = nil
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(TopBarMetrics.buttonRadius)
        let lit = on || hovering || configuration.isPressed
        configuration.label
            .foregroundStyle(color?.text ?? .primary)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .frame(height: TopBarMetrics.control)
            .background {
                // Lit at once and fading as it goes, as the tabs. Only the light fades: the name's width has a spring of its own.
                ZStack {
                    if let color { shape.fill(color.fill) }
                    shape.fill(NookDesign.Surface.fillPressed).animation(NookDesign.Motion.hover(lit)) { $0.opacity(lit ? 1 : 0) }
                }
            }
            .contentShape(shape)
            .onHoverTracking { hovering = $0 }
            .environment(\.alborIconHover, hovering)
    }
}

/// A minimised pane: its page's picture, with the site's icon on its corner. A click brings it back.
private struct AlborSplitThumbnail: View {
    let itemID: UUID
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var hovering = false
    @State private var kept: NSImage?

    var body: some View {
        let session = browserManager.tabs.session(for: itemID)
        let shape = NookDesign.Radius.shape(AlborSplitMetrics.thumbnailRadius)
        if let item = browserManager.tabs.item(itemID) {
            let title = browserManager.tabs.title(for: item)
            let motion = AlborSplitFlight.of(windowState.id)
            ZStack {
                if let picture = session?.switcherSnapshot ?? motion.page(of: itemID) ?? kept {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color(nsColor: NookDesign.Surface.alborSurface)
                }
            }
            .frame(width: AlborSplitMetrics.thumbnail.width, height: AlborSplitMetrics.thumbnail.height, alignment: .top)
            .clipShape(shape)
            .overlay(shape.fill(.white.opacity(hovering ? 0.12 : 0)).allowsHitTesting(false))
            // It comes in as the flight, which has none at this size, hands over.
            .modifier(AlborSplitPictureShadow(lifted: hovering, shows: !motion.covered.contains(itemID)))
            .animation(NookDesign.Motion.hover(hovering), value: hovering)
            .anchorPreference(key: AlborSplitThumbnailAnchors.self, value: .bounds) { [itemID: $0] }
            .overlay(alignment: .topLeading) { AlborSplitBadge(item: item, session: session) }
            .opacity(motion.covered.contains(itemID) ? 0 : 1)
            .overlay(AlborSplitThumbnailArea(
                title: title,
                click: { browserManager.splitManager.restore(itemID, in: windowState) },
                close: { browserManager.tabs.close(itemID) },
                pickUp: {
                    guard let split = windowState.split, let page = browserManager.tabs.ensureSession(for: itemID) else { return }
                    motion.pickUp(page, at: local($0, motion), in: split)
                },
                moved: { if motion.hold(itemID, at: local($0, motion)) { browserManager.splitManager.makeRoom(for: itemID, in: windowState) } },
                ended: { browserManager.splitManager.drop(itemID, in: windowState) }))
            .padding(.leading, AlborSplitMetrics.badgeOut)
            .onHoverTracking { hovering = $0 }
            .task(id: itemID) { kept = AlborSplitPictures.picture(for: itemID) }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Show \(title) again")
            .accessibilityAction { browserManager.splitManager.restore(itemID, in: windowState) }
        }
    }

    private func local(_ point: CGPoint, _ motion: AlborSplitFlight) -> CGPoint {
        CGPoint(x: point.x - motion.frame.minX, y: point.y - motion.frame.minY)
    }
}

/// What tells a page's picture from the bar or the panel it lies on, in place of a line.
struct AlborSplitPictureShadow: ViewModifier {
    var lifted = false
    var shows = true
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let depth = (colorScheme == .dark ? 0.42 : 0.2) + (lifted ? 0.1 : 0)
        content
            .compositingGroup()   // one shadow for the whole, not one of the light over it on the picture
            .shadow(color: .black.opacity(shows ? depth : 0), radius: 3, y: 1.5)
            .animation(.easeOut(duration: 0.18), value: shows)
    }
}

/// The pictures of minimised panes, so they still show their page after Albor reopens. Kept at the
/// thumbnail's own size, too small to read, in the caches folder; never for a private window.
@MainActor
enum AlborSplitPictures {
    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Albor", isDirectory: true)
            .appendingPathComponent("SplitPictures", isDirectory: true)
    }

    private static func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).jpg") }
    /// The thumbnail-sized ones kept before.
    private static func oldFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).png") }

    static func picture(for id: UUID) -> NSImage? { NSImage(contentsOf: file(id)) ?? NSImage(contentsOf: oldFile(id)) }

    static func forget(_ id: UUID) { for file in [file(id), oldFile(id)] { try? FileManager.default.removeItem(at: file) } }

    /// The whole page, sharp enough to grow back from after a relaunch.
    static func keep(_ image: NSImage?, for id: UUID) {
        guard let image, let whole = image.cgImage(forProposedRect: nil, context: nil, hints: nil), whole.width > 0 else { return }
        let folder = folder, file = file(id), old = oldFile(id)
        // Not while the pane is on its way.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            let scale = min(1, 1200 / CGFloat(whole.width))
            let width = Int(CGFloat(whole.width) * scale), height = max(1, Int(CGFloat(whole.height) * scale))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(whole, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let small = context.makeImage(),
                  let data = NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// Drops the pictures of tabs that are gone.
    static func prune(keeping exists: (UUID) -> Bool) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where UUID(uuidString: file.deletingPathExtension().lastPathComponent).map({ !exists($0) }) ?? false {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

// MARK: - The cards

/// The panes' toolbars, side by side: the tops of the cards.
struct AlborSplitToolbars: View {
    let split: SplitRecord
    let showsBookmarks: Bool
    var covered = false
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @State private var height: CGFloat = TopBarMetrics.height

    var body: some View {
        let radius = AlborSplitMetrics.radius(split, in: windowState.id, settings: nookSettings)
        let outer = AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings) ? radius : 0
        AlborSplitColumns(split: split) { itemID, first, last, width in
            TopBarView(inCard: true, showsBookmarks: showsBookmarks, covered: covered,
                       radius: first ? outer : radius, pane: itemID, paneWidth: width,
                       trailingRadius: last ? outer : radius)
                .fixedSize(horizontal: false, vertical: true)
                // Never over the next pane, whatever is left in it. Tooltips and panels aren't in here.
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: first ? outer : radius,
                                                  topTrailingRadius: last ? outer : radius, style: .continuous))
                .alborSelectsPane(itemID, tabs: browserManager.tabs, window: windowState)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .frame(height: height)
    }
}

/// Over the pages: the ones Albor draws itself, a new tab or Settings, in their own pane.
struct AlborSplitOwnPages: View {
    let split: SplitRecord
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings

    var body: some View {
        let radius = AlborSplitMetrics.radius(split, in: windowState.id, settings: nookSettings)
        let outer = AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings) ? radius : 0
        AlborSplitColumns(split: split) { itemID, first, last, _ in
            let url = browserManager.tabs.session(for: itemID)?.url
            Group {
                if AlborNewTab.isNewTab(url) {
                    AlborNewTabPage()
                } else if AlborSettingsTab.isSettings(url) {
                    AlborSettingsPage().environmentObject(browserManager.gradientColorManager)
                } else if let url, AlborArtifactTab.isArtifact(url) {
                    AlborArtifactTabPage(itemID: itemID, url: url)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: first ? outer : radius,
                                              bottomTrailingRadius: last ? outer : radius, topTrailingRadius: 0, style: .continuous))
            .alborSelectsPane(itemID, tabs: browserManager.tabs, window: windowState)
        }
    }
}

/// The cards' shadows, behind them. No outline (owner, 24 Dec 2026: not a part of Albor).
struct AlborSplitCards: View {
    let split: SplitRecord
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings

    var body: some View {
        let card = AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings)
        AlborSplitColumns(split: split) { _, first, last, _ in
            let radius = AlborSplitMetrics.radius(split, in: windowState.id, settings: nookSettings)
            let left = first && !card ? 0 : radius, right = last && !card ? 0 : radius
            let shape = UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left,
                                               bottomTrailingRadius: right, topTrailingRadius: right, style: .continuous)
            Color.clear.nookWebPageShadow(in: shape, enabled: card)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - A pane's own controls

/// The six dots at the start of a pane's toolbar. A drag picks the pane up: the others part where it would
/// go, and over the row it is put away. With Reduce Motion, dragged past a neighbour's middle, the two swap.
struct AlborSplitGrip: View {
    let itemID: UUID
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) }
                }
            }
        }
        .opacity(hovering ? 1 : 0.6)
        .frame(width: AlborSplitMetrics.grip.width, height: AlborSplitMetrics.grip.height)
        .alborSpot("grip")
        .overlay(AlborSplitGripArea(
            began: { if windowState.selectedItemID != itemID { browserManager.tabs.select(itemID, in: windowState) } },
            place: { width in windowState.shownSplit?.frames(in: width)[itemID].map { CGFloat($0.x) } },
            moved: move,
            ended: { browserManager.splitManager.save(windowState) },
            readies: { browserManager.splitManager.readyToLift(itemID, in: windowState) },
            lifts: { browserManager.splitManager.lift(itemID, at: local($0), in: windowState) },
            holds: { if AlborSplitFlight.of(windowState.id).hold(itemID, at: local($0)) { browserManager.splitManager.makeRoom(for: itemID, in: windowState) } },
            drops: { browserManager.splitManager.drop(itemID, in: windowState) }))
        .onHoverTracking { hovering = $0 }
        .help("Drag to move this pane")
        .accessibilityElement()
        .accessibilityLabel("Move pane")
        .accessibilityAction(named: "Move left") { step(-1) }
        .accessibilityAction(named: "Move right") { step(1) }
    }

    private func local(_ point: CGPoint) -> CGPoint {
        let frame = AlborSplitFlight.of(windowState.id).frame
        return CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
    }

    /// `x` is the pointer's place among the panes, `width` wide in all.
    private func move(to x: CGFloat, in width: CGFloat) {
        guard let split = windowState.shownSplit else { return }
        let order = split.shown.map(\.itemID), frames = split.frames(in: width)
        guard let index = order.firstIndex(of: itemID) else { return }
        func middle(_ at: Int) -> CGFloat? {
            order.indices.contains(at) ? frames[order[at]].map { CGFloat($0.x + $0.width / 2) } : nil
        }
        if let next = middle(index + 1), x > next { swap(to: index + 1) }
        else if let previous = middle(index - 1), x < previous { swap(to: index - 1) }
    }

    private func swap(to index: Int) {
        browserManager.splitManager.move(itemID, to: index, in: windowState)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    private func step(_ by: Int) {
        guard let order = windowState.shownSplit?.shown.map(\.itemID), let index = order.firstIndex(of: itemID),
              order.indices.contains(index + by) else { return }
        browserManager.splitManager.move(itemID, to: index + by, in: windowState)
        browserManager.splitManager.save(windowState)
    }
}

/// AppKit, so a drag here moves the pane and never the window: the toolbars lie in the title band.
private struct AlborSplitGripArea: NSViewRepresentable {
    let began: () -> Void
    let place: (CGFloat) -> CGFloat?
    let moved: (CGFloat, CGFloat) -> Void
    let ended: () -> Void
    let readies: () -> Void
    /// False when it can't be picked up: the only one shown, or without motion.
    let lifts: (CGPoint) -> Bool
    let holds: (CGPoint) -> Void
    let drops: () -> Void

    final class Area: NSView {
        var parent: AlborSplitGripArea?
        private var watch: Any?
        /// The pointer among the panes when the drag began, less the pointer in the window.
        private var offset: CGFloat = 0
        private var width: CGFloat = 0
        private var dragging = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDown(with event: NSEvent) {
            parent?.began()
            guard let container = splitWidth, let place = parent?.place(container) else { return }
            width = container
            dragging = true
            offset = place + TopBarMetrics.horizontalPadding + convert(event.locationInWindow, from: nil).x - event.locationInWindow.x
            NSCursor.closedHand.push()
            follow(from: event.locationInWindow)
        }

        /// Its own watch over the drag: a pane over the row has left the split, and this view with it.
        private func follow(from start: NSPoint) {
            guard let parent else { return }
            parent.readies()
            let height = window?.contentView?.bounds.height ?? 0
            var held: Bool?
            watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [self] event in
                let at = event.locationInWindow, point = CGPoint(x: at.x, y: height - at.y)
                if event.type == .leftMouseUp {
                    if let watch { NSEvent.removeMonitor(watch) }
                    watch = nil
                    guard held == true else { return event }
                    dragging = false
                    NSCursor.pop()
                    parent.drops()
                    return nil
                }
                if held == nil, hypot(at.x - start.x, at.y - start.y) > 4 { held = parent.lifts(point) }
                if held == true { parent.holds(point) }
                return held == false ? event : nil
            }
        }

        override func mouseDragged(with event: NSEvent) {
            if dragging { parent?.moved(event.locationInWindow.x + offset, width) }
        }

        override func mouseUp(with event: NSEvent) {
            guard dragging else { return }
            dragging = false
            NSCursor.pop()
            parent?.ended()
        }

        /// The pages' container is as wide as the row of toolbars.
        private var splitWidth: CGFloat? {
            func search(_ view: NSView) -> SplitPaneView? { view as? SplitPaneView ?? view.subviews.lazy.compactMap(search).first }
            return window?.contentView.flatMap(search)?.superview?.bounds.width
        }
    }

    func makeNSView(context: Context) -> Area {
        let area = Area()
        area.parent = self
        return area
    }

    func updateNSView(_ area: Area, context: Context) { area.parent = self }
}

/// Minimise and close, at the end of a pane's toolbar.
struct AlborSplitPaneButtons: View {
    let itemID: UUID
    let color: Color
    var minimises = true
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        HStack(spacing: 0) {
            if minimises {
                Button { browserManager.splitManager.minimize(itemID, in: windowState) } label: {
                    Label { Text("Minimise Pane") } icon: { AlborIcon(.minus) }
                }
                .help("Minimise")
                .disabled((windowState.shownSplit?.shown.count ?? 0) < 2)
            }
            Button { withAnimation(NookDesign.Motion.standard) { browserManager.tabs.close(itemID) } } label: {
                Label { Text("Close Tab") } icon: { AlborIcon(.close) }
            }
            .help("Close tab")
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(color)
        .buttonStyle(NookIconButtonStyle(size: TopBarMetrics.control, radius: TopBarMetrics.buttonRadius))
    }
}
