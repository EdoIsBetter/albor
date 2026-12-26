// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSplitPanel.swift
//  Albor
//
//  The split's name in the row above its panes, and the panel it opens (owner, 23 Dec 2026, after
//  Dia's): rename it, give it a colour and an icon, add a page, find one, and go to a pane.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

private enum Metrics {
    static let width: CGFloat = 340
    static let inset: CGFloat = NookDesign.Spacing.lg
    static let picture = CGSize(width: 44, height: 56)
    static let row: CGFloat = 72
    /// 44 with the gaps over and under it, as the Add list's.
    static let search: CGFloat = 28
    static let visibleRows = 5
    static let icon: CGFloat = NookDesign.Size.favicon
    /// Kept clear round a logo that lies over another.
    static let clear: CGFloat = 1.5
    /// At rest each logo lies this far over the one before; under the pointer they stand this far apart.
    static let together: CGFloat = -5
    static let apart: CGFloat = 4
    /// They spring a little past their places and settle.
    @MainActor static var spread: Animation { moves ? .timingCurve(0.3, 1.3, 0.4, 1, duration: 0.32) : NookDesign.Motion.panel }
    static let dot: CGFloat = 16
    static let dotStep: CGFloat = 24
    /// Puts the last dot where the button's was.
    static let dotEnd: CGFloat = (TopBarMetrics.control - dotStep) / 2
    @MainActor static var moves: Bool { AlborSplitFlight.travels }
    /// Deep enough to tell apart as a frame, and few enough for one row, as Dia's; the last is the owner's own.
    static let colours = ["pine", "blue", "ocean", "iris", "berry", "coral", "ember"].compactMap(AlborColorway.named)
}

/// What a split's colour does to its name: a colourway's fill with the text that reads on it.
struct AlborSplitColor {
    let fill: Color
    let text: Color

    init?(_ id: String?, dark: Bool) {
        guard let look = AlborColorway.named(id) else { return nil }
        func color(_ c: ThemeRGB) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b) }
        fill = color(look.swatch(shade: dark ? -1 : 0, dark: dark))
        text = dark || look.whiteText ? .white.opacity(0.92) : look.theme.alborColorwayInk.map(color) ?? .black
    }
}

