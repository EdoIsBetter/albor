// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageRules.swift
//  Albor
//
//  The parts of the page tools that need no page: what changed between two looks, how much of a map is
//  said, where a point of a screenshot is on the page. The diff's shape (+ came, - gone, ~ changed, new
//  text, keyed by refs that stay) is Yab's AgentPage.diff (Apache-2.0).
//  Foundation only: scripts/albor/check-hands checks it on its own.
//

import Foundation

/// One line of a page map: "e3 button \"Next\"", indented as it sits.
struct AlborLine: Equatable {
    var text: String
    /// On the screen now.
    var inView = true
}

/// A page as it was looked at.
struct AlborSnapshot: Equatable {
    var url = ""
    /// Which document: a new one after a navigation or reload.
    var doc = ""
    var title = ""
    var lines: [AlborLine] = []
    /// The page's words, a line each, for telling what an action changed.
    var said: [String] = []
}

enum AlborPageRules {
    static let mapBudget = 12_000
    static let diffBudget = 4_000
    static let diffLines = 40

    /// "e12" or "f1e3".
    static func isRef(_ text: String) -> Bool {
        text.range(of: #"^(f\d+)?e\d+$"#, options: .regularExpression) != nil
    }

    /// The frame a ref is in (0 is the page's own).
    static func frame(of ref: String) -> Int {
        guard ref.hasPrefix("f"), let e = ref.firstIndex(of: "e") else { return 0 }
        return Int(ref[ref.index(after: ref.startIndex)..<e]) ?? 0
    }

    /// One line, at most `limit` characters.
    static func clip(_ string: String, _ limit: Int) -> String {
        let flat = string.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
    }

    // MARK: - The map

    /// The map in at most `budget` characters, in the page's order: what is on the screen first gets the room.
    static func render(_ lines: [AlborLine], filter: String = "", limit: Int = .max, budget: Int = mapBudget) -> String {
        var wanted = Array(lines.enumerated())
        let needle = filter.trimmingCharacters(in: .whitespaces).lowercased()
        if !needle.isEmpty { wanted = wanted.filter { $0.element.text.lowercased().contains(needle) } }
        guard !wanted.isEmpty else {
            return needle.isEmpty ? "(nothing to act on here)" : "(nothing matches “\(filter)”)"
        }
        var chosen: [Int] = []
        var room = budget
        var count = 0
        for onScreen in [true, false] {
            for (index, line) in wanted where line.inView == onScreen {
                let cost = line.text.count + 1
                if count >= limit || cost > room { continue }
                room -= cost
                count += 1
                chosen.append(index)
            }
        }
        var out = chosen.sorted().map { lines[$0].text }
        let cut = wanted.count - chosen.count
        if cut > 0 {
            let hidden = wanted.filter { !chosen.contains($0.offset) && $0.element.inView }.count
            out.append("… \(cut) more line\(cut == 1 ? "" : "s") not shown (\(hidden == 0 ? "all off screen" : "\(hidden) on screen")). Pass filter, or scroll and look again.")
        }
        return out.joined(separator: "\n")
    }

    // MARK: - What changed

    /// What differs between two looks at the same document. Nil when most of the page changed: then the
    /// page itself says more.
    static func diff(_ a: AlborSnapshot, _ b: AlborSnapshot) -> String? {
        func keyed(_ lines: [AlborLine]) -> [(key: String, line: String)] {
            var seen: [String: Int] = [:]
            return lines.compactMap { entry in
                let bare = entry.text.trimmingCharacters(in: .whitespaces)
                guard !bare.isEmpty else { return nil }
                let first = bare.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
                if isRef(first) { return (first, bare) }
                // Two same headings are two lines, not one.
                seen[bare, default: 0] += 1
                return ("\(bare)#\(seen[bare]!)", bare)
            }
        }
        let old = keyed(a.lines), new = keyed(b.lines)
        let was = Dictionary(old.map { ($0.key, $0.line) }, uniquingKeysWith: { _, last in last })
        var now: Set<String> = []
        var came: [String] = [], changed: [String] = []
        for (key, line) in new {
            now.insert(key)
            if let before = was[key] { if before != line { changed.append("~ " + line) } } else { came.append("+ " + line) }
        }
        let gone = old.filter { !now.contains($0.key) }.map { "- " + $0.line }
        let oldSaid = Set(a.said)
        // Words already shown on a changed or new line aren't said twice.
        let shown = (came + changed).joined(separator: "\n")
        let fresh = b.said.filter { !oldSaid.contains($0) && !shown.contains("\"\($0)\"") }
        let newSaid = Set(b.said)
        let lost = a.said.filter { !newSaid.contains($0) }.count

        let total = came.count + changed.count + gone.count
        if total > diffLines * 2 && total > max(12, new.count * 2 / 3) { return nil }
        if total == 0 && fresh.isEmpty && lost == 0 { return "Nothing on the page changed." }
        var out: [String] = []
        if total > 0 {
            let all = changed + came + gone
            out.append("changed:")
            var room = diffBudget - 800
            var kept = 0
            for line in all where kept < diffLines && line.count < room {
                out.append(line)
                room -= line.count + 1
                kept += 1
            }
            if kept < all.count {
                out.append("… \(all.count - kept) more changes (\(came.count) came, \(gone.count) gone, \(changed.count) changed). page_elements shows the page.")
            }
        }
        if !fresh.isEmpty {
            out.append("new text: " + fresh.prefix(8).map { "“\($0.prefix(80))”" }.joined(separator: " · ")
                       + (fresh.count > 8 ? " … (\(fresh.count - 8) more)" : ""))
        }
        if lost > 0 && total == 0 && fresh.isEmpty { out.append("\(lost) line\(lost == 1 ? "" : "s") of text gone") }
        return out.joined(separator: "\n")
    }

    // MARK: - Screenshot points

    /// What the last picture showed, for reading a point given in it.
    struct Shot: Equatable {
        /// The picture's pixels.
        var width: Double
        var height: Double
        /// The part of the web view it shows, in the view's points.
        var viewWidth: Double
        var viewHeight: Double
        /// Page zoom × magnification.
        var scale: Double
        var url: String
        var scrollX: Double
        var scrollY: Double
    }

    /// A pixel of the picture as a point of the page's viewport (CSS pixels); nil outside the picture.
    static func point(x: Double, y: Double, in shot: Shot) -> CGPoint? {
        guard x.isFinite, y.isFinite, x >= 0, y >= 0, x < shot.width, y < shot.height, shot.scale > 0 else { return nil }
        return CGPoint(x: x * shot.viewWidth / shot.width / shot.scale, y: y * shot.viewHeight / shot.height / shot.scale)
    }
}
