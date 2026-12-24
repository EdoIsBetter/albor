// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct AlborAcrossDragTests {
    private typealias Neighbour = AlborAcrossDrag.Neighbour

    @Test func slotsSwapHalfwayAndClamp() {
        let others = Array(repeating: Neighbour(width: 100), count: 3)
        func slot(_ middle: Double) -> Int {
            AlborAcrossDrag.slot(pointer: middle, middle: middle, width: 100, others: others, gap: 2).slot
        }
        #expect(slot(-500) == 0)
        #expect(slot(50) == 0)
        #expect(slot(100) == 0)
        #expect(slot(103) == 1)
        #expect(slot(356) == 3)
        #expect(slot(5000) == 3)
        #expect(AlborAcrossDrag.slot(pointer: 40, middle: 40, width: 36, others: [], gap: 2).slot == 0)
        // A wider neighbour (a favourite with its speaker).
        let mixed = [Neighbour(width: 58), Neighbour(width: 36)]
        #expect(AlborAcrossDrag.slot(pointer: 40, middle: 40, width: 36, others: mixed, gap: 2).slot == 0)
        #expect(AlborAcrossDrag.slot(pointer: 60, middle: 60, width: 36, others: mixed, gap: 2).slot == 1)
        #expect(AlborAcrossDrag.start(ofSlot: 2, others: mixed, gap: 2) == 98)
    }

    /// Dragged slowly across a folder, wherever the tab is held: beside it, in it, beside it on the
    /// other side, with no going back and forth.
    @Test func everyFolderCanBeEnteredFromBothSides() {
        let others = [Neighbour(width: 200), Neighbour(width: 80, isFolder: true), Neighbour(width: 200)]
        for held in [0.05, 0.3, 0.5, 0.7, 0.95] {
            for steps in [Array(stride(from: 0.0, through: 700, by: 1)), Array(stride(from: 700.0, through: 0, by: -1))] {
                var free: Int?
                var seen: [String] = []
                for x in steps {
                    let found = AlborAcrossDrag.slot(pointer: x, middle: x + (0.5 - held) * 200, width: 200, others: others, gap: 2, free: free)
                    free = found.slot
                    let state = found.into == nil ? "\(found.slot)" : "in"
                    if seen.last != state { seen.append(state) }
                }
                let entries = seen.filter { $0 == "in" }.count
                #expect(entries == 1, "held at \(held): \(seen)")
                // Standing still changes nothing.
                let still = AlborAcrossDrag.slot(pointer: steps.last!, middle: steps.last! + (0.5 - held) * 200, width: 200, others: others, gap: 2, free: free)
                #expect(still.slot == free)
            }
        }
    }

    @Test func slotsThatAreNotAllowedAreSkipped() {
        let others = [Neighbour(width: 80, isFolder: true), Neighbour(width: 80, isFolder: true), Neighbour(width: 100)]
        let far = AlborAcrossDrag.slot(pointer: 5, middle: 5, width: 100, others: others, gap: 2, free: 3) { $0 >= 2 }
        #expect(far.slot == 2)
        let over = AlborAcrossDrag.slot(pointer: 40, middle: 60, width: 100, others: others, gap: 2, free: 2) { $0 >= 2 }
        #expect(over.slot == 2 && over.into == 0)
    }

    private let space = UUID()
    private func tab(_ name: String, in parent: Parent) -> Item {
        Item(parent: parent, order: OrderKey("V"), kind: .tab(url: URL(string: "https://example.com/\(name)")!, pageTitle: name))
    }
    private func folder(in parent: Parent) -> Item { Item(parent: parent, order: OrderKey("V"), kind: .folder) }

    private func target(_ slot: Int, _ shown: [AlborAcrossDrag.Stop], _ dragged: Item? = nil) -> (parent: Parent, after: UUID?)? {
        AlborAcrossDrag.target(slot: slot, others: shown, section: .tabs(spaceID: space), dragged: dragged) { id in
            shown.lazy.compactMap { if case .item(let item) = $0, item.id == id { item } else { nil } }.first
        }
    }

    @Test func foldersAndTrails() {
        let section = Parent.tabs(spaceID: space)
        let a = tab("a", in: section), folder = folder(in: section)
        let f1 = tab("f1", in: .folder(itemID: folder.id)), f2 = tab("f2", in: .folder(itemID: folder.id))
        let b = tab("b", in: section), trail = tab("trail", in: .folder(itemID: b.id))
        let shown: [AlborAcrossDrag.Stop] = [.item(a), .item(folder), .item(f1), .item(f2), .end(folder: folder), .item(b), .item(trail)]
        func check(_ slot: Int, _ parent: Parent, _ after: UUID?) {
            let found = target(slot, shown)
            #expect(found?.parent == parent && found?.after == after, "slot \(slot)")
        }
        check(0, section, nil)
        check(1, section, a.id)                          // before the folder
        check(2, .folder(itemID: folder.id), nil)        // its first
        check(3, .folder(itemID: folder.id), f1.id)
        check(4, .folder(itemID: folder.id), f2.id)      // its last
        check(5, section, folder.id)                     // after the folder
        check(6, .folder(itemID: b.id), nil)             // first of b's trail
        check(7, section, b.id)
        #expect(target(0, [])?.parent == section)
        // An open folder with nothing in it, and a closed one.
        #expect(target(1, [.item(folder), .end(folder: folder)])?.parent == .folder(itemID: folder.id))
        #expect(target(2, [.item(folder), .end(folder: folder)])?.after == folder.id)
        #expect(target(1, [.item(folder)])?.parent == section)
    }

    @Test func pinnedFoldersTakeFoldersButNoLooseTabs() {
        let section = Parent.tabs(spaceID: space), pinned = Parent.pinned(spaceID: space)
        let p1 = folder(in: pinned), inside = tab("in", in: .folder(itemID: p1.id)), p2 = folder(in: pinned)
        let a = tab("a", in: section)
        let shown: [AlborAcrossDrag.Stop] = [.item(p1), .item(inside), .end(folder: p1), .item(p2), .item(a)]
        let loose = tab("loose", in: section)
        #expect(target(0, shown, loose) == nil)
        #expect(target(1, shown, loose)?.parent == .folder(itemID: p1.id))
        #expect(target(2, shown, loose)?.after == inside.id)
        #expect(target(3, shown, loose) == nil)
        #expect(target(4, shown, loose)?.parent == section && target(4, shown, loose)?.after == nil)
        let mine = folder(in: pinned), other = folder(in: section)
        #expect(target(0, shown, other)?.parent == pinned)
        #expect(target(3, shown, other)?.after == p1.id)
        #expect(target(4, shown, mine)?.parent == pinned && target(4, shown, mine)?.after == p2.id)
        #expect(target(4, shown, other)?.parent == section)
        // Only pinned folders: the open tabs' section still takes a tab after them.
        #expect(target(1, [.item(p2)], loose)?.parent == section)
    }
}
