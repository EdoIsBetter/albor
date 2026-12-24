// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExportSpaces.swift
//  Albor
//
//  Export spaces (File and Settings › General, the Search benchmark's "Export spaces"): every
//  space as a folder of a standard bookmarks file (the Netscape format every browser imports),
//  holding its favorites, its pinned tabs and folders, and its open tabs in a folder of their own.
//

import AppKit
import UniformTypeIdentifiers
import NookTabsCore
import NookWeb

@MainActor
enum AlborExportSpaces {
    static func run(_ tabs: TabsController) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Albor Spaces.html"
        panel.allowedContentTypes = [.html]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try html(tabs).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSSound.beep()
        }
    }

    static func html(_ tabs: TabsController) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Albor Spaces</TITLE>
        <H1>Albor Spaces</H1>
        <DL><p>

        """
        for space in tabs.orderedSpaces where !space.isAgent {
            out += folder(space.name, depth: 1) { body in
                let favorites = tabs.favorites(of: space.id)
                if !favorites.isEmpty { body += folder("Favourites", depth: 2) { $0 += items(favorites, tabs, depth: 3) } }
                body += items(tabs.children(of: .pinned(spaceID: space.id)), tabs, depth: 2)
                let open = tabs.children(of: .tabs(spaceID: space.id))
                if !open.isEmpty { body += folder("Open tabs", depth: 2) { $0 += items(open, tabs, depth: 3) } }
            }
        }
        out += "</DL><p>\n"
        return out
    }

    private static func items(_ list: [Item], _ tabs: TabsController, depth: Int) -> String {
        var out = ""
        for item in list {
            if item.isFolder {
                out += folder(tabs.title(for: item), depth: depth) {
                    $0 += items(tabs.children(of: .folder(itemID: item.id)), tabs, depth: depth + 1)
                }
            } else if let url = tabs.currentURL(for: item), url.scheme == "http" || url.scheme == "https" {
                out += pad(depth) + "<DT><A HREF=\"\(escape(url.absoluteString))\">\(escape(tabs.title(for: item)))</A>\n"
            }
        }
        return out
    }

    private static func folder(_ name: String, depth: Int, _ fill: (inout String) -> Void) -> String {
        var body = ""
        fill(&body)
        return pad(depth) + "<DT><H3>\(escape(name))</H3>\n" + pad(depth) + "<DL><p>\n" + body + pad(depth) + "</DL><p>\n"
    }

    private static func pad(_ depth: Int) -> String { String(repeating: "    ", count: depth) }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
