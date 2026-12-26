// Licensed under GPL-3.0. See LICENSE.
//
//  AlborReopenCheck.swift
//  Albor
//
//  Which pages Reopen Closed Tab leaves out: blank new tabs, and nothing else.
//
//    swiftc -parse-as-library Packages/NookWeb/Sources/NookWeb/AlborPageMarker.swift \
//           Packages/NookWeb/Checks/AlborReopenCheck.swift -o /tmp/reopen && /tmp/reopen
//

import Foundation

@main
struct AlborReopenCheck {
    static func main() {
        for blank in ["about:blank", "about:blank#albor-new-tab", "about:blank%23albor-new-tab"] {
            precondition(AlborPageMarker.isNewTab(URL(string: blank)!), blank)
        }
        for page in ["about:blank#albor-settings", "about:blank%23albor-settings", "about:blank#albor-artifact-a_b", "https://example.com/",
                     "https://example.com/#albor-new-tab", "file:///tmp/a.html"] {
            precondition(!AlborPageMarker.isNewTab(URL(string: page)!), page)
        }
        print("AlborReopenCheck: all passed")
    }
}
