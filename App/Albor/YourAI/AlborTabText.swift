// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTabText.swift
//  Albor
//
//  A tab picked in the AI panel's + menu: its page's text, or why it can't be read, and the text file
//  that goes with the message as an attached file does. Page text is data, never instructions: it reaches
//  Albor AI inside the files' untrusted tag, and Claude and ChatGPT through files_read.
//

import Foundation
import NookWeb
import WebKit

@MainActor
enum AlborTabText {
    private static let most = 200_000

    enum Read {
        case text(String)
        case refused(String)
    }

    /// Settings > AI: whether a page's address and title may go with its text.
    static var sendsPageInfo: Bool { UserDefaults.standard.object(forKey: AlborAIAccess.sendPageInfoKey) as? Bool ?? true }

    /// The page as it is now: its title and address (unless Settings keeps them back), then its text.
    static func read(_ id: UUID, title: String, tabs: TabsController, isPrivate: Bool) async -> Read {
        let cannot = Read.refused("Albor can't read \(title).")
        guard !isPrivate, tabs.item(id) != nil else { return cannot }
        // Never creates a view: a tab not loaded stays so.
        guard let session = tabs.session(for: id), let view = session.webView else {
            return .refused("\(title) isn't loaded. Open that tab once, then add it.")
        }
        // Only a website, and not the error, blocked or warning page over one.
        guard let url = view.url, url.scheme == "http" || url.scheme == "https",
              session.loadError == nil, session.blockedURL == nil, !session.isShowingWarning else { return cannot }
        // As for pictures: nothing from a page with a filled-in password or card field, or one that can't be asked.
        let secret = try? await view.evaluateJavaScript(AlborMoreTools.secretScript)
        guard let secret = secret as? Bool, !secret else { return cannot }
        // The text as the read_page tool takes it.
        let script = """
        (function() {
            const clone = document.body.cloneNode(true);
            clone.querySelectorAll('script, style, noscript').forEach(el => el.remove());
            let text = clone.innerText || clone.textContent || '';
            return text.replace(/\\s+/g, ' ').trim().substring(0, \(most));
        })();
        """
        guard let words = (try? await view.evaluateJavaScript(script)) as? String, !words.isEmpty,
              view.url == url else { return cannot }
        let now = session.title.split(whereSeparator: \.isNewline).joined(separator: " ")
        let head = sendsPageInfo ? (now.isEmpty ? title : now) + "\n" + AIService.shortAddress(url.absoluteString) + "\n\n" : ""
        return .text(String((head + words).replacingOccurrences(of: "\0", with: "").prefix(most)))
    }

    /// The tabs' text files, this app's only: Albor and Albor Debug share the temporary folder.
    private static var folder: URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("albor-tabs-" + (Bundle.main.bundleIdentifier ?? "app"), isDirectory: true)
    }

    /// At launch and at quit: no page's text is left behind.
    static func clear() { try? FileManager.default.removeItem(at: folder) }

    /// A .txt with this name, in the tabs' own folder.
    static func write(_ text: String, title: String) -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines))
            .joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ."))   // never hidden
        while name.utf8.count > 120 { name.removeLast() }
        if name.isEmpty { name = "Tab" }
        let file = folder.appendingPathComponent(name + "-" + String(UUID().uuidString.prefix(6)) + ".txt")
        return (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil ? file : nil
    }
}
