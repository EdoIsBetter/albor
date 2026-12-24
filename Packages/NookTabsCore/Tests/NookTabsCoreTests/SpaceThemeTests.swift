// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct SpaceThemeTests {
    @Test func canvasPointRoundTripsHueAndSaturation() {
        for hue in stride(from: 0.0, to: 360, by: 37) {
            let p = SpaceTheme.Point(hue: hue, saturation: 0.7)
            #expect(abs(p.hue - hue) < 1e-6)
            #expect(abs(p.saturation - 0.7) < 1e-6)
        }
        #expect(SpaceTheme.Point.center.saturation == 0)
    }

    @Test func pointsClampToCanvas() {
        let p = SpaceTheme.Point(x: -2, y: 5)
        #expect(p.x == 0 && p.y == 1)
        #expect(SpaceTheme.Point(hue: 90, saturation: 4).saturation <= 1)
    }

    @Test func everyHueResolvesInsideSRGB() {
        for hue in stride(from: 0.0, to: 360, by: 15) {
            let theme = SpaceTheme(points: [.init(hue: hue, saturation: 1)], intensity: 1)
            for dark in [true, false] {
                let resolved = theme.resolve(systemDark: dark)
                for c in resolved.stops + [resolved.accent, SpaceTheme.puckColor(theme.points[0], dark: dark)] {
                    #expect((0...1).contains(c.r) && (0...1).contains(c.g) && (0...1).contains(c.b))
                }
            }
        }
    }

    @Test func chromeKeepsTextContrast() {
        // Primary text is white on dark chrome and black on light chrome; both need 4.5:1.
        for hue in stride(from: 0.0, to: 360, by: 15) {
            let theme = SpaceTheme(points: [.init(hue: hue, saturation: 1)], intensity: 1)
            for stop in theme.resolve(systemDark: true).stops {
                #expect((1.05) / (stop.luminance + 0.05) >= 4.5)
            }
            for stop in theme.resolve(systemDark: false).stops {
                #expect((stop.luminance + 0.05) / 0.05 >= 4.5)
            }
        }
    }

    @Test func modeOverridesSystemAppearance() {
        #expect(SpaceTheme(points: [], mode: .dark).resolve(systemDark: false).isDark)
        #expect(!SpaceTheme(points: [], mode: .light).resolve(systemDark: true).isDark)
        #expect(SpaceTheme(points: [], mode: .auto).resolve(systemDark: true).isDark)
    }

    @Test func accentHexSeedsTheSameColor() throws {
        let hex = "#D6603A"
        let theme = SpaceTheme(accentHex: hex)
        let original = try #require(ThemeRGB(hex: hex))
        let back = SpaceTheme.accentColor(theme.points[0])
        // Same hue family: the accent is re-derived at a fixed lightness, so compare hue only.
        #expect(abs(back.oklch.h - original.oklch.h) < 2)
        #expect(ThemeRGB(hex: "nonsense") == nil)
    }

    @Test func colorCountIsOneToThree() {
        #expect(SpaceTheme(points: []).points.count == 1)
        #expect(SpaceTheme(points: [.center, .center, .center, .center]).points.count == 3)
    }

    @Test func decodingToleratesUnknownValues() throws {
        let json = #"{"points":[{"x":0.2,"y":0.3}],"mode":"sepia","intensity":"high"}"#
        let theme = try JSONDecoder().decode(SpaceTheme.self, from: Data(json.utf8))
        #expect(theme.mode == .auto && theme.intensity == 0.6 && theme.points.count == 1)
        // A space saved before themes existed still decodes.
        let saved = SpaceRecord(name: "A", icon: "", accentHex: "#3A8FA3", order: OrderKey("m"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        object["theme"] = nil
        let record = try JSONDecoder().decode(SpaceRecord.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(record.theme == nil)
    }

    @Test func setThemeDerivesAccent() throws {
        var f = Fixture()
        let theme = SpaceTheme(points: [.init(hue: 150, saturation: 1)])
        try f.tree.setTheme(f.spaceA, theme: theme, now: fixedNow)
        let space = try #require(f.tree.space(f.spaceA))
        #expect(space.theme == theme)
        #expect(space.accentHex == SpaceTheme.accentColor(theme.points[0]).hex)
    }

    // A free second color, the gradient's angle and the glass style (15 Dec 2026).
    @Test func freeSecondColorReplacesTheDerivedOnes() {
        var theme = SpaceTheme(points: [.init(hue: 10, saturation: 0.8)], colorCount: 3)
        #expect(theme.points.count == 3)
        theme.second = .init(hue: 200, saturation: 0.6)
        let stops = theme.resolve(systemDark: false).stops
        #expect(stops.count == 2)
        #expect(theme.hasSecondColor)
        let derivedOnly = SpaceTheme(points: [.init(hue: 10, saturation: 0.8)], colorCount: 1)
        #expect(!derivedOnly.hasSecondColor)
        #expect(derivedOnly.resolve(systemDark: false).stops.count == 2)   // one color still reads as a gradient
    }

    @Test func newFieldsRoundTripAndOldThemesStillDecode() throws {
        let theme = SpaceTheme(points: [.init(hue: 40, saturation: 0.5)], second: .init(hue: 220, saturation: 0.7),
                               angle: 405, liquidGlass: true)
        #expect(theme.angle == 45)   // normalized
        let data = try JSONEncoder().encode(theme)
        let back = try JSONDecoder().decode(SpaceTheme.self, from: data)
        #expect(back == theme)
        #expect(back.second != nil && back.liquidGlass == true)
        // A theme saved before these fields has none of them.
        let old = try JSONEncoder().encode(SpaceTheme(points: [.center]))
        var json = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
        for key in ["second", "angle", "liquidGlass"] { json.removeValue(forKey: key) }
        let decoded = try JSONDecoder().decode(SpaceTheme.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.second == nil && decoded.angle == nil && decoded.liquidGlass == nil)
    }

    // Up to five colours of one's own (owner, 22 Dec 2026).
    @Test func coloursAddMoveAndGo() throws {
        var theme = SpaceTheme(points: [.init(hue: 250, saturation: 0.7)], tone: 0.55)
        for count in 2...5 {
            theme.addColor()
            #expect(theme.ownColors.count == count)
            #expect(theme.resolve(systemDark: true).stops.count == count)
        }
        theme.addColor()
        #expect(theme.ownColors.count == SpaceTheme.maxColors)
        #expect(Set(theme.ownColors).count == 5)
        theme.angle = 90
        for index in 0..<5 {
            let before = theme.ownColors, spot = SpaceTheme.Point(x: 0.4, y: 0.3 + Double(index) / 20)
            theme.moveColor(index, to: spot)
            for other in 0..<5 { #expect(theme.ownColors[other] == (other == index ? spot : before[other])) }
        }
        #expect(theme.angle == 90 && theme.tone == 0.55)
        let back = try JSONDecoder().decode(SpaceTheme.self, from: JSONEncoder().encode(theme))
        #expect(back == theme)
        for count in (1...4).reversed() { theme.removeColor(); #expect(theme.ownColors.count == count) }
        #expect(theme.second == nil && theme.more == nil && theme.angle == nil)
        theme.removeColor()
        #expect(theme.ownColors.count == 1)
        // Without extra colours nothing new is saved.
        #expect(!String(decoding: try JSONEncoder().encode(theme), as: UTF8.self).contains("more"))
    }

    @Test func aColourwayDropsTheExtraColours() {
        var theme = SpaceTheme(points: [.init(hue: 10, saturation: 0.8)], colorCount: 3)
        theme.addColor()   // the old rule's companions are kept as colours of their own
        #expect(theme.ownColors.count == 4)
        theme = AlborColorway.named("mint")!.theme
        #expect(theme.more == nil && theme.colorway == "mint")
        theme.pickOwn(theme.points[0])
        theme.addColor()
        #expect(theme.ownColors.count == 2 && theme.colorway == nil)
    }

    /// Text on the chrome takes one ink, so every stop has to stay on its side of it.
    @Test func everyStopStaysReadable() {
        for hue in stride(from: 0.0, to: 360, by: 15) {
            for tone in [nil] + SpaceTheme.ownShades.map(Optional.init) {
                var theme = SpaceTheme(points: [.init(hue: hue, saturation: 1)], intensity: 1, tone: tone)
                for _ in 0..<4 { theme.addColor() }
                for stop in theme.resolve(systemDark: true).stops { #expect(stop.oklch.l < 0.5) }
                for stop in theme.resolve(systemDark: false).stops { #expect(stop.oklch.l > 0.7) }
            }
        }
    }
}
