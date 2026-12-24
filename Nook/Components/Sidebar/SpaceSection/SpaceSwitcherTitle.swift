// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceSwitcherTitle.swift
//  Nook
//
//  A space's name row between its favorites and its pinned tabs, as in Arc. Clicking it folds the pinned tabs.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SpaceSwitcherTitle: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.alborTitlesOverPage) private var overPage
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    @State private var isHovering = false
    @Environment(\.alborCompactSidebar) private var compact

    let spaceID: UUID
    let onNewSpace: () -> Void

    private var currentSpace: SpaceRecord? {
        tabs.space(spaceID)
    }

    var body: some View {
        if let space = currentSpace {
            // Also the pin target for a space whose pinned section is empty.
            let pinned = Parent.pinned(spaceID: space.id)
            let isDropTarget = dragSession.isDragging && dragSession.activeZone == .target(pinned)
            NookDropZoneHostView(zoneID: .target(pinned), manager: dragSession, onDrop: { itemID in
                let group = tabs.selectedItems(in: windowState)
                if group.contains(itemID) {
                    tabs.pin(group, to: pinned)
                    windowState.multiSelection.clear()
                } else {
                    tabs.pin(itemID, to: pinned)
                }
            }) {
                // Albor (wireframe "space header"): logo tile, name, ⌄. The 20 tile is centred
                // where a favicon is (x 16) and the name starts on the tab titles' line (x 32):
                // 6 + 20 + 6. A click on the row still folds the pinned tabs, as in Arc; the ⌄
                // takes its own clicks.
                HStack(spacing: 6) {
                    if compact { Spacer(minLength: 0) }
                    // Albor (owner, 5 Dec 2026): the icon stands on its own, no tile behind it.
                    leadingIcon(space)
                        .frame(width: 20, height: 20)
                    if compact {
                        Spacer(minLength: 0)   // Albor: the icon strip keeps the logo tile alone
                    } else {
                        title(space)
                        if windowState.privateTree == nil { spaceMenu(space) }
                        Spacer(minLength: 0)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { toggleCollapsed(space) }
                .padding(.leading, compact ? 0 : 6)
                .padding(.trailing, compact ? 0 : NookDesign.Spacing.rowPadding)
                .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                .help(compact ? space.name : "")
                // Same box and hover fill as a tab row.
                .frame(height: NookDesign.Tab.height)
                .nookTabSurface(selected: false, hovered: isHovering || isDropTarget)
                .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                .onHoverTracking { isHovering = $0 }
            }
        }
    }

    /// The space menu on a quiet ⌄ right after the name: always there, so switching, new space
    /// and space settings are one click away (Nook hid them behind a hover-only ellipsis).
    private func spaceMenu(_ space: SpaceRecord) -> some View {
        Menu {
            menuContent(current: space)
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isHovering ? .secondary : .tertiary)
                .frame(width: 16, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Spaces")
    }

    private func hasPinned(_ space: SpaceRecord) -> Bool {
        !tabs.children(of: .pinned(spaceID: space.id)).isEmpty
    }

    private func toggleCollapsed(_ space: SpaceRecord) {
        guard hasPinned(space) else { return }
        withAnimation(NookDesign.Motion.standard) {
            tabs.setPinnedCollapsed(!tabs.isPinnedCollapsed(space: space.id), space: space.id)
        }
    }

    /// The space icon, a chevron on hover when there are pinned tabs to fold.
    @ViewBuilder
    private func leadingIcon(_ space: SpaceRecord) -> some View {
        if isHovering, hasPinned(space) {
            Image(systemName: tabs.isPinnedCollapsed(space: space.id) ? "chevron.right" : "chevron.down")
                .font(.system(size: NookDesign.Size.rowGlyph, weight: .semibold))
                .foregroundStyle(.secondary)
        } else if space.isAgent {
            Image(systemName: "sparkles").foregroundStyle(NookDesign.Surface.agentGradient)
        } else if SpaceIcon.isDot(space.icon) {
            Circle()
                .fill(space.accentColor)
                .frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm)
        } else {
            SpaceIcon(space.icon).foregroundStyle(ink(space)).font(.system(size: 11, weight: .semibold))
        }
    }

    /// The header's ink: space ink in light mode, for the icon and the name alike.
    private func ink(_ space: SpaceRecord) -> Color {
        overPage ? AlborInk.overPage(dark: colorScheme == .dark) : AlborInk.sidebar(space: windowState.isIncognito ? nil : space, draft: windowState.spaceDraftTheme, dark: colorScheme == .dark)
    }

    private func title(_ space: SpaceRecord) -> some View {
        let title = Text(space.name)
            .foregroundStyle(ink(space))
            .font(NookDesign.Font.label)
            .lineLimit(1)
            .fixedSize()
        // A name too long for the title row fades out, the way a tab row's title does.
        return ViewThatFits(in: .horizontal) {
            title
            title
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .nookTrailingFade()
        }
    }

    @ViewBuilder
    private func menuContent(current: SpaceRecord) -> some View {
        ForEach(tabs.orderedSpaces) { space in
            Button {
                tabs.setSpace(space.id, in: windowState)
            } label: {
                if space.id == current.id {
                    Label(space.name, systemImage: "checkmark")
                } else {
                    Text(space.name)
                }
            }
        }
        Divider()
        Button("New Space…", systemImage: "plus", action: onNewSpace)
        Button("Space Settings", systemImage: "gearshape") {
            browserManager.openSettings(tab: .spaces)   // Albor: the Settings page, not the old panel
        }
    }
}
