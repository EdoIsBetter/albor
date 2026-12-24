// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

/// The window's split shown as one sidebar row (from `BrowserWindowState.split`).
/// Each pane's visuals are `SplitHalfLabel` in NookUI; this file is the drag source around them.
struct SplitTabRow: View {
    let panes: [Item]
    /// The drop zone the panes drag from.
    let zoneID: DropZoneID

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.alborTabsAcross) private var across
    @State private var isHovering = false

    /// The whole row is the selection while the window shows the split.
    private var isActive: Bool { panes.contains { $0.id == windowState.selectedItemID } }

    /// In the sidebar three or more names don't fit: the pane in use keeps its name, the others are icons.
    private var named: UUID? {
        guard panes.count > 2, !across else { return nil }
        return isActive ? windowState.selectedItemID : panes.first?.id
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(panes) { pane in
                if pane.id != panes.first?.id {
                    Rectangle()
                        .fill(NookDesign.Surface.hairline)
                        .frame(width: NookDesign.Size.hairlineWidth)
                        .padding(.vertical, NookDesign.Spacing.sm)
                }
                SplitHalfTab(item: pane, zoneID: zoneID, showsTitle: named == nil || named == pane.id)
            }
        }
        .frame(height: NookDesign.Tab.height)
        .nookTabSurface(selected: isActive, hovered: isHovering)
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHoverTracking { isHovering = $0 }
    }
}

private struct SplitHalfTab: View {
    let item: Item
    let zoneID: DropZoneID
    let showsTitle: Bool

    @Environment(TabsController.self) private var tabs
    @ObservedObject private var dragSession = NookDragSessionManager.shared

    var body: some View {
        let session = tabs.session(for: item.id)
        NookDragSourceView(
            item: NookDragItem(tabId: item.id, title: tabs.title(for: item), urlString: tabs.currentURL(for: item)?.absoluteString ?? ""),
            icon: session?.favicon,
            zoneID: zoneID,
            manager: dragSession
        ) {
            SplitHalfLabel(item: item, showsTitle: showsTitle)
        }
        // An icon alone is a tab icon with a row's padding on both sides.
        .frame(width: showsTitle ? nil : NookDesign.Size.favicon + NookDesign.Spacing.rowPadding * 2)
        .opacity(dragSession.draggedItem?.tabId == item.id ? NookDesign.Surface.unloadedOpacity : 1)
    }
}
