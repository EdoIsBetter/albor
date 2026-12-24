// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTopCells.swift
//
//  What the top row shows, in order: tabs, folders with their tabs after them, and the split pair
//  (docs/albor/top-tabs-plan.md, part 4).
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct AlborTopCell: Identifiable {
    enum Kind {
        case tab
        case folder(open: Bool)
        /// Where an open folder ends: the space after its tray, so that its last place and the one
        /// beside it can both be dropped on. `item` is the folder.
        case end
        case split([Item])
    }
    let item: Item
    var kind: Kind
    /// The folders, and tabs with a trail, that hold it.
    let holders: [UUID]

    var id: String { if case .end = kind { "end-\(item.id)" } else { item.id.uuidString } }
    /// Changes when the row has to move.
    var key: String { if case .folder(let open) = kind { "\(id)\(open)" } else { id } }
    var isFolder: Bool { if case .folder = kind { true } else { false } }
    var isEnd: Bool { if case .end = kind { true } else { false } }

    /// It or, in a split, one of its panes.
    func shows(_ id: UUID?) -> Bool {
        switch kind {
        case .split(let panes): panes.contains { $0.id == id }
        case .end: false
        case .tab, .folder: id == item.id
        }
    }

    /// Part of what moves with this item.
    func belongs(to id: UUID?) -> Bool {
        guard let id else { return false }
        return shows(id) || holders.contains(id) || (isEnd && item.id == id)
    }

    /// How many tabs wide.
    var tabs: Int {
        switch kind {
        case .tab: 1
        case .split(let panes): panes.count
        case .folder, .end: 0
        }
    }

    /// All but its tabs' own widths. A split is its tabs and the gaps between them, so splitting
    /// neighbours moves nothing.
    @MainActor func fixedWidth(_ controller: TabsController) -> CGFloat {
        switch kind {
        case .tab: 0
        case .split(let panes): CGFloat(panes.count - 1) * AlborTopTabsMetrics.tabGap
        case .folder: TabFolderView.acrossWidth(item, tabs: controller)
        case .end: AlborTopTabsMetrics.folderEnd
        }
    }

    var stop: AlborAcrossDrag.Stop { isEnd ? .end(folder: item) : .item(item) }

    /// Pinned folders first (owner, 22 Dec 2026), then the open tabs.
    @MainActor static func open(in spaceID: UUID, tabs: TabsController, window: BrowserWindowState) -> [AlborTopCell] {
        let selected = window.selectedItemID
        func walk(_ items: [Item], _ holders: [UUID], folded: Bool) -> [AlborTopCell] {
            items.flatMap { item -> [AlborTopCell] in
                let children = tabs.children(of: .folder(itemID: item.id))
                let inside = holders + [item.id]
                guard item.isFolder else {
                    // The open tab shows beside its folder when that is closed. A tab can hold others
                    // too: the trail opened from it, which follows it.
                    let own = !folded || item.id == selected ? [AlborTopCell(item: item, kind: .tab, holders: holders)] : []
                    return own + walk(children, inside, folded: folded)
                }
                let open = tabs.isOpen(folder: item.id)
                let within = walk(children, inside, folded: folded || !open)
                guard !folded else { return within }
                return [AlborTopCell(item: item, kind: .folder(open: open), holders: holders)] + within
                    + (open ? [AlborTopCell(item: item, kind: .end, holders: holders)] : [])
            }
        }
        // The favourites' group has the pinned tabs themselves, but not their trails.
        let kept = tabs.favorites(of: spaceID) + tabs.children(of: .pinned(spaceID: spaceID))
        var cells = kept.flatMap { item in
            item.isFolder ? walk([item], [], folded: false)
                : walk(tabs.children(of: .folder(itemID: item.id)), [item.id], folded: false)
        } + walk(tabs.children(of: .tabs(spaceID: spaceID)), [], folded: false)

        // As in the sidebar: the split is at its first pane that is here.
        if let split = window.split {
            let panes = split.itemIDs.compactMap { tabs.item($0) }
            if panes.count > 1, let anchor = panes.first(where: { pane in cells.contains { $0.shows(pane.id) } }) {
                cells.removeAll { cell in panes.contains { $0.id != anchor.id && cell.shows($0.id) } }
                if let index = cells.firstIndex(where: { $0.shows(anchor.id) }) { cells[index].kind = .split(panes) }
            }
        }
        return cells
    }
}

/// The faint tray behind an open folder and its tabs, in the folder's colour (owner, 22 Dec 2026).
struct AlborFolderTray: View {
    let folder: Item
    let spaceID: UUID
    let open: Bool
    let frame: (x: CGFloat, width: CGFloat)
    @Environment(TabsController.self) private var tabs

    var body: some View {
        NookDesign.Radius.shape(NookDesign.Tab.radius)
            .fill(NookDesign.Surface.readable(AlborFolderColors.shared.color(for: folder.id)?.color
                ?? tabs.space(spaceID)?.accentColor ?? .secondary))
            .opacity(open ? 0.14 : 0)
            .frame(width: max(0, frame.width), height: NookDesign.Tab.height)
            .offset(x: frame.x)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
