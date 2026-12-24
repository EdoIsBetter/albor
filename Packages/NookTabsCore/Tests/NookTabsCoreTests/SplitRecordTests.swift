// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct SplitRecordTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    private func total(_ split: SplitRecord) -> Double { split.shown.reduce(0) { $0 + $1.share } }
    private func three() -> SplitRecord { var s = SplitRecord(left: a, right: b); s.add(c); return s }

    @Test func readsAPairSavedBeforePanes() throws {
        let old = #"{"leftItemID":"\#(a)","rightItemID":"\#(b)","fraction":0.3}"#
        let split = try JSONDecoder().decode(SplitRecord.self, from: Data(old.utf8))
        #expect(split.itemIDs == [a, b])
        #expect(abs(split.panes[0].share - 0.3) < 1e-9 && abs(total(split) - 1) < 1e-9)
    }

    private struct OldPair: Decodable { let leftItemID: UUID; let rightItemID: UUID; let fraction: Double }

    @Test func roundTripsAndStaysReadableByAnEarlierAlbor() throws {
        var split = three()
        split.minimize(b)
        let data = try JSONEncoder().encode(split)
        #expect(try JSONDecoder().decode(SplitRecord.self, from: data) == split)
        let old = try JSONDecoder().decode(OldPair.self, from: data)
        #expect(old.leftItemID == a && old.rightItemID == b && old.fraction > 0 && old.fraction < 1)
    }

    @Test func addingSharesTheWidthAndMovesOneAlreadyHere() {
        var split = three()
        #expect(split.itemIDs == [a, b, c])
        #expect(split.shown.allSatisfy { abs($0.share - 1.0 / 3) < 1e-9 })
        split.add(d, atStart: true)
        #expect(split.itemIDs == [d, a, b, c])
        split.add(d)
        #expect(split.itemIDs == [a, b, c, d] && abs(total(split) - 1) < 1e-9)
    }

    @Test func minimisingKeepsTheLastPaneAndRestoringReturnsIt() {
        var split = three()
        split.minimize(b)
        #expect(split.shown.map(\.itemID) == [a, c] && abs(total(split) - 1) < 1e-9)
        split.minimize(a)
        split.minimize(c)
        #expect(split.shown.map(\.itemID) == [c])
        split.restore(b)
        split.restore(a)
        #expect(split.shown.map(\.itemID) == [a, b, c] && abs(total(split) - 1) < 1e-9)
    }

    @Test func removing() {
        var split = three()
        #expect(split.removing { $0 == b }?.itemIDs == [a, c])
        #expect(split.removing { $0 != b } == nil)
        // The only pane shown closes: a minimised one comes back rather than an empty split.
        split.minimize(a)
        split.minimize(b)
        let left = split.removing { $0 == c }
        #expect(left?.shown.map(\.itemID) == [b])
        #expect(left.map(total) == 1)
    }

    @Test func movingSkipsMinimisedPanes() {
        var split = three()
        split.add(d)
        split.minimize(b)
        split.move(a, to: 1)
        #expect(split.shown.map(\.itemID) == [c, a, d])
        split.move(d, to: 0)
        #expect(split.shown.map(\.itemID) == [d, c, a])
        split.move(d, to: 9)
        #expect(split.shown.map(\.itemID) == [d, c, a])
    }

    @Test func resizingTakesFromTheNextPaneOnly() {
        var split = three()
        split.resize(a, share: 0.9, minimum: 0.1)
        #expect(abs(split.panes[0].share - (2.0 / 3 - 0.1)) < 1e-9)
        #expect(abs(split.panes[1].share - 0.1) < 1e-9 && abs(split.panes[2].share - 1.0 / 3) < 1e-9)
    }

    @Test func framesFillTheWidthOnWholePoints() throws {
        let frames = three().frames(in: 1001, gap: 6)
        let order = try [a, b, c].map { try #require(frames[$0]) }
        #expect(order[0].x == 0 && order[2].x + order[2].width == 1001)
        #expect(order[1].x - (order[0].x + order[0].width) == 6 && order[2].x - (order[1].x + order[1].width) == 6)
        #expect(order.allSatisfy { $0.x == $0.x.rounded() })
    }

    @Test func pruneDropsOnlyThePaneThatWent() throws {
        var f = Fixture()
        let tabs = Parent.tabs(spaceID: f.spaceA)
        let one = f.tab("one", in: tabs), two = f.tab("two", in: tabs), three = f.tab("three", in: tabs)
        var split = SplitRecord(left: one, right: two)
        split.add(three)
        var device = DeviceState()
        device.windows = [WindowRecord(split: split)]
        _ = try f.tree.close(two, now: fixedNow)
        device.prune(against: f.tree)
        #expect(device.windows[0].split?.itemIDs == [one, three])
        _ = try f.tree.close(one, now: fixedNow)
        device.prune(against: f.tree)
        #expect(device.windows[0].split == nil)
    }

    @Test func aNameIconAndColourAreKept() throws {
        var split = SplitRecord(left: UUID(), right: UUID())
        #expect(split.name == nil && split.icon == nil && split.color == nil)
        split.name = "Trip"; split.icon = "airplane"; split.color = "ember"; split.strength = 0.7
        let extra = UUID()
        split.add(extra)
        let left = try #require(split.removing { $0 == extra })
        let back = try JSONDecoder().decode(SplitRecord.self, from: JSONEncoder().encode(left))
        #expect(back == left && back.name == "Trip" && back.icon == "airplane" && back.color == "ember" && back.strength == 0.7)
    }

    @Test func aMinimisedPaneComesBackWhereItIsDropped() {
        let a = UUID(), b = UUID(), c = UUID()
        for place in 0...2 {
            var split = SplitRecord(left: a, right: b)
            split.add(c)
            split.minimize(a)
            split.restore(a, at: place)
            #expect(split.shown.map(\.itemID).firstIndex(of: a) == place)
            #expect(split.shown.count == 3 && split.minimized.isEmpty)
        }
        var split = SplitRecord(left: a, right: b)
        split.minimize(a)
        split.restore(a, at: 9)
        #expect(split.shown.map(\.itemID) == [b, a])
    }
}
