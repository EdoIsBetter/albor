// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRambleRules.swift
//  Albor
//
//  Ramble (16 Dec 2026): what a spoken thought becomes with no AI at all. It is the whole cleanup when no
//  agent or provider is connected, and what a slow or failed AI request falls back to. Pure text in, text
//  out, so it is tested apart from the microphone (scripts/albor/ramble-check).

import Foundation

/// Where the words are going, which decides how they are shaped.
enum AlborRambleSurface: String, Sendable {
    /// The address / search bar: one clean line.
    case search
    /// The notes: paragraphs, and lists when the speaker lists things.
    case notes
    /// Ask Albor: a clear, well-formed question or request.
    case ask
}

enum AlborRambleRules {
    static func clean(_ raw: String, surface: AlborRambleSurface) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        text = applySelfCorrections(text)
        text = removeFillers(text)
        text = removeStutters(text)
        text = applySpokenFormatting(text)
        text = tidySpacing(text)
        text = fixPronounI(text)
        text = lowerStrayCapitals(text)
        switch surface {
        case .search: text = oneLine(text)
        case .notes: text = paragraphs(text)
        case .ask: text = question(text)
        }
        return capitaliseSentences(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Steps

    /// "scratch that" drops what was just said: back to the sentence before.
    private static func applySelfCorrections(_ text: String) -> String {
        var result = text
        let marker = try! NSRegularExpression(pattern: #"[,.]?\s*\b(scratch that|never mind that|ignore that)\b[,.]?\s*"#, options: .caseInsensitive)
        while let match = marker.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)),
              let range = Range(match.range, in: result) {
            let before = String(result[..<range.lowerBound])
            let after = String(result[range.upperBound...])
            // Keep everything up to the last sentence end in `before`.
            let keep: String
            if let end = before.lastIndex(where: { ".!?".contains($0) }) {
                keep = String(before[...end]) + " "
            } else {
                keep = ""
            }
            result = keep + after
        }
        return result
    }

