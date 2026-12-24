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
        text = removeFalseStarts(text)
        text = joinBrokenSentences(text)
        text = applySpokenFormatting(text)
        text = tidySpacing(text)
        text = fixPronounI(text)
        // "at 7.30 tonight" is a time, "priced at 4.50" and "at 5.25 percent" are not.
        text = text.replacingOccurrences(
            of: #"(?<!priced )(?<!sold )(?<!valued )(?<!rate )(?<!stands )\b((?:at|by|until) (?:[01]?\d|2[0-3]))\.([0-5]\d)(?=,? (?:tonight|today|tomorrow|on|in the|sharp|[ap]\.?m\b|every))"#, with: "$1:$2", options: [.regularExpression, .caseInsensitive])
        text = lowerStrayCapitals(text)
        switch surface {
        case .search: text = oneLine(text)
        case .notes: text = paragraphs(text)
        case .ask: text = question(text)
        }
        return capitaliseSentences(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Steps

    /// "Mark, no wait, to Julia": what the speaker took back goes, and what replaced it stays. Handled when it is
    /// clear what replaces what: the new words begin with a word already said ("to Mark ... to Julia"), or are of the
    /// same kind (a number, a day, a month). Anything less clear is left for the model.
    private static func applySelfCorrections(_ text: String) -> String {
        // Said only to take something back, wherever they stand.
        let plain = #"scratch that|strike that|never mind that|ignore that|delete that"#
        // Ordinary words too, so these need a pause (a comma or full stop) before them.
        let paused = #"actually,? no|no,? actually|actually|i mean|sorry|or rather|make that|no"#
        let marker = try! NSRegularExpression(
            pattern: #"(?:[,.;?!]?\s*\b(\#(plain))\b|[,.;?!]?\s*\b(no,? wait|wait,? no)\b|[,.;?!]?\s*\b(\#(paused))\b)([,.]?)\s*"#, options: .caseInsensitive)
        // "No wait" is often heard as "no weight".
        var result = text.replacingOccurrences(of: #"([,.] no) weight(?=[,.])"#, with: "$1 wait", options: [.regularExpression, .caseInsensitive])
        var from = result.startIndex
        while from < result.endIndex, let match = marker.firstMatch(in: result, range: NSRange(from..., in: result)),
              let range = Range(match.range, in: result) {
            let before = String(result[..<range.lowerBound]), after = String(result[range.upperBound...])
            let takesBack = match.range(at: 1).location != NSNotFound
            // A bare "no" or "sorry" only counts when it is set off on both sides.
            let word = Range(match.range(at: 3), in: result).map { result[$0].lowercased() } ?? ""
            let setOff = match.range(at: 4).length > 0 || !["no", "sorry"].contains(word)
            // With no pause heard, only between two of a kind: "at 2 actually 3".
            let pausedBefore = result[range].first.map { ",.;?!".contains($0) } ?? false
            let alike = spokenWords(before).last.flatMap { kind($0.word) }
            let counts = takesBack || match.range(at: 2).location != NSNotFound || (pausedBefore && setOff)
                || (alike != nil && alike == spokenWords(after).first.flatMap { kind($0.word) })
            // "Is it black? No, white" is an answer, not a correction.
            let answers = word == "no" && result[range].first == "?"
            let stopped = result[range].first.map { ".?!".contains($0) } ?? false
            if counts, !answers, let fixed = replaced(before, by: after, certain: takesBack, newSentence: stopped) {
                result = fixed
                from = result.startIndex
            } else {
                from = range.upperBound
            }
        }
        return result
    }

    private static let prepositions: Set<String> = ["at", "on", "in", "to", "for", "from", "by", "with", "until", "before", "after", "about", "around"]
    private static let places: Set<String> = ["near", "next", "under", "behind", "beside", "above", "below", "inside", "outside", "opposite", "between", "across", "over", "into", "onto"]
    private static let subjects: Set<String> = ["i", "i'm", "i'll", "you", "he", "she", "it", "it's", "we", "they", "there", "that's"]
    private static let weakAnchors: Set<String> = [
        "the", "a", "an", "i", "it", "it's", "he", "she", "we", "you", "they", "and", "but", "or", "so", "is", "was", "that", "this", "my", "not", "no",
    ]

    private enum Kind { case number, day, month, color }

    private static func kind(_ word: String) -> Kind? {
        if word.first?.isNumber == true || "€$£".contains(word.first ?? " ") { return .number }
        let numbers: Set<String> = [
            "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen",
            "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "noon", "midnight",
        ]
        let days: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "tonight"]
        let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        let colors: Set<String> = [
            "red", "orange", "yellow", "green", "blue", "purple", "violet", "pink", "brown", "black", "white", "gray", "grey", "beige", "silver", "gold", "turquoise",
        ]
        return numbers.contains(word) ? .number : days.contains(word) ? .day : months.contains(word) ? .month : colors.contains(word) ? .color : nil
    }

    private static func spokenWords(_ text: String) -> [(word: String, range: Range<String.Index>)] {
        text.split { $0.isWhitespace }.map { ($0.lowercased().trimmingCharacters(in: .punctuationCharacters), $0.startIndex..<$0.endIndex) }
    }

    /// `before` with its taken-back end replaced by `after`; nil when it isn't clear what goes. `certain`: the
    /// speaker said outright that something goes, so if nothing better is found the whole sentence does.
    private static func replaced(_ before: String, by after: String, certain: Bool, newSentence: Bool) -> String? {
        let old = spokenWords(before), new = spokenWords(after)
        // Where the sentence being corrected starts, and the one before it when only a word or two was begun.
        let ends = old.indices.filter { ".!?".contains(before[old[$0].range].last ?? " ") && $0 < old.count - 1 }
        var start = (ends.last ?? -1) + 1
        if old.count - start <= 2, ends.count >= 1 { start = (ends.dropLast().last ?? -1) + 1 }
        guard !old.isEmpty else { return certain ? after : nil }
        // "two pizzas and a salad, scratch that, three pizzas": the same thing in another number, however far back.
        if certain, new.count > 1, kind(new[0].word) == .number, let at = old.indices.dropLast().last(where: {
            $0 >= start && Self.kind(old[$0].word) == .number && old[$0 + 1].word == new[1].word
        }) { return String(before[..<old[at].range.lowerBound]) + after }
        guard let first = new.first else { return certain ? String(before[..<old[start].range.lowerBound]) : nil }

        // "The dress is red. Actually, blue is nicer": with a verb of its own it is a sentence, not a replacement.
        let verbs: Set<String> = ["is", "are", "was", "were", "has", "have", "had", "can", "will", "would", "looks", "seems", "sounds", "works", "does", "did"]
        let clause = new.prefix((new.firstIndex { ".!?".contains(after[$0.range].last ?? " ") } ?? new.count - 1) + 1)
        let ownSentence = newSentence && !certain && clause.contains { verbs.contains($0.word) }

        var cut: Int?
        // The new words start with one already said.
        if let at = old[start...].lastIndex(where: { $0.word == first.word }) {
            let near = old.count - at <= 4
            // "I was in Rome. Actually, in the end I liked it" goes on to say something of its own.
            let joiners: Set<String> = ["because", "when", "if", "so", "and", "but", "since", "that"]
            let lead = clause.prefix(5).prefix { !joiners.contains($0.word) }
            let goesOn = newSentence && lead.contains { subjects.contains($0.word) }
            if certain || (prepositions.contains(first.word) ? near && !goesOn : !weakAnchors.contains(first.word)) { cut = at }
        }
        // "ask Marco to send the file, sorry, Julia to send the file": the end said again after the new word or two.
        if cut == nil, !ownSentence || new.count > 3 {
            search: for lead in 1...3 where new.count >= lead + 2 {
                for at in old[start...].indices.dropLast() where at - lead >= start {
                    let end = old[at...].map(\.word)
                    if end.count >= 2, new[lead...].prefix(end.count).map(\.word) == end { cut = at - lead; break search }
                }
            }
        }
        // "on Via Roma, I mean near the station": one place or time for another. Not a new thought with a verb of its own.
        if cut == nil, clause.count <= 6, clause.count > 1, places.contains(first.word) || prepositions.contains(first.word),
           !clause.contains(where: { verbs.contains($0.word) || subjects.contains($0.word) }),
           let at = old[start...].suffix(5).lastIndex(where: { places.contains($0.word) || prepositions.contains($0.word) }), at > start, at < old.count - 1 {
            func timed(_ words: some Sequence<String>) -> Bool { words.contains { kind($0) == .number || kind($0) == .day || kind($0) == .month } }
            if timed(old[at...].map(\.word)) == timed(clause.map(\.word)) {
                // "next to the bank", "in front of the shop": all of it.
                cut = at > start + 1 && old[at].word == "of" ? at - 2 : at > start && ["next", "close", "opposite", "across", "out"].contains(old[at - 1].word) ? at - 1 : at
            }
        }
        // "check the train, no wait, the coach to Bristol": one thing for another, both named the same way.
        let articles: Set<String> = ["the", "a", "an", "my", "your", "his", "her", "our", "their"]
        if cut == nil, clause.count > 1, clause.count <= 6, articles.contains(first.word), !clause.contains(where: { verbs.contains($0.word) || subjects.contains($0.word) }),
           let at = old[start...].suffix(3).firstIndex(where: { articles.contains($0.word) }), at > start, at < old.count - 1,
           !old[at...].contains(where: { verbs.contains($0.word) }) { cut = at }
        // Or are the same kind of thing, said a moment ago.
        if cut == nil, !ownSentence {
            let shades: Set<String> = ["light", "dark", "bright", "pale", "deep"]
            let lead = prepositions.contains(first.word) && new.count > 1 ? 1 : 0
            // "gray, no, dark blue": the shade goes with its color, on either side.
            let shade = shades.contains(new[lead].word) && lead + 1 < new.count ? 1 : 0
            if let kind = kind(new[lead + shade].word), shade == 0 || kind == .color,
               var at = old[start...].suffix(4).lastIndex(where: { Self.kind($0.word) == kind }) {
                if kind == .color, at > start, shades.contains(old[at - 1].word) { at -= 1 }
                cut = lead == 1 && at > start && prepositions.contains(old[at - 1].word) ? at - 1 : at
            }
        }
        // Or two names: "a map of Spain, I mean Portugal", "to Vienna. I mean, Prague for Thursday". A capital only tells
        // a name in mid-sentence.
        if cut == nil, !ownSentence, let last = old.indices.last, last > start,
           new.count == 1 || ",.!?".contains(after[first.range].last ?? " ") || prepositions.contains(new[1].word),
           before[old[last].range].first?.isUppercase == true, after[first.range].first?.isUppercase == true,
           !neverNames.contains(first.word), first.word != "i" {
            cut = last
        }
        if cut == nil, certain {
            // A few words stand for as many: "bananas and coffee, scratch that, tea".
            let said = new.firstIndex { ".!?".contains(after[$0.range].last ?? " ") }.map { $0 + 1 } ?? new.count
            cut = said <= 3 && old.count - start > said ? old.count - said : start
        }
        guard let cut else { return nil }

        let kept = String(before[..<old[cut].range.lowerBound])
        var next = after
        // The new words take the old ones' capital.
        if let a = before[old[cut].range].first, let b = next.first, a.isLetter, b.isLetter, old[cut].word == first.word {
            next = (a.isUppercase ? b.uppercased() : b.lowercased()) + next.dropFirst()
        }
        // "at three, on Friday": the comma belonged to the correction.
        let pause = new.prefix(3).firstIndex { after[$0.range].last == "," }
        if let pause, pause + 1 < new.count, prepositions.contains(new[pause + 1].word) {
            next.remove(at: next.index(next.startIndex, offsetBy: after.distance(from: after.startIndex, to: new[pause].range.upperBound) - 1))
        }
        return kept + next
    }

    private static func removeFillers(_ text: String) -> String {
        var result = text
        // "I was, um, thinking": both commas belonged to the filler, except after an opener ("Well, uh, I guess so").
        result = result.replacingOccurrences(
            of: #"(?<!^well)(?<!^so)(?<!^oh)(?<!^yes)(?<!^no)(?<!^okay)(?<=[\p{L}\p{N}]),\s*(?:um+|uh+|uhm+|erm|er|ah+|hmm+|mm+),\s*"#,
            with: " ", options: [.regularExpression, .caseInsensitive])
        // Only where they are clearly filler (24 Dec 2026): "What do you know?" came out as "What do?", "a 5 mm screw" as
        // "a 5 screw" and "to the ER" as "to the".
        let patterns = [
            #"(?<![\w'])(?:um+|uh+|uhm+|erm|(?-i:[Ee]r)|hmm+|(?<!\d)(?<!\d\s)(?:ah+|mm+))(?![\w'])[,.]?"#,
            // "It was, you know, late", "It was late, you know." but not "What do, you know?"
            #"(?<!\bdo)(?<!\bdid)(?<!n['’]t),\s*you know(?:,|(?=\s*(?:[.!?]|$)))"#,
            // "You know, I think", "And you know, I think" but not "Just so you know, I left"
            #"(?:(?<=^)|(?<=[.!?\n]\s)|(?<=\b(?:and|but|well|because)\s)|(?<=\bso\s)(?<!\bjust so\s))you know,"#,
            // "It was you know really late", "I want to you know fix it"
            #"(?<=\b(?:was|were|i'm|we're|they're|it's|to|a|really|very)\s)you know(?=\s+(?!who\b|what\b|how\b|that\b)\w)"#,
            #"(?<!\b(?:what|which|that|this|these|those|the|a|some|any|every|same)\s)(?<![\w'])(?:sort of|kind of) (?=like\b)"#,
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

    /// "How do I, how do I remove" -> "How do I remove": a few words begun again. Across a pause only when the
    /// first try was no sentence at all ("So, the car. The car needs tires", not "I like the car. The car is quiet").
    private static func removeFalseStarts(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"\b((?!and\b)[\p{L}']+(?: [\p{L}']+){1,3})([,.…]*)\s+(?=\1\b)"#, options: .caseInsensitive)
        var result = text
        var from = result.startIndex
        while from < result.endIndex, let match = regex.firstMatch(in: result, range: NSRange(from..., in: result)),
              let range = Range(match.range, in: result), let mark = Range(match.range(at: 2), in: result) {
            let sentence = result[..<mark.lowerBound].split(whereSeparator: { ".!?\n".contains($0) }).last.map { wordCount(String($0)) } ?? 0
            if !result[mark].isEmpty, sentence > wordCount(String(result[range.lowerBound..<mark.lowerBound])) + 1 { from = range.upperBound; continue }
            // The second try stays, with the first one's capital.
            let capital = result[range.lowerBound]
            result.removeSubrange(range)
            result.replaceSubrange(range.lowerBound...range.lowerBound, with: capital.isUppercase ? result[range.lowerBound].uppercased() : result[range.lowerBound].lowercased())
            from = result.startIndex
        }
        return result
    }

    /// A pause ends a sentence for the recogniser. Joined again when the first part can't end there ("five names
    /// for. A small bakery") or the second is only a few words that lean on it ("about solar panels. In three sentences").
    private static func joinBrokenSentences(_ text: String) -> String {
        let cannotEnd: Set<String> = ["a", "an", "the", "of", "for", "with", "from", "and", "but", "or", "because", "if", "whether", "that", "my", "your", "our", "their", "into", "than", "about"]
        let leans: Set<String> = ["in", "on", "at", "to", "for", "from", "with", "without", "by", "since", "until", "before", "after", "during", "into", "of", "than"]
        var parts = splitSentences(text.replacingOccurrences(of: "...", with: ".").replacingOccurrences(of: "…", with: "."))
        guard parts.count > 1, !text.contains("\n") else { return text }
        var i = 1
        while i < parts.count {
            let before = parts[i - 1], next = parts[i], words = spokenWords(next).map(\.word)
            let open = cannotEnd.contains(spokenWords(before).last?.word ?? "")
            if before.last == "." || (open && before.last == "?"), let first = words.first, open || (leans.contains(first) && words.count <= 4) {
                let lower = neverNames.contains(first) || leans.contains(first)
                parts[i - 1] = before.dropLast() + " " + (lower ? next.prefix(1).lowercased() + next.dropFirst() : next)
                parts.remove(at: i)
            } else { i += 1 }
        }
        return parts.joined(separator: " ")
    }

    /// "new line" and "new paragraph" as the keys they name.
    private static func applySpokenFormatting(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: #"[,.]?\s*\bnew paragraph\b[,.]?\s*"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
        result = result.replacingOccurrences(of: #"[,.]?\s*\bnew line\b[,.]?\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        // A greeting on its own line keeps its comma.
        result = result.replacingOccurrences(of: #"(?m)^((?:dear|hi|hello|hey|beste|hoi|caro|cara|ciao)(?: [\p{L}.'’-]+){1,3})(?=\n)"#, with: "$1,", options: [.regularExpression, .caseInsensitive])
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
        var capitalise = true, ended = false
        for character in text {
            defer { if !character.isWhitespace { ended = ".!?".contains(character) || (ended && "\"'”’)".contains(character)) } }
            if capitalise, character.isLetter {
                out.append(contentsOf: character.uppercased())
                capitalise = false
            } else {
                out.append(character)
                // Not after the point in "p.m.".
                if character == "\n" || (character.isWhitespace && ended) { capitalise = true } else if !character.isWhitespace && !"\"'(".contains(character) { capitalise = false }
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
        // A correction can take the question mark with it.
        let whole = spokenWords(result).map(\.word)
        if result.last == ".", splitSentences(result).count == 1, let opener = whole.first, whole.count > 2,
           ["how", "why", "where", "who", "what", "can", "could", "should", "would", "is", "are", "do", "does", "did"].contains(opener),
           !["a", "an"].contains(whole[1]) {
            return result.dropLast() + "?"
        }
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

    /// Not at the point in "5.2", nor after the "p.m." in "3 p.m. on Friday".
    static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        for index in text.indices {
            current.append(text[index])
            guard ".!?".contains(text[index]) else { continue }
            let rest = text[text.index(after: index)...]
            if let next = rest.first {
                guard next.isWhitespace, rest.first(where: { !$0.isWhitespace })?.isLowercase != true else { continue }
            }
            sentences.append(current.trimmingCharacters(in: .whitespaces)); current = ""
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
