// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFaviconLegibility.swift
//  NookWeb
//
//  Albor (owner, 25 Dec 2026): a dark logo vanished on a dark tab, and a white one would on a
//  light tab. Each icon is measured once; against a backdrop it is then drawn as it is, flipped
//  (a one-colour neutral logo) or put on a soft tile (anything else that can't be seen).
//

import CoreGraphics
import Foundation

public struct AlborFaviconLegibility: Sendable {
    public enum Treatment: Hashable, Sendable {
        case asIs
        /// Draw the shape in one ink: near-white when `light`, else near-black.
        case flip(light: Bool)
        /// Keep the colours, on a light or dark tile.
        case tile(light: Bool)
    }

    /// An sRGB colour as it reads against another: its brightness on WCAG's contrast scale (which,
    /// unlike OKLab's lightness, knows black on dark grey can't be seen) and its hue and strength
    /// from OKLab (so yellow on white is seen, though their brightness is close).
    public struct Tone: Hashable, Sendable {
        var level, a, b: Double
        /// Brightness steps are scaled so that a 2:1 contrast is `seenDistance`.
        static let levelScale = 0.17 / log(2)

        public init(red: Double, green: Double, blue: Double) {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let r = linear(red), g = linear(green), bl = linear(blue)
            let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
            let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
            let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
            level = Self.levelScale * log((0.2126 * r + 0.7152 * g + 0.0722 * bl + 0.05) / 0.05)
            a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z
            b = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
        }

        /// How far this colour stands out from `backdrop`. Colour carries more on a light one: navy
        /// on dark grey is lost, orange on white is not.
        func distance(to backdrop: Tone) -> Double {
            let hue = backdrop.takesWhite ? 0.8 : 1.2
            let dl = level - backdrop.level, da = hue * (a - backdrop.a), db = hue * (b - backdrop.b)
            return (dl * dl + da * da + db * db).squareRoot()
        }

        /// White stands out more than black from this colour.
        var takesWhite: Bool { level < Self.levelScale * log(21) / 2 }
    }

    /// A colour this far from the backdrop is seen. For greys it is a 2:1 contrast.
    static let seenDistance = 0.17
    /// The share of a free-standing logo that has to be seen.
    static let seenShare = 0.3
    /// The same for a filled badge, whose symbol is a small part of it (Wikipedia's W on white).
    static let badgeSeenShare = 0.06
    /// An icon covering this much of its square is a badge.
    static let badgeCoverage = 0.7

    /// One neutral colour on a transparent ground, so its alpha alone is the logo.
    public let isMark: Bool
    private let isBadge: Bool
    /// The icon's colours, coarsely grouped, with each one's share of the ink.
    private let colors: [(tone: Tone, share: Double)]

    /// Nil for an empty icon.
    public init?(_ image: CGImage) {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var groups: [Int: Double] = [:]
        var ink = 0.0, neutral = 0.0, solid = 0
        var greys: [Double] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0.1 else { continue }
            let r = Double(pixels[i]) / 255 / a, g = Double(pixels[i + 1]) / 255 / a, b = Double(pixels[i + 2]) / 255 / a
            let step = { (v: Double) in Int((min(1, v) * 15).rounded()) }
            groups[step(r) << 8 | step(g) << 4 | step(b), default: 0] += a
            ink += a
            // Faint edge pixels carry rounding noise, so only solid ones say what the colour is.
            guard a > 0.5 else { continue }
            solid += 1
            if max(r, g, b) - min(r, g, b) < 0.10 { neutral += 1 }
            greys.append((r + g + b) / 3)
        }
        guard ink > 4, solid > 0 else { return nil }
        colors = groups.map { key, weight in
            (Tone(red: Double(key >> 8) / 15, green: Double(key >> 4 & 15) / 15, blue: Double(key & 15) / 15), weight / ink)
        }
        let coverage = Double(solid) / Double(side * side)
        isBadge = coverage > Self.badgeCoverage

        greys.sort()
        let low = greys[Int(Double(greys.count - 1) * 0.03)], high = greys[Int(Double(greys.count - 1) * 0.97)]
        isMark = neutral / Double(solid) > 0.97 && high - low < 0.2
            && coverage < 0.9
    }

    public func treatment(on backdrop: Tone) -> Treatment {
        let seen = colors.reduce(0) { $1.tone.distance(to: backdrop) >= Self.seenDistance ? $0 + $1.share : $0 }
        guard seen < (isBadge && !isMark ? Self.badgeSeenShare : Self.seenShare) else { return .asIs }
        // A blank square (a parked site's) has no logo to bring out.
        if colors.count == 1, isBadge { return .asIs }
        let light = backdrop.takesWhite
        return isMark ? .flip(light: light) : .tile(light: light)
    }
}

// MARK: - Cache

extension AlborFaviconLegibility {
    /// Measured once per image; an image that goes away takes its entry with it.
    @MainActor private static let measured = NSMapTable<PlatformImage, Box>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    private final class Box {
        let value: AlborFaviconLegibility?
        init(_ value: AlborFaviconLegibility?) { self.value = value }
    }

    @MainActor public static func of(_ image: PlatformImage) -> AlborFaviconLegibility? {
        if let hit = measured.object(forKey: image) { return hit.value }
        let value = image.singlePixelCGImage.flatMap(AlborFaviconLegibility.init)
        measured.setObject(Box(value), forKey: image)
        return value
    }
}
