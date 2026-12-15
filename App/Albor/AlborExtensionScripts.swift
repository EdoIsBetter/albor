// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExtensionScripts.swift
//  Albor
//
//  Runs a content script file once per page, as Chrome does. WebKit runs it once for every manifest
//  entry that lists it, so a file named in two entries ran twice.
//
//  Adapted from Lilo, https://github.com/Alexays/Lilo (`prepareContentScriptCompat` and
//  `injectsFirst` in Lilo/Extensions/Core/ExtensionBackgroundPreparer.swift), MIT License,
//  Copyright (c) 2026 Alexis Rouillard:
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy of this software
//  and associated documentation files (the "Software"), to deal in the Software without
//  restriction, including without limitation the rights to use, copy, modify, merge, publish,
//  distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following conditions: The above copyright notice
//  and this permission notice shall be included in all copies or substantial portions of the
//  Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
//  INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
//  PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
//  ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
//  ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import WebKit

@MainActor
enum AlborExtensionScripts {
    /// Nook's own shim, added to every entry and safe to run again.
    private static let shim = "nook_compat.js"

    /// Takes a file out of an entry when another entry already runs it, no later, in every frame
    /// this one would. Returns whether the manifest changed.
    static func dropRepeats(in manifest: inout [String: Any]) -> Bool {
        guard let entries = manifest["content_scripts"] as? [[String: Any]] else { return false }
        let files = entries.map { ($0["js"] as? [String] ?? []).map(name) }
        var changed = false
        let result = entries.indices.compactMap { index -> [String: Any]? in
            var entry = entries[index]
            let listed = entry["js"] as? [String] ?? []
            let kept = listed.indices.filter { position in
                let file = files[index][position]
                if file == shim { return true }
                return !files[index][..<position].contains(file) && !entries.indices.contains { other in
                    other != index && files[other].contains(file)
                        && runsFirst(entries[other], other, over: entry, index)
                }
            }.map { listed[$0] }
            guard kept.count != listed.count else { return entry }
            changed = true
            let hasStyles = !(entry["css"] as? [String] ?? []).isEmpty
            if kept.allSatisfy({ name($0) == shim }) {
                guard hasStyles else { return nil }
            }
            entry["js"] = kept.isEmpty ? nil : kept
            return entry
        }
        if changed { manifest["content_scripts"] = result }
        return changed
    }

    private static func name(_ path: String) -> String {
        var path = Substring(path)
        if path.hasPrefix("./") { path = path.dropFirst(2) }
        while path.hasPrefix("/") { path = path.dropFirst() }
        return String(path)
    }

    /// An entry narrowed by globs or excludes counts as covering nothing.
    private static func runsFirst(_ first: [String: Any], _ firstIndex: Int, over later: [String: Any], _ laterIndex: Int) -> Bool {
        let order = ["document_start": 0, "document_end": 1, "document_idle": 2]
        func time(_ entry: [String: Any]) -> Int { order[entry["run_at"] as? String ?? "document_idle"] ?? 2 }
        func world(_ entry: [String: Any]) -> String { (entry["world"] as? String)?.uppercased() ?? "ISOLATED" }
        func flag(_ entry: [String: Any], _ key: String) -> Bool { entry[key] as? Bool ?? false }
        guard world(first) == world(later), (time(first), firstIndex) < (time(later), laterIndex),
              ["exclude_matches", "include_globs", "exclude_globs"].allSatisfy({ (first[$0] as? [Any] ?? []).isEmpty }),
              ["all_frames", "match_about_blank", "match_origin_as_fallback"].allSatisfy({ flag(first, $0) || !flag(later, $0) }),
              let outer = first["matches"] as? [String], let inner = later["matches"] as? [String], !inner.isEmpty
        else { return false }
        let outerPatterns = outer.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        return inner.allSatisfy { text in
            guard let pattern = try? WKWebExtension.MatchPattern(string: text) else { return false }
            return outerPatterns.contains { AlborExtensionSites.covers($0, pattern) }
        }
    }
}
