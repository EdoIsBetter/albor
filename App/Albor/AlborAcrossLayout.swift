// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAcrossLayout.swift
//
//  The top tab row as a drop target: which of its two groups a dragged tab is over, and where in it.
//

import Foundation
import NookDesign
import NookTabsCore

struct AlborAcrossLayout {
    let spaceID: UUID
    /// A private window has no favourites.
    let takesFavorites: Bool
    /// The favourites with their widths, and the rest with theirs, in the row's order.
    let kept: [(id: UUID, width: CGFloat)]
    let open: [(cell: AlborTopCell, width: CGFloat)]
    let tabWidth: CGFloat
    /// Where each group's first tab starts in the row, scrolled or not.
    let keptOrigin: CGFloat
    let openOrigin: CGFloat
    /// Between the groups as they were before the drag: a line that moved with the tabs making room
    /// would hand a tab back and forth.
    let line: CGFloat
    /// Whether the dragged tab can land in a slot among the open tabs.
    let allows: (_ slot: Int, _ dragged: UUID?) -> Bool

    private static let gap = Double(AlborTopTabsMetrics.tabGap)
    private var favorites: DropZoneID { .favorites(spaceID: spaceID) }

    private func openOthers(_ dragged: UUID?) -> [(cell: AlborTopCell, width: CGFloat)] {
        open.filter { !$0.cell.belongs(to: dragged) }
    }

    private func others(in zone: DropZoneID, _ dragged: UUID?) -> [AlborAcrossDrag.Neighbour] {
        zone == favorites ? kept.filter { $0.id != dragged }.map { .init(width: Double($0.width)) }
            : openOthers(dragged).map { .init(width: Double($0.width), isFolder: $0.cell.isFolder) }
    }

    private func width(in zone: DropZoneID, _ dragged: UUID?) -> CGFloat {
        zone == favorites ? kept.first { $0.id == dragged }?.width ?? NookDesign.Tab.height
            : open.first { $0.cell.shows(dragged) }?.width ?? tabWidth
    }

    /// `current` is where the tab would land now, which is where the row has made room.
    func position(x: CGFloat, grabbedAt fraction: CGFloat, dragged: UUID?, current: DropPosition?) -> DropPosition {
        let own = open.first { $0.cell.shows(dragged) }
        let overFavorites = own?.cell.isFolder != true && isOverFavorites(x: x, left: x - fraction * (own?.width ?? tabWidth))
        let zone: DropZoneID = overFavorites ? favorites : .section(.tabs(spaceID: spaceID))
        let width = width(in: zone, dragged)
        var middle = x + (0.5 - fraction) * width
        // A split is held by one of its panes.
        if !overFavorites, case .split(let panes) = own?.cell.kind {
            let count = CGFloat(panes.count)
            let part = (width - (count - 1) * AlborTopTabsMetrics.tabGap) / count
            let index = CGFloat(panes.firstIndex { $0.id == dragged } ?? 0)
            middle = x + (0.5 - fraction) * part - (index - (count - 1) / 2) * part
        }
        let origin = overFavorites ? keptOrigin : openOrigin
        let found = AlborAcrossDrag.slot(
            pointer: Double(x - origin), middle: Double(middle - origin), width: Double(width),
            others: others(in: zone, dragged), gap: Self.gap,
            free: current?.zone == zone ? current?.index : nil,
            allows: { overFavorites || allows($0, dragged) })
        return DropPosition(zone: zone, index: found.slot, placement: found.into == nil ? .before : .into,
                            folder: found.into.map { openOthers(dragged)[$0].cell.item.id })
    }

    /// Without favourites there is nothing to drag over, so a tab pulled past the row's start is the first.
    private func isOverFavorites(x: CGFloat, left: CGFloat) -> Bool {
        guard takesFavorites else { return false }
        guard kept.isEmpty else { return x < line }
        return left < -18 || (x < 10 && left < -4)
    }

    /// Where the floating card lands: the free place, or the folder it goes into.
    func place(of position: DropPosition, dragged: UUID?) -> (x: CGFloat, width: CGFloat) {
        let others = others(in: position.zone, dragged)
        let width = width(in: position.zone, dragged)
        let origin = position.zone == favorites ? keptOrigin : openOrigin
        if let folder = position.folder, let index = openOthers(dragged).firstIndex(where: { $0.cell.isFolder && $0.cell.item.id == folder }) {
            let start = AlborAcrossDrag.start(ofSlot: index, others: others, gap: Self.gap)
            let room = position.index <= index ? width + AlborTopTabsMetrics.tabGap : 0
            return (origin + CGFloat(start) + room, CGFloat(others[index].width))
        }
        return (origin + CGFloat(AlborAcrossDrag.start(ofSlot: position.index, others: others, gap: Self.gap)), width)
    }
}