/// The split's colour on the backdrop, round its row and its pages.
struct AlborSplitTint: View {
    let split: SplitRecord
    @Environment(\.nookSettings) private var nookSettings
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let color = AlborSplitColor(split.color, dark: colorScheme == .dark) {
            let card = AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings)
            NookDesign.Radius.shape(card ? NookDesign.Radius.card : 0)
                .fill(color.fill.opacity(split.strength ?? SplitRecord.defaultStrength))
                .transition(.opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - The name

struct AlborSplitName: View {
    let split: SplitRecord
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) private var colorScheme
    @State private var open = false
    @State private var hovering = false
    /// Runs from 0 to 1 as a page joins: the light that goes along the name.
    @State private var wave = 1.0

    static func title(_ split: SplitRecord, _ tabs: TabsController) -> String {
        split.name ?? split.itemIDs.lazy.compactMap { tabs.item($0) }.first.map { tabs.title(for: $0) } ?? "Split"
    }

    var body: some View {
        let tabs = browserManager.tabs
        let items = split.itemIDs.compactMap { tabs.item($0) }
        let title = Self.title(split, tabs)
        let color = AlborSplitColor(split.color, dark: colorScheme == .dark)
        let logos = items.prefix(AlborSplitMetrics.stackedIcons)
        let stands = hovering || open
        Button { open.toggle() } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                if let icon = split.icon, !icon.isEmpty { SpaceIcon(icon) }
                AtMost(width: AlborSplitMetrics.nameWidth) {
                    Text(title)
                        .font(NookDesign.Font.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textRenderer(AlborTitleWave(progress: wave))
                }
                HStack(spacing: stands ? Metrics.apart : Metrics.together) {
                    ForEach(logos) { item in
                        logo(item, tabs.session(for: item.id), under: item.id != logos.last?.id, apart: stands)
                            .transition(.asymmetric(insertion: Metrics.moves ? .modifier(active: Arriving(on: true), identity: Arriving(on: false)) : .opacity, removal: .opacity))
                    }
                }
                .fixedSize()
            }
            .padding(.trailing, -NookDesign.Spacing.xs)   // as far from the end as from the top
        }
        .buttonStyle(AlborSplitPillStyle(on: open, color: color))
        .onHoverTracking { inside in withAnimation(Metrics.spread) { hovering = inside } }
        .overlay { AlborPillWave(progress: wave, color: color?.text ?? .primary).allowsHitTesting(false).accessibilityHidden(true) }
        .fixedSize(horizontal: false, vertical: true)
        .animation(Metrics.moves ? .spring(response: 0.42, dampingFraction: 0.8) : .easeOut(duration: 0.12), value: split.itemIDs)
        .onChange(of: split.itemIDs) { old, new in
            guard Metrics.moves, new.count > old.count else { return }
            wave = 0
            // It sets off as the logo lands.
            withAnimation(.timingCurve(0.3, 0, 0.35, 1, duration: 0.75).delay(0.16)) { wave = 1 }
        }
        .help("Rename, colour and find pages")
        .accessibilityLabel("\(title), split view, \(items.count) pages")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            AlborSplitPanel(isPresented: $open)
                .environmentObject(browserManager)
                .environment(windowState)
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: AlborSplitHeader.probe)) { note in
            if note.object as? String == "hover" { withAnimation(Metrics.spread) { hovering.toggle() } }
        }
        #endif
    }

    /// The one after it cuts its shape out of it, so logos over one another stay tidy with nothing behind them.
    private func logo(_ item: Item, _ session: PageSession?, under: Bool, apart: Bool) -> some View {
        let radius = NookDesign.Radius.xs
        return ItemFavicon(item: item, session: session)
            .frame(width: Metrics.icon, height: Metrics.icon)
            .clipShape(NookDesign.Radius.shape(radius))
            .mask {
                Rectangle()
                    .overlay {
                        if under {
                            NookDesign.Radius.shape(radius + Metrics.clear)
                                .frame(width: Metrics.icon + Metrics.clear * 2, height: Metrics.icon + Metrics.clear * 2)
                                .offset(x: Metrics.icon + (apart ? Metrics.apart : Metrics.together))
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
            }
    }
}

/// As wide as what is in it, up to a width: a frame with a maximum would fill it.
private struct AtMost: Layout {
    let width: CGFloat

    private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize {
        .init(width: min(proposal.width ?? width, width), height: proposal.height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(offer(proposal)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}

/// A page's logo joining the split: up over the edge and into its place, as the sun in Albor's mark.
private struct Arriving: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? 0.4 : 1)
            .offset(x: on ? 26 : 0, y: on ? 20 : 0)
            .opacity(on ? 0 : 1)
    }
}

/// The light that goes along the split's name when a page joins, from its logo to the far end.
private struct AlborPillWave: View, Animatable {
    var progress: Double
    let color: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if progress > 0, progress < 1 {
            GeometryReader { proxy in
                let width = proxy.size.width, band: CGFloat = 120
                LinearGradient(colors: [.clear, color.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: band)
                    .offset(x: width - (width + band) * progress)
                    .opacity(min(1, (1 - progress) * 3))
            }
            .clipShape(NookDesign.Radius.shape(TopBarMetrics.buttonRadius))
        }
    }
}

/// The letters rise a little as the light passes, one after another.
private struct AlborTitleWave: TextRenderer {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard progress > 0, progress < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        for line in layout {
            let bounds = line.typographicBounds.rect, reach: CGFloat = 44
            let crest = bounds.maxX + reach - (bounds.width + reach * 2) * progress
            for run in line {
                for letter in run {
                    let away = (letter.typographicBounds.rect.midX - crest) / reach
                    var here = context
                    if abs(away) < 1 { here.translateBy(x: 0, y: -2.5 * pow(cos(away * .pi / 2), 2)) }
                    here.draw(letter)
                }
            }
        }
    }
}

// MARK: - The panel

struct AlborSplitPanel: View {
    @Binding var isPresented: Bool
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var draft = ""
    @State private var renaming = false
    @State private var colouring = false
    @State private var clicks: Any?
    @State private var coloursPlace = CGRect.zero
    @State private var strengthPlace = CGRect.zero
    @State private var picking = false
    @State private var adding = false
    @State private var overName = false
    @FocusState private var focus: Field?
    private enum Field { case name, search }

    private var tabs: TabsController { browserManager.tabs }

