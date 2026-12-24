// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAcrossDrag.swift
//
//  Where a tab dragged along the top row lands. A slot counts what else is in the row before it, so
//  it doesn't change as the rest makes room.
//

import Foundation

public enum AlborAcrossDrag {
    public struct Neighbour: Equatable, Sendable {
        public let width: Double
        public let isFolder: Bool
        public init(width: Double, isFolder: Bool = false) {
            self.width = width
            self.isFolder = isFolder
        }
    }

    /// Where a tab in this slot starts, from the first tab's edge.
    public static func start(ofSlot slot: Int, others: [Neighbour], gap: Double) -> Double {
        others.prefix(max(0, slot)).reduce(0) { $0 + $1.width + gap }
    }

    /// The slot whose middle is nearest the dragged tab's own middle, and the folder the pointer is
    /// over, if any.
    ///
    /// `free` is the slot now kept open. A folder doesn't move aside until the pointer has crossed
    /// its middle third, which is where a tab goes in; otherwise it would slip from under the pointer.
    public static func slot(pointer: Double, middle: Double, width: Double, others: [Neighbour], gap: Double,
                            free: Int? = nil, allows: (Int) -> Bool = { _ in true }) -> (slot: Int, into: Int?) {
        var nearest: (slot: Int, distance: Double)?
        for slot in 0...others.count where allows(slot) {
            let distance = abs(start(ofSlot: slot, others: others, gap: gap) + width / 2 - middle)
            if distance < nearest?.distance ?? .infinity { nearest = (slot, distance) }
        }
        let wanted = nearest?.slot ?? free ?? others.count

        /// A folder's middle third as drawn, with the free slot before or after it.
        func mouth(_ index: Int, freeSlot: Int) -> ClosedRange<Double> {
            let left = start(ofSlot: index, others: others, gap: gap) + (freeSlot <= index ? width + gap : 0)
            return left + others[index].width / 3 ... left + others[index].width * 2 / 3
        }
        var slot = wanted
        if let free, (0...others.count).contains(free) {
            slot = free
            while slot < wanted {
                if others[slot].isFolder, pointer <= mouth(slot, freeSlot: slot).upperBound { break }
                slot += 1
            }
            while slot > wanted {
                if others[slot - 1].isFolder, pointer >= mouth(slot - 1, freeSlot: slot).lowerBound { break }
                slot -= 1
            }
            if !allows(slot) { slot = allows(free) ? free : wanted }
        }
        let into = others.indices.first { others[$0].isFolder && mouth($0, freeSlot: slot).contains(pointer) }
        return (slot, into)
    }

    /// What the row shows, in order. An open folder has an end of its own, so its last place and the
    /// one beside it are two slots.
    public enum Stop: Sendable {
        case item(Item)
        case end(folder: Item)
    }

    /// The saved place for that slot; nil where the dragged item can't go. The row shows folders and
    /// trails flat, so between two tabs of one folder is inside it.
    ///
    /// Pinned folders come before the open tabs. A tab beside them would be a pinned tab, which the
    /// row shows with the favourites and not there, so it has no place between them.
    public static func target(slot: Int, others: [Stop], section: Parent, dragged: Item?,
                              item: (UUID) -> Item?) -> (parent: Parent, after: UUID?)? {
        let ahead: [Parent] = switch slot < others.count ? others[slot] : nil {
        case .item(let next): chain(next, item).map(\.parent)
        case .end(let folder): [.folder(itemID: folder.id)] + chain(folder, item).map(\.parent)
        case nil: [section]
        }
        // Each level around what comes before, inside out, with the item to follow there.
        let levels: [(parent: Parent, after: UUID?)] = switch slot > 0 ? others.prefix(slot).last : nil {
        case .item(let previous): [(.folder(itemID: previous.id), nil)] + chain(previous, item).map { ($0.parent, $0.id) }
        case .end(let folder): chain(folder, item).map { ($0.parent, $0.id) }
        case nil: []
        }
        let isFolder = dragged?.isFolder == true
        let found: (parent: Parent, after: UUID?)
        if let level = levels.first(where: { ahead.contains($0.parent) }) {
            found = level
        } else if let last = levels.last, isFolder, dragged?.parent == last.parent {
            found = last        // between the pinned folders and the open tabs, a pinned folder stays pinned
        } else {
            found = (ahead.last ?? section, nil)
        }
        return isKept(found.parent) && !isFolder ? nil : found
    }

    private static func isKept(_ parent: Parent) -> Bool {
        switch parent {
        case .favorites, .pinned: true
        case .tabs, .folder: false
        }
    }

    /// The item, then the folder or tab holding it, and so on out to the section.
    private static func chain(_ start: Item, _ item: (UUID) -> Item?) -> [Item] {
        var chain = [start]
        while case .folder(let id) = chain[chain.count - 1].parent, let holder = item(id),
              !chain.contains(where: { $0.id == id }) {
            chain.append(holder)
        }
        return chain
    }
}
