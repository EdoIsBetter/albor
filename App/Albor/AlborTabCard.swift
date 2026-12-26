// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTabCard.swift
//  Albor
//
//  The card beside a tab the pointer rests on (owner, 5 Dec 2026; Dia's, plus a thumbnail):
//  the page's picture, its title and host, and Pin, Bookmark, Split view and Ask Albor AI.
//  Beside a sidebar row, under a top tab. Timing is the favorite card's (FavoritePreview):
//  0.6 s to show, 0.15 s from one tab to the next, 0.2 s to travel into the card.
//
//  The picture is the one the Control-Tab switcher keeps (`switcherSnapshot`, taken as the
//  window leaves a tab); a tab not shown since launch has none, and its card goes without.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

@MainActor @Observable
final class AlborTabCard {
    static let shared = AlborTabCard()

    enum Placement { case trailing, below }

    private(set) var itemID: UUID?
    private(set) var windowID: UUID?
    private(set) var placement: Placement = .trailing

    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var rowUnderPointer: UUID?
    @ObservationIgnored private var pointerOverCard = false
    /// Its split list is open: the card stays, whatever the pointer passes on its way there.
    @ObservationIgnored var held = false

    private static let restDelay: Duration = .milliseconds(600)
    private static let switchDelay: Duration = .milliseconds(150)
    private static let closeDelay: Duration = .milliseconds(200)

    func rowHover(_ itemID: UUID, hovering: Bool, placement: Placement, in window: BrowserWindowState) {
        guard !held else { return }
        guard hovering else {
            if rowUnderPointer == itemID {
                rowUnderPointer = nil
                closeSoon()
            }
            return
        }
        rowUnderPointer = itemID
        guard self.itemID != itemID, !NookDragSessionManager.shared.isDragging else { return }
        pending?.cancel()
        let delay = self.itemID == nil ? Self.restDelay : Self.switchDelay
        pending = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, rowUnderPointer == itemID, !NookDragSessionManager.shared.isDragging else { return }
            self.placement = placement
            self.itemID = itemID
            self.windowID = window.id
        }
    }

    #if DEBUG
    /// `scripts/albor/cmd tab-card:<n>`: the card for the window's n-th tab, without a pointer.
    func debugShow(_ itemID: UUID, placement: Placement, in window: BrowserWindowState) {
        pending?.cancel()
        self.placement = placement
        self.itemID = itemID
        self.windowID = window.id
    }
    #endif

    func cardHover(_ hovering: Bool) {
        pointerOverCard = hovering
        if hovering { pending?.cancel() } else { closeSoon() }
    }

    func dismiss() {
        pending?.cancel()
        rowUnderPointer = nil
        held = false
        pointerOverCard = false   // a card closed by its own button never hears the pointer leave
        guard itemID != nil else { return }
        itemID = nil
        windowID = nil
        NotificationCenter.default.post(name: .alborHoverCardClosed, object: nil)
    }

    private func closeSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: Self.closeDelay)
            guard !Task.isCancelled, rowUnderPointer == nil, !pointerOverCard, !held else { return }
            dismiss()
        }
    }
}

extension Notification.Name {
    /// The tab card or the favourites' preview went away (HoverSidebarManager holds the auto-hide sidebar for them).
    static let alborHoverCardClosed = Notification.Name("albor.hoverCardClosed")
}

/// The hovered tab's frame, so the card can hang beside or under it.
struct AlborTabCardAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Makes this view a tab the card can come up for. A click on it puts the card away.
    func alborTabCardSource(_ itemID: UUID, placement: AlborTabCard.Placement) -> some View {
        modifier(AlborTabCardSource(itemID: itemID, placement: placement))
    }
}

/// A sidebar row: folders get no card.
struct AlborTabCardRow: ViewModifier {
    let item: Item
    func body(content: Content) -> some View {
        if item.isFolder { content } else { content.alborTabCardSource(item.id, placement: .trailing).alborTabSpot(item.id) }
    }
}

private struct AlborTabCardSource: ViewModifier {
    let itemID: UUID
    let placement: AlborTabCard.Placement
    @Environment(BrowserWindowState.self) private var windowState

