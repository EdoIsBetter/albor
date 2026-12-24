// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleSmallWords.swift
//  Albor
//
//  A small word you skipped is put back (24 Dec 2026): "What should I see first and what order?" gets its "in".
//  Apple's model on this Mac proposes; nothing is used but one or two words from a fixed list, added to a sentence that
//  is otherwise word for word yours, and only when the model also prefers it to your own version, asked both ways round.
//
//  The ordinary clean-up already puts most such words back (13 of 16 tried), so this runs only on the two kinds of sentence
//  it leaves alone: asking about every sentence made each one wait 0.6 seconds longer.

import Foundation
import NaturalLanguage

enum AlborRambleSmallWords {
    /// A word to put back, and the two it goes between.
    struct Missing: Sendable { let before: String, words: [String], after: String }

    private static let allowed: Set<String> = [
        "a", "an", "the", "in", "on", "at", "to", "of", "for", "with", "from", "by", "is", "are", "was", "were", "am", "be",
    ]
    /// "The museum opens Tuesday" and "see you next week" are fine as they are.
    private static let bareTimes: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "next", "last", "this", "today", "tomorrow", "tonight", "yesterday",
    ]

    static func find(in text: String) async -> [Missing] {
        // Only measured in English.
        guard NLLanguageRecognizer.dominantLanguage(for: text) == .english else { return [] }
        let deadline = Date().addingTimeInterval(AlborRambleOnDevice.patience)
        let sentences = text.split(separator: "\n").flatMap { AlborRambleRules.splitSentences(String($0)) }.filter(worthAsking)
        guard !sentences.isEmpty else { return [] }
        return await withTaskGroup(of: [Missing].self) { group in
            for sentence in sentences { group.addTask { await missing(from: sentence, until: deadline) } }
            return await group.reduce(into: []) { $0 += $1 }
        }
    }

    /// "... and what order?", and a sentence without a verb: "My phone in the car."
    private static func worthAsking(_ sentence: String) -> Bool {
        guard AlborRambleRules.wordCount(sentence) > 3 else { return false }
        if sentence.range(of: #"\b(?:and|or) (?:what|which|whose)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = sentence
        var verb = false
        tagger.enumerateTags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, _ in
            if tag == .verb { verb = true }
            return !verb
        }
        return !verb
    }

    /// The comma a pause left there goes: "share my notes, you".
    /// `text` with the words put back, wherever their two neighbours still stand side by side exactly once.
    static func put(_ found: [Missing], into text: String) -> String {
        var result = text
        for one in found {
            let gap = "(?<![\\w'’])(\(NSRegularExpression.escapedPattern(for: one.before)))(,? )(?=\(NSRegularExpression.escapedPattern(for: one.after))(?![\\w'’]))"
            guard let regex = try? NSRegularExpression(pattern: gap, options: .caseInsensitive) else { continue }
            let places = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
            guard places.count == 1, let range = Range(places[0].range(at: 2), in: result) else { continue }
            result.replaceSubrange(range, with: " " + one.words.joined(separator: " ") + " ")
        }
        return result
    }

    private static func missing(from sentence: String, until deadline: Date) async -> [Missing] {
        guard let whole = await AlborRambleOnDevice.write(prompt: "Sentence: \(sentence)\nAnswer:", instructions: """
            Someone dictated a sentence and may have skipped one small word, such as a, the, in, on, at, to, of, for, with, is or are. \
            Put the missing word back. Change nothing else. If no word is missing, write the same sentence again.

            Sentence: He is afraid spiders.
            Answer: He is afraid of spiders.

            Sentence: He drinks tea every morning.
            Answer: He drinks tea every morning.

            Sentence: The dog sleeping on the sofa.
            Answer: The dog is sleeping on the sofa.

            Sentence: Call me when you get home.
            Answer: Call me when you get home.
            """, until: deadline), let found = added(sentence, whole), !found.isEmpty else { return [] }
        let better = put(found, into: sentence)
        guard better != sentence else { return [] }
        async let one = prefers(better, to: sentence, last: true, until: deadline)
        async let two = prefers(better, to: sentence, last: false, until: deadline)
        let (first, second) = await (one, two)
        return first && second ? found : []
    }

    /// What `whole` adds to `sentence`; nil when it changes anything else, adds other words, or more than two.
    private static func added(_ sentence: String, _ whole: String) -> [Missing]? {
        let said = words(sentence), got = words(whole)
        var found: [Missing] = [], extra: [String] = [], i = 0
        for word in got {
            if i < said.count, word == said[i] {
                if !extra.isEmpty {
                    // Never in front of the sentence, where "The" or "Are" would turn a note into something else.
                    guard i > 0, !((extra == ["on"] || extra == ["is"]) && bareTimes.contains(word)) else { return nil }
                    found.append(Missing(before: said[i - 1], words: extra, after: word)); extra = []
                }
                i += 1
            } else if allowed.contains(word) { extra.append(word) } else { return nil }
        }
        return i == said.count && extra.isEmpty && found.reduce(0, { $0 + $1.words.count }) <= 2 ? found : nil
    }

    private static func prefers(_ better: String, to sentence: String, last: Bool, until deadline: Date) async -> Bool {
        await AlborRambleOnDevice.choose(from: ["A", "B"], prompt: "A: \(last ? sentence : better)\nB: \(last ? better : sentence)\nAnswer:", instructions: """
            You are an English teacher. Choose the sentence with better grammar.
            """, until: deadline) == (last ? "B" : "A")
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.map(String.init)
    }
}
