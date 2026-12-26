// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleMerge.swift
//  Albor
//
//  Ramble hears with two of Apple's speech models at once (24 Dec 2026). They misunderstand different things: one
//  heard "150 years" where the other heard "€150". The newer one's text stands; where the other heard a different word,
//  Apple's model on this Mac says which one makes sense.
//
//  The way of asking comes from studies: show only the words in doubt, as a blank with options (ClozeGER, arXiv
//  2405.10025), and let it choose between what was heard, not write its own (arXiv 2409.09554). It leans to whichever
//  option comes first, so it is asked both ways round and only believed when it picks the same words twice.

import Foundation
import FoundationModels

enum AlborRambleMerge {
    /// Loads the model while you are still talking, so the first question isn't slow.
    static func warm() {
        guard #available(macOS 26, *) else { return }
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        if model.isAvailable { LanguageModelSession(model: model, instructions: instructions).prewarm() }
    }

    /// `newer`, with the words `other` heard better. Unchanged when they agree, or when there is no answer in time.
    static func merged(_ newer: String, with other: String) async -> String {
        shaped(await reworded(newer, with: other), like: other)
    }

    /// What only the other one writes down: a time as one ("7.30" is "7:30"), and the "new line" you asked for, which the
    /// newer one leaves out altogether.
    private static func shaped(_ text: String, like other: String) -> String {
        var result = text
        for time in Set(other.split(whereSeparator: \.isWhitespace).map { trimmed(String($0)) }) where time.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil {
            let digits = time.replacingOccurrences(of: ":", with: "[.]?")
            result = result.replacingOccurrences(of: "(?<![\\d.,€$£])\(digits)(?![\\d%]|[.,]\\d| ?(?:euro|dollar|pound|percent))", with: time, options: .regularExpression)
        }
        let lines = other.components(separatedBy: "\n")
        for (above, below) in zip(lines, lines.dropFirst()) {
            guard let last = above.split(whereSeparator: \.isWhitespace).last, let first = below.split(whereSeparator: \.isWhitespace).first else { continue }
            let a = NSRegularExpression.escapedPattern(for: bare(String(last))), b = NSRegularExpression.escapedPattern(for: bare(String(first)))
            guard let gap = result.range(of: "(?<!\\w)\(a)[.,;?!]* +(?=\(b)(?!\\w))", options: [.regularExpression, .caseInsensitive]) else { continue }
            result.replaceSubrange(gap, with: result[gap].trimmingCharacters(in: .whitespaces) + "\n")
        }
        return result
    }