    private static func removeFillers(_ text: String) -> String {
        var result = text
        let patterns = [
            #"(?<![\w'])(?:um+|uh+|uhm+|erm|er|ah+|hmm+|mm+)(?![\w'])[,.]?"#,
            #",?\s*\byou know\b,?"#,
            #"(?<![\w'])(?:sort of|kind of) (?=like\b)"#,
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return result
    }

    /// "the the" -> "the", except the pairs English really has.
    private static func removeStutters(_ text: String) -> String {
        let keep: Set<String> = ["had", "that", "is", "do", "can", "very", "bye", "no", "so"]
        let regex = try! NSRegularExpression(pattern: #"\b([A-Za-z']+)([,]?\s+)\1\b"#, options: .caseInsensitive)
        var result = text
        var searchFrom = result.startIndex
        while searchFrom < result.endIndex,
              let match = regex.firstMatch(in: result, range: NSRange(searchFrom..., in: result)),
              let range = Range(match.range, in: result), let word = Range(match.range(at: 1), in: result) {
            if keep.contains(result[word].lowercased()) { searchFrom = range.upperBound; continue }
            result.replaceSubrange(range, with: String(result[word]))
            searchFrom = result.startIndex
        }
        return result
    }

    /// "new line" and "new paragraph" as the keys they name.
    private static func applySpokenFormatting(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: #"[,.]?\s*\bnew paragraph\b[,.]?\s*"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
        result = result.replacingOccurrences(of: #"[,.]?\s*\bnew line\b[,.]?\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        return result
    }

    private static func tidySpacing(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: #" ?\n ?"#, with: "\n", options: .regularExpression)
        result = result.replacingOccurrences(of: #" +([,.!?;:])"#, with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: #"([,;:])(?=[A-Za-z])"#, with: "$1 ", options: .regularExpression)
        result = result.replacingOccurrences(of: #",{2,}"#, with: ",", options: .regularExpression)
        // A comma left at the start of a sentence by a removed filler.
        result = result.replacingOccurrences(of: #"(^|[.!?]\s+|\n),\s*"#, with: "$1", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func fixPronounI(_ text: String) -> String {
        text.replacingOccurrences(of: #"\bi(?=\b|')"#, with: "I", options: .regularExpression)
    }

    private static func capitaliseSentences(_ text: String) -> String {
        var out = ""
        var capitalise = true
        for character in text {
            if capitalise, character.isLetter {
                out.append(contentsOf: character.uppercased())
                capitalise = false
            } else {
                out.append(character)
                if ".!?\n".contains(character) { capitalise = true } else if !character.isWhitespace && !"\"'(".contains(character) { capitalise = false }
            }
        }
        return out
    }

    // MARK: - Surfaces

    /// One line, no closing full stop: a search, not a sentence.
    private static func oneLine(_ text: String) -> String {
        var result = text.replacingOccurrences(of: #"\s*\n+\s*"#, with: " ", options: .regularExpression)
        while result.hasSuffix(".") { result.removeLast() }
        return result
    }

    /// Paragraphs: spoken ones kept; a long unbroken run split every few sentences; a closing full stop.
    private static func paragraphs(_ text: String) -> String {
        var result = text
        if !result.contains("\n"), wordCount(result) > 60 {
            let sentences = splitSentences(result)
            var paragraphs: [String] = []
            var current: [String] = []
            for sentence in sentences {
                current.append(sentence)
                if current.count == 3 { paragraphs.append(current.joined(separator: " ")); current = [] }
            }
            if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
            result = paragraphs.joined(separator: "\n\n")
        }
        if let last = result.last, last.isLetter || last.isNumber { result += "." }
        return result
    }

    private static let questionOpeners: Set<String> = [
        "who", "whom", "whose", "what", "when", "where", "why", "which", "how", "can", "could", "should", "would",
        "will", "is", "are", "am", "do", "does", "did", "have", "has", "was", "were", "may", "might",
    ]

    /// A question ends in a question mark; anything else in a full stop.
    private static func question(_ text: String) -> String {
        var result = text.replacingOccurrences(of: #"\s*\n+\s*"#, with: " ", options: .regularExpression)
        guard let last = result.last, !".!?".contains(last) else { return result }
        // The last sentence decides: a question said earlier doesn't make this one a question.
        // "what's", "how's", "where's": the word before the apostrophe.
        let first = (splitSentences(result).last ?? result).split(separator: " ").first.map { $0.lowercased().split(separator: "'").first.map(String.init)?.trimmingCharacters(in: .punctuationCharacters) ?? "" } ?? ""
        result += questionOpeners.contains(first) ? "?" : "."
        return result
    }

    // MARK: - Joining

    /// Words that are never names, so a capital on one in mid-sentence only means the recogniser began again there.
    /// Left out: "I", and "will", "may" and "mark", which can be names. Any other word keeps its capital here;
    /// the model, which reads the whole sentence, settles those.
    private static let neverNames: Set<String> = [
        "a", "about", "after", "all", "also", "although", "an", "and", "any", "are", "as", "at", "because", "been", "before",
        "being", "but", "by", "can", "could", "did", "do", "does", "for", "from", "had", "has", "have", "he", "her", "here",
        "his", "how", "if", "in", "into", "is", "it", "it's", "its", "just", "like", "maybe", "more", "my", "no", "not", "of",
        "on", "or", "our", "she", "should", "since", "so", "some", "than", "that", "that's", "the", "their", "them", "then",
        "there", "these", "they", "this", "those", "though", "to", "until", "was", "we", "were", "what", "when", "where",
        "which", "while", "who", "why", "with", "without", "would", "you", "your",
    ]

    /// The same capitals inside one stretch: "you could Then name" -> "you could then name".
    private static func lowerStrayCapitals(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"(?<=[\p{L}\p{N},;] )\p{Lu}[\p{L}'’]*"#)
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let word = result[range].lowercased().replacingOccurrences(of: "’", with: "'")
            if neverNames.contains(word), result[range].dropFirst().allSatisfy({ !$0.isUppercase }), result[range].count > 1 {
                result.replaceSubrange(range, with: result[range].lowercased())
            }
        }
        return result
    }

    /// `next` as it reads after `before`: a stray capital goes when the sentence is still running.
    static func continuing(_ before: String, with next: String) -> String {
        guard let last = before.last(where: { $0 != " " && $0 != "\t" }), !".!?\n:".contains(last),
              let first = next.first, first.isUppercase else { return next }
        let word = next.prefix { $0.isLetter || $0 == "'" || $0 == "’" }.lowercased().replacingOccurrences(of: "’", with: "'")
        guard neverNames.contains(word) else { return next }
        return first.lowercased() + next.dropFirst()
    }

    /// Spoken words as they go in at a cursor, between what is already before and after it.
    static func fitted(_ spoken: String, after before: String, before after: String = "") -> String {
        var text = continuing(before, with: spoken)
        if let last = before.last, !last.isWhitespace, !"([{\"'“‘/".contains(last),
           let first = text.first, !",.!?;:)".contains(first), !first.isWhitespace { text = " " + text }
        if let next = after.first, next.isLetter || next.isNumber, text.last?.isWhitespace == false { text += " " }
        return text
    }

    static func wordCount(_ text: String) -> Int { text.split { $0.isWhitespace }.count }

    private static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".!?".contains(character) { sentences.append(current.trimmingCharacters(in: .whitespaces)); current = "" }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { sentences.append(rest) }
        return sentences
    }
}


/// What has been heard across a whole press: the recogniser can end one utterance and begin the next after a
/// pause, starting its transcript over; this keeps what came before instead of replacing it.
struct AlborRambleTranscript {
    private(set) var committed = ""
    private(set) var current = ""

    /// Everything so far.
    var text: String { Self.join(committed, current) }

    /// A new partial result. When it is not the continuation of the last one (the recogniser began a new
    /// utterance), the last one is kept first.
    mutating func update(_ new: String) {
        if Self.startsAnew(old: current, new: new) { commitCurrent() }
        current = new
    }

    /// The utterance is over (a final result, or the recogniser restarted): keep it.
    mutating func commitCurrent() {
        committed = Self.join(committed, current)
        current = ""
    }

    /// A transcript only grows or has its tail revised, so a shorter one that does not share its start with the
    /// last is a new utterance. Short ones are never judged: "two" becoming "to" is a revision.
    static func startsAnew(old: String, new: String) -> Bool {
        let before = words(old), after = words(new)
        guard before.count >= 3, after.count < before.count else { return false }
        var shared = 0
        for (a, b) in zip(before, after) where a == b { shared += 1 }
        // Only a run from the start counts.
        var run = 0
        for (a, b) in zip(before, after) { if a == b { run += 1 } else { break } }
        _ = shared
        return run < min(2, after.count)
    }

    private static func words(_ text: String) -> [String] {
        text.split { $0.isWhitespace }.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
    }

    private static func join(_ a: String, _ b: String) -> String {
        let a = a.trimmingCharacters(in: .whitespaces), b = b.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + AlborRambleRules.continuing(a, with: b)
    }
}
