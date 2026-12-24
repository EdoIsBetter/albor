// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTabHistory.swift
//  NookWeb
//
//  Each tab's back and forward history, kept across quitting (owner, 2026-12-18), as Safari, Chrome
//  and Zigzag do. Ported from Zigzag's Tab.interactionStateForSaving (Apache-2.0, ZigaoWang/zigzag):
//  WebKit's own `interactionState` blob per tab, saved at quit and given back when the tab's view is
//  made. Kept in AlborTabHistory.plist on this Mac only: folder sync does not carry it. Private,
//  Agent and reader pages are never written.
//

import Foundation
import WebKit

@MainActor
public enum AlborTabHistory {
    private struct Entry: Codable { var url: String; var state: Data }
    private static var entries: [UUID: Entry]?

    private static var fileURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Nook", isDirectory: true)
            .appendingPathComponent("AlborTabHistory.plist")
    }

    private static func load() -> [UUID: Entry] {
        if let entries { return entries }
        var read: [UUID: Entry] = [:]
        if let url = fileURL, let data = try? Data(contentsOf: url),
           let decoded = try? PropertyListDecoder().decode([String: Entry].self, from: data) {
            for (key, value) in decoded { if let id = UUID(uuidString: key) { read[id] = value } }
        }
        entries = read
        return read
    }

    static func mayKeep(_ session: PageSession) -> Bool {
        !session.isPrivate && !session.isAgentPage && !session.isQuiet
    }

    /// The saved history of `session`'s tab, once, if it still ends on the page the tab shows.
    static func take(for session: PageSession) -> Any? {
        guard mayKeep(session), let entry = load()[session.itemID] else { return nil }
        entries?[session.itemID] = nil
        return entry.url == session.url.absoluteString ? entry.state as NSData : nil
    }

    /// Writes every open tab's history. Tabs gone since are dropped; unloaded tabs keep theirs.
    public static func save(_ sessions: [PageSession]) {
        var out = load()
        let live = Set(sessions.map(\.itemID))
        out = out.filter { live.contains($0.key) }
        for session in sessions where mayKeep(session) {
            let state = (session.primaryWebView?.backForwardList.currentItem != nil
                ? session.primaryWebView?.interactionState : nil) ?? session.savedHistory
            if let data = state as? Data {
                out[session.itemID] = Entry(url: session.url.absoluteString, state: data)
            }
        }
        entries = out
        guard let url = fileURL else { return }
        let encoded = Dictionary(uniqueKeysWithValues: out.map { ($0.key.uuidString, $0.value) })
        if let data = try? PropertyListEncoder().encode(encoded) {
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}