    private static func reworded(_ newer: String, with other: String) async -> String {
        guard #available(macOS 26, *) else { return newer }
        let a = newer.split(whereSeparator: \.isWhitespace).map(String.init), b = other.split(whereSeparator: \.isWhitespace).map(String.init)
        let doubts = differences(a, b)
        // Two texts with little in common aren't two hearings of the same words.
        guard !doubts.isEmpty, doubts.reduce(0, { $0 + $1.newer.count }) * 2 <= max(a.count, 4) else { return newer }
        let deadline = Date().addingTimeInterval(AlborRambleOnDevice.patience), commas = other.contains(",")
        // All asked at once: side by side they take little longer than one.
        let better = await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, doubt) in doubts.enumerated() {
                // The sentence with the other's words in it, and a blank where they go.
                var fixed = a
                let place = put(Array(b[doubt.other]), into: &fixed, at: doubt.newer, commas: commas)
                let mark = String(fixed[place.upperBound - 1].reversed().prefix { ".,;?!".contains($0) }.reversed())
                let gap = (fixed[..<place.lowerBound] + ["____" + mark] + fixed[place.upperBound...]).joined(separator: " ")
                let old = trimmed(a[doubt.newer].joined(separator: " ")), new = trimmed(b[doubt.other].joined(separator: " "))
                group.addTask { (index, await fits(new, better: old, in: gap, until: deadline)) }
            }
            var yes: Set<Int> = []
            for await (index, fits) in group where fits { yes.insert(index) }
            return yes
        }
        // The same words again get the same answer: "40 cheers, actually 50 cheers".
        func pair(_ doubt: Doubt) -> String { (a[doubt.newer].map(trimmed) + ["|"] + b[doubt.other].map(trimmed)).joined(separator: " ").lowercased() }
        let believed = Set(better.map { pair(doubts[$0]) })
        var words = a
        // From the end, so the places before it stay right.
        for doubt in doubts.reversed() where believed.contains(pair(doubt)) {
            _ = put(Array(b[doubt.other]), into: &words, at: doubt.newer, commas: commas)
        }
        return words.joined(separator: " ")
    }

    // MARK: - What differs

    struct Doubt { let newer: Range<Int>, other: Range<Int> }

    /// Where the two really heard different words: not a filler one left out, nor a number written another way.
    static func differences(_ a: [String], _ b: [String]) -> [Doubt] {
        let x = a.map(bare), y = b.map(bare)
        var cost = [[Int]](repeating: Array(0...y.count), count: x.count + 1)
        for i in 0...x.count { cost[i][0] = i }
        for i in x.indices { for j in y.indices {
            cost[i + 1][j + 1] = min(cost[i][j + 1] + 1, cost[i + 1][j] + 1, cost[i][j] + (x[i] == y[j] ? 0 : 1))
        } }
        var found: [Doubt] = [], i = x.count, j = y.count, endA = i, endB = j
        func close() { if endA > i || endB > j { found.append(Doubt(newer: i..<endA, other: j..<endB)) } }
        while i > 0 || j > 0 {
            if i > 0, j > 0, x[i - 1] == y[j - 1], cost[i][j] == cost[i - 1][j - 1] {
                close(); i -= 1; j -= 1; endA = i; endB = j
            } else if i > 0, j > 0, cost[i][j] == cost[i - 1][j - 1] + 1 { i -= 1; j -= 1 }
            else if i > 0, cost[i][j] == cost[i - 1][j] + 1 { i -= 1 } else { j -= 1 }
        }
        close()
        return found.reversed().filter { real(Array(a[$0.newer]), Array(b[$0.other])) }
    }

    private static let fillers: Set<String> = ["um", "uh", "uhm", "erm", "er", "ah", "hmm", "mm"]
    private static let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]

    private static func bare(_ word: String) -> String {
        let w = word.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .punctuationCharacters)
        return numbers.firstIndex(of: w).map(String.init) ?? w
    }

    private static func real(_ a: [String], _ b: [String]) -> Bool {
        // A word only one of them heard: the newer one is right far more often.
        guard !a.isEmpty, !b.isEmpty else { return false }
        let x = a.map(bare), y = b.map(bare)
        if x.contains(where: fillers.contains) || x.joined() == y.joined() { return false }
        // Sounds the same, and the newer one is better at telling which it was: "2 lighter versions".
        let twins: [Set<String>] = [["2", "to", "too"], ["4", "for"], ["1", "won"], ["8", "ate"]]
        if x.count == 1, y.count == 1, twins.contains(where: { $0.contains(x[0]) && $0.contains(y[0]) }) { return false }
        // The same number: "5.2 kilometers" and "5 . 2 km". A price only one of them heard is a real difference.
        let one = a.joined(separator: " ").lowercased(), two = b.joined(separator: " ").lowercased()
        let digits = (one.filter(\.isNumber), two.filter(\.isNumber))
        func price(_ s: String) -> Bool { ["€", "$", "£", "euro", "dollar", "pound"].contains { s.contains($0) } }
        if !digits.0.isEmpty, digits.0 == digits.1 { return price(two) && !price(one) && x.count > 1 }
        return true
    }

    /// The other one's words, with the punctuation and capital the sentence had there.
    private static func put(_ new: [String], into words: inout [String], at place: Range<Int>, commas: Bool) -> Range<Int> {
        let paused = new.last?.last == ","
        var new = new.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;?!")) }
        let old = words[place]
        var mark = String(old.last!.reversed().prefix { ".,;?!".contains($0) }.reversed())
        // "The salad means, tomatoes" was "needs tomatoes": the other one does write commas, and wrote none here.
        if mark == ",", commas, !paused { mark = "" }
        new[new.count - 1] += mark
        if let first = new[0].first, first.isLowercase, old.first?.first?.isUppercase == true {
            if place.lowerBound == 0 { new[0] = first.uppercased() + new[0].dropFirst() }
            // "Find a quiet place. Or I can" was "place where I can": with the capital goes the full stop before it.
            else if words[place.lowerBound - 1].hasSuffix(".") { words[place.lowerBound - 1].removeLast() }
        }
        words.replaceSubrange(place, with: new)
        return place.lowerBound..<(place.lowerBound + new.count)
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;?! ")) }

    // MARK: - Which makes sense

    private static let instructions = """
        Fill in the blank in something a person said. Choose the option that makes the whole sentence sensible. \
        The two options sound alike; one was misheard.
        """

    @available(macOS 26, *)
    private static func fits(_ new: String, better old: String, in gap: String, until deadline: Date) async -> Bool {
        // The other way round only when it matters: the first answer is often no.
        guard await pick(gap, new, old, until: deadline) == "A" else { return false }
        return await pick(gap, old, new, until: deadline) == "B"
    }

    private static func pick(_ gap: String, _ a: String, _ b: String, until deadline: Date) async -> String? {
        await AlborRambleOnDevice.choose(from: ["A", "B"], prompt: "\(gap)\nA: \(a)\nB: \(b)\nAnswer:", instructions: instructions, until: deadline)
    }
}
