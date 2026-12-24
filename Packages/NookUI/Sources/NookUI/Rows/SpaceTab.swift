// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceTab.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import NookSettings
import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore
import NookWeb

public extension EnvironmentValues {
    /// Albor: the top row's tabs in order, so VoiceOver can say "2 of 7".
    @Entry var alborTabOrder: [UUID] = []
}

/// Albor: a clickable area of at least 24 × 24 round a smaller glyph, which draws nothing and moves
/// nothing. `lean` is the side all the extra width goes to, away from a neighbouring target.
public struct AlborHitArea: Shape {
    public enum Lean: Sendable { case center, leading, trailing }
    var lean: Lean

    public init(lean: Lean = .center) { self.lean = lean }

    public func path(in rect: CGRect) -> Path {
        let width = max(rect.width, 24), height = max(rect.height, 24)
        let x = switch lean {
        case .center: rect.midX - width / 2
        case .leading: rect.maxX - width
        case .trailing: rect.minX
        }
        return Path(CGRect(x: x, y: rect.midY - height / 2, width: width, height: height))
    }
}

/// One tab row in the sidebar outline.
public struct SpaceTab: View {
    @AppStorage(AlborPrefs.Key.highContrastTabTitles) private var highContrastTitles = false
    @AppStorage(AlborPrefs.Key.addressOnCurrentTab) private var addressOnCurrent = false
    @AppStorage(AlborPrefs.Key.tabNumbers) private var tabNumbers = true
    @Environment(\.alborCompactSidebar) private var compact
    @Environment(\.alborTabsAcross) private var across
    @Environment(\.alborFavoriteDimmed) private var favoriteDimmed
    @Environment(\.alborTabOrder) private var tabOrder

