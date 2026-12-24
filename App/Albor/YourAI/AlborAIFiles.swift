// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAIFiles.swift
//  Albor
//
//  Attached files for Albor AI: their text, or why it can't take them. All of one message's files must fit
//  where a page would, and a file is never cut to fit.
//

import Foundation

enum AlborAIFiles {
    struct File {
        let name: String
        /// The real path, which the chat remembers for later messages.
        let path: String
        let text: String
    }

    enum Read {
        case files([File])
        case refused(String)
    }

    static let privateWindow = "Files can't be attached in a private window."

    /// A file bigger than this is not opened at all.
    private static let mostBytes = 10 * 1024 * 1024
    /// `extract` reads this much of a text or HTML file and no more.
    private static let wholeBytes = 2 << 20
    private static let readWhole: Set<String> = ["pdf", "rtf", "docx", "doc", "odt"]

    private static var mostTokens: Int { AppleIntelligenceProvider.pageTokens }

    private static var words: String {
        ((mostTokens * 2 / 3 + 50) / 100 * 100).formatted(.number.locale(Locale(identifier: "en_US")))
    }

    private static func tooLong(_ name: String) -> String {
        "\(name) is too long for Albor AI. It can read about \(words) words at a time. Pick Claude or ChatGPT for longer files."
    }

    private static var tooLongTogether: String {
        "These files are too long together for Albor AI. It can read about \(words) words at a time. Attach fewer, or pick Claude or ChatGPT."
    }

    /// One message's files. `names` gives a tab's text its tab's title (by the file's path).
    static func read(_ urls: [URL], names: [String: String] = [:]) -> Read {
        var files: [File] = []
        for url in urls {
            if let why = AlborFileTools.refuse(url) { return .refused(why) }
            let name = names[url.path] ?? url.lastPathComponent
            let path = AlborFileTools.real(url)
            let real = URL(fileURLWithPath: path)
            let ending = real.pathExtension.lowercased()
            if AlborFileTools.pictureEndings.contains(ending) {
                return .refused("Albor AI can't read pictures. Pick Claude or ChatGPT for that.")
            }
            let bytes = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            guard bytes <= mostBytes else { return .refused(tooLong(name)) }
            // Twice what could fit (4 characters a token at most), so a longer file is seen to be longer.
            guard let text = AlborFileTools.extract(real, limit: mostTokens * 8), !text.isEmpty else {
                return .refused("Albor AI can't read \(name). It reads text files and PDFs that have text in them.")
            }
            if AppleIntelligenceProvider.estimatedTokens(text) > mostTokens || (bytes > wholeBytes && !readWhole.contains(ending)) {
                return .refused(tooLong(name))
            }
            files.append(File(name: name, path: path, text: text))
        }
        if files.reduce(0, { $0 + AppleIntelligenceProvider.estimatedTokens($1.text) }) > mostTokens {
            return .refused(tooLongTogether)
        }
        return .files(files)
    }

    /// Why one more file can't join the ones already in the field, or nil. One of those that can't be read
    /// itself (attached while another AI was picked) is left to the refusal at sending.
    static func refusal(adding url: URL, to there: [URL], tabs: Int = 0) -> String? {
        guard !there.contains(url) else { return nil }
        let added: [File]
        switch read([url]) {
        case .refused(let why): return why
        case .files(let files): added = files
        }
        return tokens(added) + tokens(of: there) + tabs > mostTokens ? tooLongTogether : nil
    }

    /// Why a tab's text of this size can't join what is in the field, or nil.
    static func refusal(tab size: Int, named name: String, to there: [URL], tabs: Int) -> String? {
        if size > mostTokens { return tooLong(name) }
        return size + tokens(of: there) + tabs > mostTokens ? tooLongTogether : nil
    }

    private static func tokens(_ files: [File]) -> Int {
        files.reduce(0, { $0 + AppleIntelligenceProvider.estimatedTokens($1.text) })
    }

    private static func tokens(of urls: [URL]) -> Int {
        urls.reduce(0) { sum, url in
            if case .files(let files) = read([url]) { return sum + tokens(files) }
            return sum
        }
    }
}