    var body: some View {
        if let split = windowState.split {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                header(split)
                search
                    .overlay(alignment: .top) { if colouring, split.color != nil { transparency } }
                    .zIndex(1)
                rule
                pages(split)
                rule
                Button {
                    isPresented = false
                    browserManager.splitManager.separate(in: windowState)
                } label: {
                    Text("Separate tabs").frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RowStyle(height: NookDesign.Size.row))
            }
            .padding(Metrics.inset)
            .frame(width: Metrics.width)
            .onChange(of: colouring) { _, on in watchClicks(on) }
            .onDisappear { watchClicks(false) }
            // The pages on screen as they look now; the minimised ones have theirs.
            .onAppear { for pane in split.shown { tabs.session(for: pane.itemID)?.captureSwitcherSnapshot() } }
            // Calms the page showing through; past the edges so the popover's arrow has it too (as AlborTabList).
            .background(NookDesign.Surface.windowBackground.opacity(0.6).padding(-40))
        }
    }

    /// From side to side, as the Add list's.
    private var rule: some View {
        Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth).padding(.horizontal, -Metrics.inset)
    }

    /// The space picker's own control, as a colour there has it. It floats over what is under the colours:
    /// a panel that grew for it threw its title and its colours about while they moved.
    private var transparency: some View {
        let shape = NookDesign.Radius.shape(TopBarMetrics.buttonRadius)
        return AlborTransparencySlider(strength: Binding(
            get: { windowState.split?.strength ?? SplitRecord.defaultStrength },
            set: { value in edit { $0.strength = value } }), reset: SplitRecord.defaultStrength)
            .padding(NookDesign.Spacing.lg)
            .background(shape.fill(Color(nsColor: NookDesign.Surface.alborSurface)))
            .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { strengthPlace = $0 }
            .onDisappear { strengthPlace = .zero }
            .transition(Metrics.moves ? .scale(scale: 0.96, anchor: .top).combined(with: .opacity) : .opacity)
    }

    // MARK: Name, colour, icon, add

    private func header(_ split: SplitRecord) -> some View {
        HStack(spacing: NookDesign.Spacing.xs) {
            // The colours unfold over the name's end, from the button, and nothing beside them moves.
            ZStack(alignment: .trailing) {
                name(split)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, colouring ? coloursWidth + NookDesign.Spacing.xs : TopBarMetrics.control + NookDesign.Spacing.xs)
                    .transaction { $0.animation = nil }
                colourButton(split)
                colours(split)
            }
            tool("Icon", on: $picking) {
                if let icon = split.icon, !icon.isEmpty { SpaceIcon(icon) } else { AlborIcon(.smilePlus) }
            } content: {
                SpaceIconPicker(icon: Binding(get: { split.icon ?? "" }, set: { value in edit { $0.icon = value.isEmpty ? nil : value } }),
                                title: "Split icon") { picking = false }
            }
            tool("Add a page", on: $adding) { AlborIcon(.plus) } content: {
                AlborTabList(isPresented: $adding, adding: { browserManager.splitManager.add($0, in: windowState) })
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
        }
    }

    @ViewBuilder
    private func name(_ split: SplitRecord) -> some View {
        if renaming {
            TextField(AlborSplitName.title(SplitRecordName.none(split), tabs), text: $draft)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.titleLarge)
                .focused($focus, equals: .name)
                .onSubmit(rename)
                .onExitCommand { renaming = false }
                .onChange(of: focus) { _, now in if now != .name { rename() } }
                .padding(.horizontal, NookDesign.Spacing.md)
                .frame(height: TopBarMetrics.control)
                .background(NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius).fill(NookDesign.Surface.fillPressed))
        } else {
            Button {
                draft = split.name ?? ""
                renaming = true
                DispatchQueue.main.async { focus = .name }
            } label: {
                HStack(spacing: NookDesign.Spacing.md) {
                    FadingTitle(text: AlborSplitName.title(split, tabs))
                    if !colouring {
                        Image(systemName: "pencil").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .scaleEffect(overName || !Metrics.moves ? 1 : 0.4, anchor: .bottomLeading)
                            .opacity(overName ? 1 : 0)
                    }
                }
            }
            .buttonStyle(RowStyle(height: TopBarMetrics.control))
            .onHoverTracking { inside in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { overName = inside } }
            .allowsHitTesting(!colouring)
            .help("Rename")
            .accessibilityLabel("Rename \(AlborSplitName.title(split, tabs))")
        }
    }

    private func colourButton(_ split: SplitRecord) -> some View {
        Button { withAnimation(NookDesign.Motion.panel) { colouring = true } } label: {
            if let color = AlborSplitColor(split.color, dark: colorScheme == .dark) {
                dot(color.fill)
            } else {
                Circle().strokeBorder(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center), lineWidth: 1.5)
                    .frame(width: Metrics.dot, height: Metrics.dot)
            }
        }
        .buttonStyle(NookIconButtonStyleAlbor(radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
        .help("Colour")
        .accessibilityLabel("Colour")
        .opacity(colouring ? 0 : 1)
        // Back as the last of the colours goes.
        .animation(colouring || !Metrics.moves ? .easeOut(duration: 0.1) : .easeOut(duration: 0.12).delay(0.12), value: colouring)
        .allowsHitTesting(!colouring)
        .accessibilityHidden(colouring)
    }

    private func tool(_ name: String, on: Binding<Bool>, @ViewBuilder icon: () -> some View, @ViewBuilder content: @escaping () -> some View) -> some View {
        Button { on.wrappedValue.toggle() } label: { icon().frame(width: 16, height: 16) }
            .buttonStyle(NookIconButtonStyleAlbor(on: on.wrappedValue, radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
            .help(name)
            .accessibilityLabel(name)
            .popover(isPresented: on, arrowEdge: .bottom, content: content)
    }

    private func rename() {
        guard renaming else { return }
        renaming = false
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        edit { $0.name = name.isEmpty ? nil : name }
    }

    private func edit(_ change: (inout SplitRecord) -> Void) { browserManager.splitManager.edit(windowState, change) }

    private var coloursWidth: CGFloat { CGFloat(Metrics.colours.count + 1) * Metrics.dotStep + Metrics.dotEnd }

    /// The row the button unfolds into: each grows in its own place, one after another from the button, and
    /// they fade the other way round (timed from Dia's). Their transparency comes up under them.
    private func colours(_ split: SplitRecord) -> some View {
        let dark = colorScheme == .dark, count = Metrics.colours.count
        return HStack(spacing: 0) {
            colour("No colour", on: split.color == nil, place: 0) {
                Circle().strokeBorder(Color(nsColor: .secondaryLabelColor), lineWidth: 1.5).frame(width: Metrics.dot, height: Metrics.dot)
            } action: {
                edit { $0.color = nil; $0.strength = nil }
                fold()
            }
            ForEach(Array(Metrics.colours.enumerated()), id: \.element.id) { index, look in
                let color = AlborSplitColor(look.id, dark: dark)
                colour(look.name, on: split.color == look.id, place: Double(index + 1) / Double(count)) { dot(color?.fill ?? .clear) } action: {
                    withAnimation(NookDesign.Motion.panel) { edit { $0.color = look.id } }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { coloursPlace = $0 }
        .padding(.trailing, Metrics.dotEnd)
        .allowsHitTesting(colouring)
        .accessibilityHidden(!colouring)
    }

    private func fold() { withAnimation(NookDesign.Motion.panel) { colouring = false } }

    /// A click anywhere but the colours and their transparency folds them away, and still does what it was for.
    private func watchClicks(_ on: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = on ? NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let content = event.window?.contentView {
                let point = CGPoint(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y)
                if !coloursPlace.insetBy(dx: -4, dy: 0).contains(point), !strengthPlace.contains(point) { fold() }
            }
            return event
        } : nil
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)).frame(width: Metrics.dot, height: Metrics.dot)
    }

    /// `place` runs from 0, the far end, to 1, at the button.
    private func colour(_ name: String, on: Bool, place: Double, @ViewBuilder dot: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            dot()
                .overlay { if on { Circle().strokeBorder(Color(nsColor: .labelColor), lineWidth: 1.5).padding(-3) } }
                .scaleEffect(colouring || !Metrics.moves ? 1 : 0.3)
                // Folding, it only fades, and is small again for the next time once it can't be seen.
                .animation(colouring ? unfold(place) : .linear(duration: 0.01).delay(0.3), value: colouring)
                .opacity(colouring ? 1 : 0)
                .animation(colouring ? unfold(place) : .easeOut(duration: 0.1).delay(Metrics.moves ? place * 0.12 : 0), value: colouring)
                .frame(width: Metrics.dotStep, height: TopBarMetrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func unfold(_ place: Double) -> Animation {
        Metrics.moves ? .spring(response: 0.2, dampingFraction: 0.9).delay((1 - place) * 0.09) : .easeOut(duration: 0.12)
    }

    // MARK: Pages

    private var search: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(.search).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            TextField("Search pages", text: $query)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.body)
                .focused($focus, equals: .search)
                .onSubmit { if let first = found.first { go(first) } }
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: Metrics.search)
        .contentShape(Rectangle())
        .onTapGesture { focus = .search }
    }

    /// The split's pages; on a search also this space's other open tabs, which a click adds.
    private var found: [Item] {
        guard let split = windowState.split else { return [] }
        let panes = split.itemIDs.compactMap { tabs.item($0) }
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return panes }
        func flatten(_ items: [Item]) -> [Item] {
            items.flatMap { ($0.isFolder ? [] : [$0]) + flatten(tabs.children(of: .folder(itemID: $0.id))) }
        }
        let others = windowState.spaceID.map { flatten(tabs.children(of: .pinned(spaceID: $0)) + tabs.children(of: .tabs(spaceID: $0))) } ?? []
        return (panes + others.filter { !split.contains($0.id) }).filter { item in
            let text = "\(tabs.title(for: item)) \(tabs.currentURL(for: item)?.absoluteString ?? "")".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    @ViewBuilder
    private func pages(_ split: SplitRecord) -> some View {
        let items = found
        if items.isEmpty {
            Text("No pages found").font(NookDesign.Font.body).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .frame(maxWidth: .infinity).frame(height: Metrics.row)
        } else {
            ScrollView {
                VStack(spacing: 0) { ForEach(items) { page($0, split) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(items.count, Metrics.visibleRows)) * Metrics.row)
        }
    }

    private func page(_ item: Item, _ split: SplitRecord) -> some View {
        let session = tabs.session(for: item.id)
        let url = tabs.currentURL(for: item)
        let inSplit = split.contains(item.id)
        let host = AlborNewTab.isNewTab(url) ? "New page" : url?.host()?.replacing(/^www\./, with: "") ?? ""
        let state = !inSplit ? (host.isEmpty ? "Not in this split" : "\(host) · Not in this split") : split.shows(item.id) ? host : host.isEmpty ? "Minimised" : "\(host) · Minimised"
        return Button { go(item) } label: {
            HStack(spacing: NookDesign.Spacing.lg) {
                picture(item, session)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tabs.title(for: item)).font(NookDesign.Font.body).lineLimit(1).truncationMode(.tail)
                    Text(state).font(NookDesign.Font.caption).foregroundStyle(Color(nsColor: .secondaryLabelColor)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(RowStyle(height: Metrics.row))
        .accessibilityLabel("\(tabs.title(for: item)), \(state)")
        .contextMenu {
            if split.shows(item.id), split.shown.count > 1 {
                Button("Minimise Pane") { browserManager.splitManager.minimize(item.id, in: windowState) }
            }
            Button("Close Tab") { tabs.close(item.id) }
        }
    }

    private func picture(_ item: Item, _ session: PageSession?) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.sm)
        return ZStack(alignment: .top) {
            Color(nsColor: NookDesign.Surface.alborSurface)
            if let image = session?.switcherSnapshot ?? AlborSplitFlight.of(windowState.id).page(of: item.id) ?? AlborSplitPictures.picture(for: item.id) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: Metrics.picture.width, height: Metrics.picture.height, alignment: .top)
        .clipShape(shape)
        .modifier(AlborSplitPictureShadow())
        .overlay(alignment: .bottomTrailing) {
            AlborSplitBadge(item: item, session: session)
                .offset(x: AlborSplitMetrics.badgeOut * 2 - 2, y: AlborSplitMetrics.badgeOut * 2 - 2)   // out past this corner instead
        }
    }

    /// To a page on screen; any other shows as a preview first, and joins from there.
    private func go(_ item: Item) {
        isPresented = false
        if windowState.split?.shows(item.id) != true, browserManager.peekManager.present(tab: item.id, in: windowState) { return }
        if windowState.split?.contains(item.id) == true { browserManager.splitManager.restore(item.id, in: windowState) }
        else { browserManager.splitManager.enterSplit(with: item.id, in: windowState) }
    }

    /// Fades out where it runs out of room, rather than losing letters to dots.
    private struct FadingTitle: View {
        let text: String

        var body: some View {
            Text(text).font(NookDesign.Font.titleLarge).lineLimit(1).hidden()
                .frame(minWidth: 0, alignment: .leading)
                .overlay(alignment: .leading) {
                    ViewThatFits(in: .horizontal) {
                        Text(text).font(NookDesign.Font.titleLarge).lineLimit(1).fixedSize()
                        Color.clear.overlay(alignment: .leading) {
                            Text(text).font(NookDesign.Font.titleLarge).lineLimit(1).fixedSize()
                        }
                        .clipped()
                        .mask(HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18) })
                    }
                }
        }
    }

    private struct RowStyle: ButtonStyle {
        let height: CGFloat
        @State private var hovering = false

        func makeBody(configuration: Configuration) -> some View {
            let shape = NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius)
            configuration.label
                .font(NookDesign.Font.body)
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(.horizontal, NookDesign.Spacing.md)
                .frame(height: height)
                .background(shape.fill(hovering || configuration.isPressed ? NookDesign.Surface.selection : .clear))
                .contentShape(shape)
                .onHoverTracking { hovering = $0 }
        }
    }
}

private enum SplitRecordName {
    static func none(_ split: SplitRecord) -> SplitRecord {
        var split = split
        split.name = nil
        return split
    }
}
