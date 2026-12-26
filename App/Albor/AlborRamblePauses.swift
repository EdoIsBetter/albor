// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRamblePauses.swift
//  Albor
//
//  A pause makes the speech model end the sentence (24 Dec 2026): "What should I cook? When I only have rice." So
//  every full stop inside what was said is a guess, and Apple's model on this Mac judges each one by itself, on just the
//  two sentences round it. A small model edits short pieces more reliably than a whole text (DRES, arXiv 2509.20321).

import Foundation
import NaturalLanguage

enum AlborRamblePauses {
    /// `text` with the sentences a pause cut in two made whole. Unchanged where there is no clear answer in time.
    static func joined(_ text: String) async -> String {
        let parts = AlborRambleRules.splitSentences(text)
        guard parts.count > 1, !text.contains("\n"), isEnglish(text) else { return text }
        let deadline = Date().addingTimeInterval(AlborRambleOnDevice.patience)
        let together = await withTaskGroup(of: (Int, Bool).self) { group in
            for i in 1..<parts.count where worthAsking(parts[i - 1], parts[i]) {
                group.addTask { (i, await belongTogether(parts[i - 1], parts[i], until: deadline)) }
            }
            var yes: Set<Int> = []
            for await (i, together) in group where together { yes.insert(i) }
            return yes
        }
        var result = [parts[0]]
        for i in 1..<parts.count {
            if together.contains(i) { result[result.count - 1] = join(result[result.count - 1], parts[i]) } else { result.append(parts[i]) }
        }
        return result.joined(separator: " ")
    }

    // MARK: - Judging

    private static let linking: Set<String> = ["so", "but", "and"]
    private static let subjects: Set<String> = ["i", "i'm", "i'll", "you", "he", "she", "it", "it's", "we", "they", "there", "this", "that's"]
    private static let conditions: Set<String> = ["if", "when", "because", "while", "after", "before", "since", "although", "unless", "once"]

    /// Two long sentences where the second starts like one of its own are left alone, so a long text stays quick.
    private static func worthAsking(_ a: String, _ b: String) -> Bool {
        AlborRambleRules.wordCount(a) < 8 || AlborRambleRules.wordCount(b) < 8 || !subjects.union(["the", "a", "my", "our"]).contains(words(b).first ?? "")
    }

    private static func belongTogether(_ a: String, _ b: String, until deadline: Date) async -> Bool {
        let next = words(b)
        if a.last == ".", let first = next.first, linking.contains(first), b.prefix(while: { !$0.isWhitespace }).last != "," { return true }
        // "Where are the kids?" is a question of its own.
        if asksByItself(next), !conditions.contains(words(a).first ?? "") { return false }

        let whole = join(a, b), apart = a + " " + b
        async let one = choose(whole, apart, until: deadline)
        async let two = choose(apart, whole, until: deadline)
        let (first, second) = await (one, two)
        // Asked both ways round, because it leans to one side.
        switch (first == "A" ? 1 : 0) + (second == "B" ? 1 : 0) {
        case 2: return true
        case 1:
            // Only now, since it answers them one after another.
            guard await isFragment(b, until: deadline) else { return false }
            if next.count <= 4, !subjects.contains(next.first ?? "") { return true }
            return await isFragment(a, until: deadline)
        default: return false
        }
    }

    private static func asksByItself(_ words: [String]) -> Bool {
        let asking: Set<String> = ["who", "what", "when", "where", "why", "which", "how"]
        let verbs: Set<String> = ["is", "are", "was", "were", "do", "does", "did", "can", "could", "will", "would", "should", "has", "have"]
        return words.count > 2 && asking.contains(words[0]) && verbs.contains(words[1])
    }

    private static func choose(_ a: String, _ b: String, until deadline: Date) async -> String? {
        await AlborRambleOnDevice.choose(from: ["A", "B"], prompt: "A: \(a)\nB: \(b)\nAnswer:", instructions: """
            Someone dictated text and paused for a moment. Choose the version that is written correctly. \
            A pause can wrongly cut one sentence in two.
            """, until: deadline)
    }

    private static func isFragment(_ text: String, until deadline: Date) async -> Bool {
        await AlborRambleOnDevice.choose(from: ["complete", "fragment"], prompt: "Text: \(text)\nAnswer:", instructions: """
            Say whether the text is a complete sentence that can stand alone, or only a fragment of a longer sentence.

            Text: Because the road was closed.
            Answer: fragment

            Text: The road was closed.
            Answer: complete

            Text: In the kitchen.
            Answer: fragment

            Text: In the evening we played cards.
            Answer: complete

            Text: Open the window.
            Answer: complete

            Text: Tell me how.
            Answer: fragment
            """, until: deadline) == "fragment"
    }

    // MARK: - Joining

    /// The two as one sentence. A question stays one, whichever half had the mark.
    private static func join(_ a: String, _ b: String) -> String {
        var next = isName(b) ? b : b.prefix(1).lowercased() + b.dropFirst()
        if a.last == "?", next.last == "." { next = next.dropLast() + "?" }
        let start = words(b)
        let comma = ["so", "but"].contains(start.first ?? "") || (start.first == "and" && start.count > 2 && subjects.contains(start[1]))
            || (conditions.contains(words(a).first ?? "") && !a.contains(","))
        return a.dropLast() + (comma ? ", " : " ") + next
    }

    private static func isName(_ text: String) -> Bool {
        guard let first = text.split(whereSeparator: \.isWhitespace).first else { return false }
        if first == "I" || first.hasPrefix("I'") || first.hasPrefix("I’") || first.dropFirst().contains(where: \.isUppercase) { return true }
        let days: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        if days.contains(first.lowercased().trimmingCharacters(in: .punctuationCharacters)) { return true }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        let tag = tagger.tag(at: text.startIndex, unit: .word, scheme: .nameType).0
        return tag == .personalName || tag == .placeName || tag == .organizationName
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
    }

    /// Only measured in English.
    private static func isEnglish(_ text: String) -> Bool { NLLanguageRecognizer.dominantLanguage(for: text) == .english }
}