    /// The ⌘ number that selects this tab: 1–8 by position, 9 for the last.
    private var shortcutNumber: Int? {
        let order = tabs.displayOrder(in: windowState)
        guard let index = order.firstIndex(of: item.id) else { return nil }
        if index < 8 { return index + 1 }
        return index == order.count - 1 ? 9 : nil
    }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.alborTitlesOverPage) private var overPage
    let item: Item
    var menuContext: TabMenuContext = .sidebar
    /// A tab with a trail of child tabs draws a chevron that collapses it, as a folder row does.
    var hasChildren = false

    @State private var isHovering: Bool = false
    @State private var isCloseHovering: Bool = false
    @State private var isResetHovering: Bool = false
    @State private var draftName: String = ""
    @State private var selectedOnPress = false
    @FocusState private var isTextFieldFocused: Bool
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions
    @Environment(\.nookSettings) private var nookSettings
    private let renameState = SidebarRenameState.shared

    @Environment(TabsController.self) private var tabs
    private var session: PageSession? { tabs.session(for: item.id) }
    private var isRenaming: Bool { renameState.itemID == item.id }
    private var isUnloaded: Bool { session?.isUnloaded ?? true }


    public init(
        item: Item,
        menuContext: TabMenuContext = .sidebar,
        hasChildren: Bool = false
    ) {
        self.item = item
        self.menuContext = menuContext
        self.hasChildren = hasChildren
    }

    /// The folder row's chevron; clicking it collapses the trail without selecting the tab.
    private var trailChevron: some View {
        let isOpen = tabs.isOpen(folder: item.id)
        return Button(action: {
            withAnimation(NookDesign.Motion.spring) { tabs.toggleFolder(item.id) }
        }) {
            AlborIcon(.forward, size: NookDesign.Size.rowGlyph + 1)
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .animation(NookDesign.Motion.standard, value: isOpen)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    public var body: some View {
        // Albor: Settings › Tabs › Show the address on the current tab (its title under the pointer).
        let isCurrent = tabs.selectedItemID(in: windowState) == item.id
        let host = isCurrent && addressOnCurrent && !isHovering
            ? tabs.currentURL(for: item)?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } : nil
        let title = host ?? tabs.title(for: item)
        Button(action: {
            let current = tabs.selectedItemID(in: windowState)
            if clickHolds(.command) {
                windowState.multiSelection.toggle(item.id, current: current)
                return
            }
            if clickHolds(.shift) {
                windowState.multiSelection.extend(to: item.id, rows: tabs.sectionTabIDs(containing: item.id, in: windowState), current: current)
                return
            }
            windowState.multiSelection.clear()
            if selectedOnPress {
                selectedOnPress = false
            } else if isCurrentTab {
                // Albor (owner, 22 Dec 2026): across the top the row is also dragged, so there a
                // rename takes a double-click.
                if !across || isDoubleClick { startRename(title) }
            } else {
                if isRenaming { commitRename() }
                tabs.select(item.id, in: windowState)
            }
        }) {
            HStack(spacing: NookDesign.Spacing.md) {
                if hasChildren && !compact { trailChevron }
                // Albor: the icon strip shows the site icon alone, centred.
                if compact { Spacer(minLength: 0) }
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    .overlay(alignment: .bottomTrailing) {
                        // The tab DevMCP page tools act on.
                        if tabs.agentItemID == item.id {
                            AlborIcon(.sparkle, size: 10, filled: true)
                                .foregroundStyle(.primary)
                                .padding(NookDesign.Spacing.xxs / 2)
                                .background(.background, in: Circle())
                                .offset(x: NookDesign.Spacing.xs, y: NookDesign.Spacing.xs)
                        }
                    }
                    .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                if let session, session.hasAudioContent || session.hasPlayingAudio || session.isAudioMuted {
                    Button(action: { session.toggleMute() }) {
                        AlborIcon(session.isAudioMuted ? .volumeOff : .volume, size: NookDesign.Size.rowGlyph + 1)
                            .foregroundStyle(.secondary)
                            // Leftwards, clear of the close button on a narrow tab.
                            .contentShape(AlborHitArea(lean: compact ? .center : .leading))
                    }
                    .buttonStyle(.plain)
                    .help(session.isAudioMuted ? "Unmute" : "Mute")
                }

                if compact {
                    Spacer(minLength: 0)
                } else {
                    if isRenaming {
                        TextField("", text: $draftName)
                            .font(NookDesign.Tab.font)
                            .foregroundStyle(.primary)
                            .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                            .textFieldStyle(.plain)
                            .onSubmit { commitRename() }
                            .onEscapeKey { renameState.itemID = nil }
                            .focused($isTextFieldFocused)
                            .onAppear {
                                if draftName.isEmpty { draftName = title }
                                isTextFieldFocused = true
                            }
                    } else {
                        // Hidden shrinkable copy sizes the row; the visible copy is laid out at
                        // full width and faded, so long titles never widen the row.
                        Text(title)
                            .font(NookDesign.Tab.font)
                            .lineLimit(1)
                            .hidden()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay(alignment: .leading) {
                                label(title)
                                    .font(NookDesign.Tab.font)
                                    // Albor (owner, 19 Dec 2026, Zen's way): one ink and one weight (regular) for
                                    // every title; the selected tab stands out by its fill.
                                    .fontWeight(highContrastTitles ? nil : .regular)
                                    // Albor: Settings › Appearance › High contrast tab titles.
                                    .foregroundStyle(highContrastTitles ? (colorScheme == .dark ? Color.white : Color.black) : AlborInk.title(space: windowState.isIncognito ? nil : windowState.spaceID.flatMap { tabs.space($0) }, draft: windowState.spaceDraftTheme, dark: colorScheme == .dark, selected: isCurrentTab, overPage: overPage))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .id(title)
                                    .transition(.blurReplace)
                            }
                            // Only a rename animates; a page changing its own title swaps without motion.
                            .animation(NookDesign.Motion.spring, value: item.customTitle)
                            // On hover the text ends before the close button.
                            .nookTrailingFade(reserving: isHovering ? NookDesign.Size.row + (showsReset ? NookDesign.Size.rowButton : 0) : 0)
                            .textSelection(.disabled)
                            // Albor (owner, 19 Dec 2026): a sleeping tab's title is not faded; only its icon is.
                    }
                }
            }
            // Albor: ⌘1–⌘8 (and ⌘9, the last tab) shown while ⌘ is held (Settings › Tabs).
            .overlay(alignment: .trailing) {
                if tabNumbers, !compact, !isHovering, AlborCommandKey.shared.held, let number = shortcutNumber {
                    Text("⌘\(number)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(NookDesign.Surface.fill, in: Capsule())
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .trailing) {
                if isHovering && !compact {
                    HStack(spacing: 0) {
                        // Resets a pinned tab whose page left its pinned URL; sits left of close and fades in with it.
                        if showsReset {
                            Button { tabs.resetToHome(item.id) } label: {
                                AlborIcon(.undo, size: 13)
                                    .foregroundStyle(.primary)
                                    .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                                    .background(isResetHovering ? NookDesign.Surface.fillPressed : Color.clear)
                                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                                    .contentShape(AlborHitArea(lean: .leading))
                            }
                            .buttonStyle(.plain)
                            .help("Back to Pinned Page")
                            .onHoverTracking { isResetHovering = $0 }
                        }
                        // Synced loaded tabs: "-" unloads the page; unloaded synced tabs: "x" removes the item;
                        // tabs section: "x" closes.
                        let useUnload = tabs.isSynced(item.id) && !isUnloaded
                        Button(action: {
                            if useUnload { tabs.unload(item.id) } else { tabs.remove(item.id) }
                            // The next row slides under the pointer; let it show its close button.
                            HoverResync.request(after: NookDesign.Motion.tabCloseDuration)
                        }) {
                            AlborIcon(useUnload ? .minus : .close, size: 13)
                                .foregroundStyle(.primary)
                                .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                                .background(isCloseHovering ? NookDesign.Surface.fillPressed : Color.clear)
                                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                                .contentShape(AlborHitArea(lean: showsReset ? .trailing : .center))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .help(useUnload ? "Put to Sleep" : "Close")
                        .onHoverTracking { hovering in
                            isCloseHovering = hovering
                        }
                    }
                }
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .frame(minWidth: 0, maxWidth: .infinity)
            .overlay {
                if isRenaming {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(accentColor, lineWidth: NookDesign.Size.hairlineWidth)
                }
            }
            // Albor: over the surface, under the icon.
            .background {
                if isCurrentTab, let favoriteDimmed, let page = item.url {
                    AlborFavoriteGlow(page: page, hovered: isHovering, dimmed: favoriteDimmed)
                }
            }
            .nookTabSurface(selected: isCurrentTab || isMultiSelected, hovered: isHovering)
            .help(compact ? title : "")
            // Developer Mode on this tab's site, marked as Arc marks it.
            .overlay {
                if nookSettings.isDeveloperSite(tabs.currentURL(for: item)?.host) {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(Color.yellow, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
        // Albor (28 Nov 2026): selects on release, not on press, so dragging a tab onto the page
        // for a split keeps you on the tab you were on.
        .buttonStyle(NookTabButtonStyle())
        // Albor: the top row's tabs for VoiceOver.
        .modifier(AlborTabVoice(on: across, renaming: isRenaming, title: tabs.title(for: item),
                                value: voiceValue, selected: isCurrentTab,
                                select: {
                                    windowState.multiSelection.clear()
                                    tabs.select(item.id, in: windowState)
                                },
                                actions: { voiceActions }))
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
            // Read by the middle-click handler in AppDelegate. Only clear the slot if
            // it still points at this row, so the enter of the next row wins the race
            // against the exit of this one.
            if hovering {
                windowState.hoveredItemID = item.id
            } else if windowState.hoveredItemID == item.id {
                windowState.hoveredItemID = nil
            }
        }
        .onChange(of: isTextFieldFocused) { _, focused in
            if isRenaming && !focused { commitRename() }
        }
        .onChange(of: isRenaming) { _, renaming in
            if renaming { draftName = title }
        }
        .contextMenu {
            TabContextMenu(itemID: item.id, context: menuContext, across: across)
                .environment(windowState)
                .environment(tabs)
                .environment(\.tabActions, actions)
        }
    }

    /// "Tab, 2 of 7, muted, asleep".
    private var voiceValue: String {
        var parts = [compact ? "Favourite" : "Tab"]
        if let index = tabOrder.firstIndex(of: item.id) { parts.append("\(index + 1) of \(tabOrder.count)") }
        if session?.isAudioMuted == true { parts.append("muted") }
        if isUnloaded { parts.append("asleep") }
        return parts.joined(separator: ", ")
    }

    /// What the row's own buttons do.
    @ViewBuilder
    private var voiceActions: some View {
        let useUnload = tabs.isSynced(item.id) && !isUnloaded
        // A favourite has no close button, and closing a sleeping one would remove it.
        if useUnload {
            Button("Put to Sleep") { tabs.unload(item.id) }
        } else if !compact {
            Button("Close Tab") { tabs.remove(item.id) }
        }
        if let session, session.hasAudioContent || session.hasPlayingAudio || session.isAudioMuted {
            Button(session.isAudioMuted ? "Unmute" : "Mute") { session.toggleMute() }
        }
        if showsReset {
            Button("Back to Pinned Page") { tabs.resetToHome(item.id) }
        }
    }

    private var accentColor: Color { actions?.accentColor ?? .accentColor }

    /// The row text: tidied (`TidyTitles`), and a search page's site in a softer tone after its query.
    private func label(_ title: String) -> Text {
        let tidy = tabs.tidyTitle(for: item)
        guard tidy.showsSite, let site = tidy.siteName else { return Text(tidy.title) }
        return Text(tidy.title) + Text("  " + site).foregroundColor(.secondary)
    }

    private var isMultiSelected: Bool {
        windowState.multiSelection.contains(item.id) && tabs.selectedItems(in: windowState).contains(item.id)
    }

    /// Whether the key is down for the click being handled.
    private func clickHolds(_ key: EventModifiers) -> Bool {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        return key == .command ? flags.contains(.command) : flags.contains(.shift)
        #else
        return false
        #endif
    }

    private var isDoubleClick: Bool {
        #if os(macOS)
        return NSApp.currentEvent?.clickCount == 2
        #else
        return false
        #endif
    }

    private var isCurrentTab: Bool {
        tabs.selectedItemID(in: windowState) == item.id
    }

    private var showsReset: Bool { tabs.hasLeftHome(item.id) }

    /// A plain press on another tab selects it at once; the release then has nothing to do.
    private func selectOnPress() {
        selectedOnPress = false
        guard !isCurrentTab, !clickHolds(.command), !clickHolds(.shift) else { return }
        windowState.multiSelection.clear()
        selectedOnPress = true
        tabs.select(item.id, in: windowState)
    }

    private func startRename(_ title: String) {
        draftName = title
        renameState.itemID = item.id
        isTextFieldFocused = true
    }

    /// Empty input clears the custom title.
    private func commitRename() {
        guard isRenaming else { return }
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        renameState.itemID = nil
        isTextFieldFocused = false
        if name != tabs.title(for: item) || name.isEmpty {
            tabs.rename(item.id, name.isEmpty ? nil : name)
        }
    }
}

/// Albor: one VoiceOver element for a tab, in place of the row's separate parts.
private struct AlborTabVoice<Actions: View>: ViewModifier {
    let on: Bool
    let renaming: Bool
    let title: String
    let value: String
    let selected: Bool
    let select: () -> Void
    @ViewBuilder let actions: () -> Actions

    func body(content: Content) -> some View {
        if on {
            content
                .accessibilityElement(children: renaming ? .contain : .ignore)   // the name field stays reachable
                .accessibilityLabel(title)
                .accessibilityValue(value)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { select() }
                .accessibilityActions(actions)
        } else {
            content
        }
    }
}