    func body(content: Content) -> some View {
        // Read here, in the body, so the row re-reports its frame when the card moves to it.
        let shown = AlborTabCard.shared.itemID == itemID && AlborTabCard.shared.windowID == windowState.id
        content
            .onHover { AlborTabCard.shared.rowHover(itemID, hovering: $0, placement: placement, in: windowState) }
            .simultaneousGesture(TapGesture().onEnded { AlborTabCard.shared.dismiss() })
            .anchorPreference(key: AlborTabCardAnchorKey.self, value: .bounds) { shown ? $0 : nil }
    }
}

// MARK: - Card

enum AlborTabCardMetrics {
    static let width: CGFloat = 260
    /// Card edge to the picture and the buttons; their radii are `radius − inset` (concentric).
    static let inset: CGFloat = NookDesign.Spacing.md                 // 8
    static let radius: CGFloat = NookDesign.Radius.xl                 // 16
    static let innerRadius: CGFloat = radius - inset                  // 8
    static let thumbnailHeight: CGFloat = 150
    /// The words sit 4 further in than the picture: 12 from the card's edge.
    static let textInset: CGFloat = NookDesign.Spacing.xs             // 4
    static let button: CGFloat = 32
    /// Past the sidebar's edge (the row's 8 inset, then this), or under a top tab.
    static let gap: CGFloat = NookDesign.Spacing.sm                   // 6
}

/// Drawn in the window, like `FavoritePreviewOverlay`.
struct AlborTabCardOverlay: View {
    let anchor: Anchor<CGRect>?
    @Environment(BrowserWindowState.self) private var windowState
    private let card = AlborTabCard.shared

    var body: some View {
        GeometryReader { proxy in
            let itemID = card.windowID == windowState.id ? card.itemID : nil
            let place = itemID == nil ? nil : anchor.map { proxy[$0] }
            ZStack(alignment: .topLeading) {
                if let row = place, let itemID {
                    let edge = NookDesign.Spacing.md
                    let width = AlborTabCardMetrics.width
                    AlborTabCardView(itemID: itemID)
                        .frame(width: width)
                        .fixedSize(horizontal: false, vertical: true)
                        .onHoverTracking { card.cardHover($0) }
                        .alignmentGuide(.top) { _ in 0 }
                        // Trailing: past the sidebar's inset and the 6 pt gutter to the page card, then `gap` clear of it.
                        .offset(
                            x: card.placement == .trailing
                                ? min(row.maxX + NookDesign.Spacing.sidebarInset + NookDesign.Spacing.sm + AlborTabCardMetrics.gap, proxy.size.width - width - edge)
                                : min(max(edge, row.midX - width / 2), proxy.size.width - width - edge),
                            y: card.placement == .trailing
                                ? min(max(edge, row.minY - AlborTabCardMetrics.inset), proxy.size.height - 280)
                                : row.maxY + AlborTabCardMetrics.gap
                        )
                        // Out of the tab, a few points and gone in 0.12 s; it leaves by fading only (owner, 26 Dec 2026).
                        // From tab to tab it is the same card, moving.
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(x: card.placement == .trailing ? -6 : 0, y: card.placement == .below ? -6 : 0)),
                            removal: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // On the tab's place, not its id: the place comes a pass later, and the card used to pop in unanimated.
            .animation(NookDesign.Motion.quick, value: place)
        }
    }
}

struct AlborTabCardView: View {
    let itemID: UUID
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var splitting = false
    #if DEBUG
    /// Opens the split list, for a picture of it.
    static let splitProbe = Notification.Name("AlborTabCardSplitProbe")
    #endif

    private var tabs: TabsController { browserManager.tabs }

