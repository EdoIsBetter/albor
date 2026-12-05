// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageMarker.swift
//  NookWeb
//
//  Albor draws its own pages (Settings, the new tab page) over a blank tab whose address carries a
//  mark: about:blank#albor-settings, about:blank#albor-new-tab. The window picks the page from that
//  mark. Some WebKit versions (a friend's Mac on macOS 26) report a bare about:blank once the blank
//  load finishes, and Settings flipped to the new tab page half a second after opening. A session
//  keeps its mark when WebKit reports the bare address for the same blank page.
//

import Foundation

enum AlborPageMarker {
    static let prefix = "about:blank#albor-"

    /// The marked address to keep in place of `new`, or nil to take `new` as it is.
    static func kept(new: URL, previous: URL) -> URL? {
        guard new.absoluteString == "about:blank", previous.absoluteString.hasPrefix(prefix) else { return nil }
        return previous
    }
}
