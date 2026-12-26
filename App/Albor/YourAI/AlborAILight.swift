// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAILight.swift
//  Albor
//
//  The colours of the light round a guiding arrow: the welcome screen's dawn for Albor's own tutorials and
//  Albor AI, an AI's brand colour where that AI is at work on a page (owner, 26 Dec 2026).
//

import SwiftUI

struct AlborAILight: Equatable {
    /// The glow, from its heart to its fringe; or, where there are four, a logo's mix: above, right, below and left.
    var day: [Color]
    var night: [Color]
    /// The arrow, from its tip to its tail.
    var arrowDay: [Color]
    var arrowNight: [Color]
    /// The label, and the words on it.
    var label: [Color]
    var ink = Color(white: 0.1)

    func glow(_ scheme: ColorScheme) -> [Color] { scheme == .dark ? night : day }
    func arrow(_ scheme: ColorScheme) -> [Color] { scheme == .dark ? arrowNight : arrowDay }

    /// Deeper by day, or the pale dawn is lost on a white page. The arrow is graphite by day, lit at the tip, with a
    /// little plum at the tail from the glow, and white by night, warming into the dawn (owner, 26 Dec 2026: over plain
    /// black and the dawn's own colours).
    static let dawn: AlborAILight = {
        let pale = [Color(red: 1, green: 0.83, blue: 0.67), Color(red: 0.98, green: 0.72, blue: 0.75), Color(red: 0.79, green: 0.74, blue: 0.97)]
        return AlborAILight(
            day: [Color(red: 1, green: 0.66, blue: 0.42), Color(red: 0.96, green: 0.5, blue: 0.58), Color(red: 0.6, green: 0.53, blue: 0.95)],
            night: pale,
            arrowDay: [Color(white: 0.45), Color(white: 0.26), Color(red: 0.48, green: 0.4, blue: 0.52)],
            arrowNight: [.white, Color(red: 1, green: 0.95, blue: 0.92), Color(red: 0.98, green: 0.76, blue: 0.77), Color(red: 0.8, green: 0.73, blue: 0.96)],
            label: pale)
    }()
}

/// An sRGB colour, 0 to 1, for working a brand's one colour into a whole light.
struct AlborTint: Equatable {
    var r, g, b: Double
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) { self.init(Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255) }

    static let white = AlborTint(1, 1, 1), black = AlborTint(0, 0, 0)
    static let ink = AlborTint(0.1, 0.1, 0.1)

    var color: Color { Color(red: r, green: g, blue: b) }

    func mixed(_ other: AlborTint, _ part: Double) -> AlborTint {
        AlborTint(r + (other.r - r) * part, g + (other.g - g) * part, b + (other.b - b) * part)
    }

    /// WCAG's relative luminance and contrast.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    func contrast(_ other: AlborTint) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Its neighbour on the wheel, a little paler: the far end of a label.
    var fringe: AlborTint { turned(16, pale: 0.85) }

    /// Three colours that part as the dawn's do, gold to rose to violet: the heart a step back toward the light, the
    /// colour itself, and the fringe some way on toward violet. One colour in three shades is no dawn.
    var dawn: [AlborTint] {
        let on: Double = hue > 50 && hue < 270 ? 1 : -1
        return [turned(-12 * on, pale: 1).mixed(.white, 0.15), self, turned(28 * on, pale: 0.9)]
    }

    /// In degrees; a grey has none.
    private var hue: Double {
        let high = max(r, g, b), spread = high - min(r, g, b)
        guard spread > 0 else { return 0 }
        let part = high == r ? (g - b) / spread : high == g ? (b - r) / spread + 2 : (r - g) / spread + 4
        return (part * 60 + 360).truncatingRemainder(dividingBy: 360)
    }

    private func turned(_ degrees: Double, pale: Double) -> AlborTint {
        let high = max(r, g, b), spread = high - min(r, g, b)
        guard spread > 0 else { return self }
        let hue = ((hue + degrees + 360) / 60).truncatingRemainder(dividingBy: 6)
        let chroma = spread * pale, x = chroma * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        let (red, green, blue): (Double, Double, Double) = switch Int(hue) {
        case 0: (chroma, x, 0)
        case 1: (x, chroma, 0)
        case 2: (0, chroma, x)
        case 3: (0, x, chroma)
        case 4: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        let base = high - chroma
        return AlborTint(red + base, green + base, blue + base)
    }

    /// Deep enough to show on a white page.
    var onWhite: AlborTint {
        var c = self
        while c.luminance > 0.5 { c = c.mixed(.black, 0.05) }
        return c
    }
    /// Light enough to show on a dark one.
    var onDark: AlborTint {
        var c = self
        while c.luminance < 0.18 { c = c.mixed(.white, 0.05) }
        return c
    }

    /// The label's colours and whether its words are dark: as they are if near-black or white reads at 4.5:1 on
    /// every one, else lightened or darkened only until one does. White is measured under the label's pale sheen.
    static func readable(_ stops: [AlborTint]) -> (stops: [AlborTint], darkInk: Bool) {
        for step in 0...20 {
            let part = Double(step) / 20
            let pale = stops.map { $0.mixed(.white, part) }, deep = stops.map { $0.mixed(.black, part) }
            let dark = pale.map { $0.contrast(ink) }.min() ?? 0
            let light = deep.map { $0.mixed(.white, 0.15).contrast(.white) }.min() ?? 0
            if dark >= 4.5, step > 0 || dark >= light { return (pale, true) }
            if light >= 4.5 { return (deep, false) }
        }
        return (stops.map { _ in .white }, true)
    }
}

extension AlborAILight {
    /// One brand's light, from its one colour.
    static func brand(_ hex: UInt32) -> AlborAILight {
        let c = AlborTint(hex)
        return AlborAILight(day: c.onWhite.dawn, night: c.onDark.dawn, tail: c, label: [c.mixed(.white, 0.3), c, c.fringe])
    }

    /// Gemini is its logo's mix, not one colour: blue for the most part, red above, green below, yellow at the left.
    static let gemini: AlborAILight = {
        let red = AlborTint(0xF94543), blue = AlborTint(0x3186FF), green = AlborTint(0x08B962), yellow = AlborTint(0xFABC12)
        let round = [red, blue, green, yellow]
        return AlborAILight(day: round, night: round, tail: blue, label: round.map { $0.mixed(.white, 0.25) })
    }()

    /// The arrow keeps the dawn's recipe, only its tail in the brand.
    private init(day: [AlborTint], night: [AlborTint], tail c: AlborTint, label: [AlborTint]) {
        let words = AlborTint.readable(label)
        self.init(day: day.map(\.color),
                  night: night.map { $0.mixed(.white, 0.2).color },
                  arrowDay: [Color(white: 0.45), Color(white: 0.26), AlborTint(0.26, 0.26, 0.26).mixed(c, 0.45).color],
                  arrowNight: [.white, AlborTint.white.mixed(c, 0.08).color, AlborTint.white.mixed(c, 0.45).color,
                               AlborTint.white.mixed(c.dawn[2], 0.5).color],
                  label: words.stops.map(\.color),
                  ink: words.darkInk ? AlborTint.ink.color : .white)
    }
}
