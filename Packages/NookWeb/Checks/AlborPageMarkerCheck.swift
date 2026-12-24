// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageMarkerCheck.swift
//  Albor
//
//    swiftc -parse-as-library Packages/NookWeb/Sources/NookWeb/AlborPageMarker.swift \
//           Packages/NookWeb/Checks/AlborPageMarkerCheck.swift -o /tmp/marker && /tmp/marker
//

import Foundation

@main
struct AlborPageMarkerCheck {
    static func main() {
        /// What a session's url ends up as when WebKit reports `new`.
        func after(_ new: String, from previous: String) -> String {
            let new = URL(string: new)!
            return (AlborPageMarker.kept(new: new, previous: URL(string: previous)!) ?? new).absoluteString
        }
        let settings = "about:blank#albor-settings", newTab = "about:blank#albor-new-tab"
        for page in [settings, newTab] {
            let escaped = page.replacingOccurrences(of: "#", with: "%23")
            precondition(after(escaped, from: page) == page)             // WebKit 26
            precondition(after(page, from: page) == page)                // WebKit 27
            precondition(after("about:blank", from: page) == page)       // the mark dropped
            precondition(after(escaped, from: "https://example.com/") == page)   // Back to it
            precondition(AlborPageMarker.restored(URL(string: escaped)!).absoluteString == page)   // a saved tab
            precondition(after("https://example.com/", from: page) == "https://example.com/")
        }
        for other in ["about:blank", "about:blank%23other", "https://example.com/%23albor-settings", "https://example.com/#a"] {
            precondition(AlborPageMarker.restored(URL(string: other)!).absoluteString == other)
        }
        precondition(after("about:blank", from: "https://example.com/") == "about:blank")
        print("AlborPageMarkerCheck passed")
    }
}