    var body: some View {
        if let item = tabs.item(itemID) {
            let session = tabs.session(for: itemID)
            let url = tabs.currentURL(for: item)
            VStack(alignment: .leading, spacing: AlborTabCardMetrics.inset) {
                if let picture = session?.switcherSnapshot {
                    Image(nsImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: AlborTabCardMetrics.width - 2 * AlborTabCardMetrics.inset,
                               height: AlborTabCardMetrics.thumbnailHeight, alignment: .top)
                        .clipShape(NookDesign.Radius.shape(AlborTabCardMetrics.innerRadius))
                        .overlay(NookDesign.Radius.shape(AlborTabCardMetrics.innerRadius)
                            .strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                }
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text(tabs.title(for: item))
                        .font(NookDesign.Font.label)
                        .lineLimit(2)
                    if let host = url?.host() {
                        Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, AlborTabCardMetrics.textInset)
                .padding(.top, session?.switcherSnapshot == nil ? AlborTabCardMetrics.textInset : 0)
                actions(item, url: url)
            }
            .padding(AlborTabCardMetrics.inset)
            .nookFloatingSurface(in: NookDesign.Radius.shape(AlborTabCardMetrics.radius))
        }
    }

    // MARK: Actions

    private func actions(_ item: Item, url: URL?) -> some View {
        let pinned = tabs.section(of: itemID).map { if case .pinned = $0 { true } else { false } } ?? false
        let canPin = pinned || tabs.section(of: itemID).map { if case .tabs = $0 { true } else { false } } ?? false
        let saved = url.flatMap { AlborBookmarkStore.shared.bookmark(for: $0, in: windowState.bookmarkSpaceID) } != nil
        let web = url.map { ["http", "https"].contains($0.scheme ?? "") } ?? false
        return HStack(spacing: 0) {
            AlborTabCardButton(icon: .pin, help: pinned ? "Unpin tab" : "Pin tab", filled: pinned) { togglePin(pinned) }
                .disabled(!canPin)
            Spacer(minLength: 0)
            AlborTabCardButton(icon: .bookmark, help: saved ? "Remove bookmark" : "Bookmark this page", filled: saved) {
                toggleBookmark(item, url: url, saved: saved)
            }
            .disabled(!web)
            Spacer(minLength: 0)
            // The split's own Add list (owner, 24 Dec 2026; it opened beside the current tab at once).
            AlborTabCardButton(icon: .split, help: "Open in split view", on: splitting) {
                AlborTabCard.shared.held = true
                splitting = true
            }
            .popover(isPresented: $splitting, arrowEdge: .bottom) {
                AlborTabList(isPresented: $splitting,
                             adding: { browserManager.splitManager.add($0, beside: itemID, in: windowState) },
                             beside: itemID)
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
            .onChange(of: splitting) { _, open in if !open { AlborTabCard.shared.dismiss() } }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Self.splitProbe)) { _ in splitting = true }
            #endif
            Spacer(minLength: 0)
            AlborTabCardButton(icon: .chat, help: "Ask Albor AI about this page", action: .toggleAIAssistant) { ask() }
                .disabled(!web)
        }
        .padding(.horizontal, AlborTabCardMetrics.textInset)
    }

    private func togglePin(_ pinned: Bool) {
        if pinned {
            tabs.unpin(itemID)
        } else if let spaceID = tabs.spaceID(of: itemID) ?? windowState.spaceID {
            tabs.pin(itemID, to: .pinned(spaceID: spaceID))
        }
    }

    private func toggleBookmark(_ item: Item, url: URL?, saved: Bool) {
        guard let url, let spaceID = windowState.bookmarkSpaceID else { return }
        let store = AlborBookmarkStore.shared
        if saved, let mark = store.bookmark(for: url, in: spaceID) {
            store.delete(mark.id)
        } else {
            _ = store.addLink(title: tabs.title(for: item), url: url, in: spaceID)
        }
    }

    /// Shows the page and opens Albor AI beside it.
    private func ask() {
        AlborTabCard.shared.dismiss()
        tabs.select(itemID, in: windowState)
        if !windowState.isSidebarAIChatVisible { browserManager.toggleAISidebar(for: windowState) }
    }
}

/// A card button: 32 square, r8 (concentric with the card's 16 across its 8 inset).
private struct AlborTabCardButton: View {
    let icon: AlborIconName
    let help: String
    var filled = false
    /// Its list is open.
    var on = false
    var action: ShortcutAction? = nil
    let perform: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: perform) {
            AlborIcon(icon, size: 16, filled: filled)
                .foregroundStyle(Color.primary.opacity(isEnabled ? 0.8 : 0.3))
                .frame(width: AlborTabCardMetrics.button, height: AlborTabCardMetrics.button)
                .background(NookDesign.Radius.shape(AlborTabCardMetrics.innerRadius)
                    .fill((hovering || on) && isEnabled ? NookDesign.Surface.fill : .clear))
                .contentShape(NookDesign.Radius.shape(AlborTabCardMetrics.innerRadius))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .environment(\.alborIconHover, hovering && isEnabled)
        .alborHelp(help, action)
        .accessibilityLabel(help)
    }
}
