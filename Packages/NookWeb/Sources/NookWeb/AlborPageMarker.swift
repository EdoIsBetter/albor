// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageMarker.swift
//  NookWeb
//
//  Albor draws its own pages (Settings, the new tab page) over a blank tab whose address carries a
//  mark: about:blank#albor-settings, about:blank#albor-new-tab. The window picks the page from that
//  mark. WebKit on macOS 26 reports the mark with its # escaped (about:blank%23albor-settings, measured
//  in the iOS 26.5 simulator; 27 keeps the #), and Settings flipped to the new tab page as soon as its load started.
//  So the mark is put back wherever an address comes from WebKit or from a saved tab. A session also
//  keeps its mark when WebKit reports a bare about:blank for the same blank page.
//

import Foundation

public enum AlborPageMarker {
    static let prefix = "about:blank#albor-"
    static let escapedPrefix = "about:blank%23albor-"

    /// The address with an Albor page's escaped mark put back; any other address as it is.
    public static func restored(_ url: URL) -> URL {
        let text = url.absoluteString
        guard text.hasPrefix(escapedPrefix) else { return url }
        return URL(string: prefix + text.dropFirst(escapedPrefix.count)) ?? url
    }

    /// A new tab nobody has gone anywhere in: Albor's new tab page, or a bare blank page.
    static func isNewTab(_ url: URL) -> Bool {
        let text = restored(url).absoluteString
        return text == "about:blank" || text == prefix + "new-tab"
    }

    /// The marked address to keep in place of `new`, or nil to take `new` as it is.
    static func kept(new: URL, previous: URL) -> URL? {
        let restored = restored(new)
        if restored != new { return restored }
        guard new.absoluteString == "about:blank", previous.absoluteString.hasPrefix(prefix) else { return nil }
        return previous
    }
}
