// Licensed under GPL-3.0. See LICENSE.
//
//  SplitRecord.swift
//  NookTabsCore
//
//  A window's split: two or more pages side by side, in order, each with its share of the width.
//  A minimised pane keeps its place and its share for when it comes back. Pure values: the app
//  decides when, this decides what.
//

import Foundation

public struct SplitPane: Codable, Hashable, Sendable, Identifiable {
    public var itemID: UUID
    /// Of the width the shown panes divide. A minimised pane's is the one it had.
    public var share: Double
    public var isMinimized: Bool
    public var id: UUID { itemID }

    public init(itemID: UUID, share: Double, isMinimized: Bool = false) {
        self.itemID = itemID
        self.share = share
        self.isMinimized = isMinimized
    }
}

public struct SplitRecord: Hashable, Sendable {
    /// Left to right. Always two or more, with at least one shown.
    public private(set) var panes: [SplitPane]
    /// Given by hand; without one the split goes by its first page's title.
    public var name: String?
    /// An SF Symbol's name or one emoji, as a space's icon.
    public var icon: String?
    /// The id of the colourway its name and frame wear (`AlborColorway`), and how much of it, 0 to 1.
    public var color: String?
    public var strength: Double?
    public static let defaultStrength = 0.5

    public init(left: UUID, right: UUID) {
        panes = [SplitPane(itemID: left, share: 0.5), SplitPane(itemID: right, share: 0.5)]
    }

    public var itemIDs: [UUID] { panes.map(\.itemID) }
    public var shown: [SplitPane] { panes.filter { !$0.isMinimized } }
    public var minimized: [SplitPane] { panes.filter(\.isMinimized) }

    public func contains(_ id: UUID?) -> Bool { panes.contains { $0.itemID == id } }
    public func shows(_ id: UUID?) -> Bool { panes.contains { $0.itemID == id && !$0.isMinimized } }

    // MARK: - Changing

    /// Adds `id` at one end with an equal part of the width. One already here moves there.
    public mutating func add(_ id: UUID, atStart: Bool = false) {
        if contains(id) {
            restore(id)
            move(id, to: atStart ? 0 : shown.count - 1)
            return
        }
        let count = Double(shown.count)
        scaleShown(to: count / (count + 1))
        let pane = SplitPane(itemID: id, share: 1 / (count + 1))
        if atStart { panes.insert(pane, at: 0) } else { panes.append(pane) }
    }

    /// Without the items that match; nil once a single page is left.
    public func removing(where gone: (UUID) -> Bool) -> SplitRecord? {
        var split = self
        split.panes.removeAll { gone($0.itemID) }
        guard split.panes.count > 1 else { return nil }
        if split.shown.isEmpty { split.panes[split.panes.count - 1].isMinimized = false }
        split.scaleShown(to: 1)
        return split
    }

    /// The last pane shown stays.
    public mutating func minimize(_ id: UUID) {
        guard shown.count > 1, let index = panes.firstIndex(where: { $0.itemID == id && !$0.isMinimized }) else { return }
        panes[index].isMinimized = true
        scaleShown(to: 1)
    }

    /// Brings a minimised pane back at `index` among the shown ones.
    public mutating func restore(_ id: UUID, at index: Int) {
        restore(id)
        move(id, to: min(max(0, index), shown.count - 1))
    }

    public mutating func restore(_ id: UUID) {
        guard let index = panes.firstIndex(where: { $0.itemID == id && $0.isMinimized }) else { return }
        let share = min(0.75, max(0.1, panes[index].share))
        scaleShown(to: 1 - share)
        panes[index].share = share
        panes[index].isMinimized = false
    }

    /// `index` counts the panes shown.
    public mutating func move(_ id: UUID, to index: Int) {
        let order = shown.map(\.itemID)
        guard let from = order.firstIndex(of: id), order.indices.contains(index), from != index,
              let old = panes.firstIndex(where: { $0.itemID == id }) else { return }
        let pane = panes.remove(at: old)
        guard let target = panes.firstIndex(where: { $0.itemID == order[index] }) else { return }
        panes.insert(pane, at: index > from ? target + 1 : target)
    }

    /// Gives a shown pane `share`, taken from or given to the next one; neither goes under `minimum`.
    public mutating func resize(_ id: UUID, share: Double, minimum: Double) {
        let order = shown.map(\.itemID)
        guard let at = order.firstIndex(of: id), at + 1 < order.count,
              let left = panes.firstIndex(where: { $0.itemID == id }),
              let right = panes.firstIndex(where: { $0.itemID == order[at + 1] }) else { return }
        let both = panes[left].share + panes[right].share
        let least = min(minimum, both / 2)
        panes[left].share = min(both - least, max(least, share))
        panes[right].share = both - panes[left].share
    }

    private mutating func scaleShown(to total: Double) {
        let sum = shown.reduce(0) { $0 + $1.share }
        guard sum > 0 else { return }
        for index in panes.indices where !panes[index].isMinimized { panes[index].share *= total / sum }
    }

    // MARK: - Layout

    public struct Frame: Hashable, Sendable {
        public var x: Double
        public var width: Double
        public init(x: Double, width: Double) { self.x = x; self.width = width }
    }

    /// Where each shown pane goes in `width`, on whole points, `gap` apart; the last ends at the edge.
    public func frames(in width: Double, gap: Double) -> [UUID: Frame] {
        let shown = self.shown
        let usable = max(0, width - gap * Double(shown.count - 1))
        var frames: [UUID: Frame] = [:]
        var share = 0.0
        for (index, pane) in shown.enumerated() {
            let start = (usable * share).rounded() + gap * Double(index)
            share += pane.share
            let end = (index == shown.count - 1 ? usable : (usable * share).rounded()) + gap * Double(index)
            frames[pane.itemID] = Frame(x: start, width: max(1, end - start))
        }
        return frames
    }
}

extension SplitRecord: Codable {
    private enum CodingKeys: String, CodingKey { case panes, leftItemID, rightItemID, fraction, name, icon, color, strength }

    /// Reads the pairs saved before splits held more than two pages.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try? values.decode(String.self, forKey: .name)
        icon = try? values.decode(String.self, forKey: .icon)
        color = try? values.decode(String.self, forKey: .color)
        strength = (try? values.decode(Double.self, forKey: .strength)).map { min(1, max(0, $0)) }
        if let saved = try values.decodeIfPresent([SplitPane].self, forKey: .panes), saved.count > 1 {
            panes = saved
            if shown.isEmpty { panes[0].isMinimized = false }
            scaleShown(to: 1)
        } else {
            let fraction = min(0.95, max(0.05, try values.decode(Double.self, forKey: .fraction)))
            panes = [SplitPane(itemID: try values.decode(UUID.self, forKey: .leftItemID), share: fraction),
                     SplitPane(itemID: try values.decode(UUID.self, forKey: .rightItemID), share: 1 - fraction)]
        }
    }

    /// Writes the first two as the old pair too: an earlier Albor requires those keys, and would
    /// otherwise fail to read the whole file.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(panes, forKey: .panes)
        try values.encodeIfPresent(name, forKey: .name)
        try values.encodeIfPresent(icon, forKey: .icon)
        try values.encodeIfPresent(color, forKey: .color)
        try values.encodeIfPresent(strength, forKey: .strength)
        try values.encode(panes[0].itemID, forKey: .leftItemID)
        try values.encode(panes[1].itemID, forKey: .rightItemID)
        try values.encode(panes[0].share / max(0.0001, panes[0].share + panes[1].share), forKey: .fraction)
    }
}
