// Licensed under GPL-3.0. See LICENSE.
import Foundation

extension SpaceTheme {
    /// Albor (owner, 26 Dec 2026): the theme for a space brought from another browser, from its colours, the
    /// main one first. Nil without a colour. Greys keep their lightness, which a point on the canvas can't say.
    public init?(brought hexes: [String], grain: Double = 0, texture: String? = nil) {
        let colors = hexes.compactMap(ThemeRGB.init(hex:))
        guard let key = colors.first else { return nil }
        let points = colors.prefix(Self.maxColors).map(Point.init(rgb:))
        let grey = colors.allSatisfy { max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b) < 0.03 }
        self.init(points: [points[0]], grain: grain, overlay: texture.flatMap(Overlay.init(rawValue:)) ?? .grain,
                  tone: grey ? key.oklch.l : nil, second: points.count > 1 ? points[1] : nil,
                  more: points.count > 2 ? Array(points.dropFirst(2)) : nil)
    }
}
