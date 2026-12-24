#if os(macOS)
// The editor's preset looks: Albor's 20 colourways (`AlborColorway`, owner, 22 Dec 2026), family by family. They
// replaced Zigzag's three neutrals and Albor's fifteen formula gradients; a space already wearing one of those keeps it.

import Foundation
import NookTabsCore

struct ZigzagPreset {
    let name: String
    let theme: SpaceTheme

    static let all: [ZigzagPreset] = AlborColorway.all.map { ZigzagPreset(name: $0.name, theme: $0.theme) }

    /// Whether `theme` is this look, for ringing the swatch in use.
    func matches(_ other: SpaceTheme) -> Bool { theme.colorway == other.colorway }
}
#endif
