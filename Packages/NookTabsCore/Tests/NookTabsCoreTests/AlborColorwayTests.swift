// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct AlborColorwayTests {
    private func ratio(_ a: ThemeRGB, _ b: ThemeRGB) -> Double {
        (max(a.luminance, b.luminance) + 0.05) / (min(a.luminance, b.luminance) + 0.05)
    }

    @Test func thereAreTwentyOneInFourFamilies() {
        #expect(AlborColorway.all.count == 21)
        #expect(Set(AlborColorway.all.map(\.id)).count == 21)
        for family in AlborColorway.Family.allCases { #expect(AlborColorway.all.filter { $0.family == family }.count == (family == .rich ? 6 : 5)) }
    }

    /// Ember is the owner's Home space, mixed by hand: the two draw the same.
    @Test func emberIsTheSpaceItCameFrom() throws {
        let home = SpaceTheme(points: [.init(x: 0.46769272543787627, y: 0.5135741232237814)], mode: .auto, intensity: 0.6057712640977444,
                              grain: 0.6, overlay: .grain, colorCount: 1, tone: 0.15, second: .init(x: 0.724706025149408, y: 0.2903355135300332),
                              angle: 69, liquidGlass: false, glassEnabled: true)
        let ember = try #require(AlborColorway.named("ember")).theme
        let a = home.resolve(systemDark: true), b = ember.resolve(systemDark: true)
        for (one, two) in [(a.stops[0], b.stops[0]), (a.stops[1], b.stops[8])] {
            #expect(max(abs(one.r - two.r), abs(one.g - two.g), abs(one.b - two.b)) < 0.02)
        }
        #expect(ember.resolve(systemDark: false).isDark)
        #expect(a.grain == b.grain && home.angle == ember.angle && ember.liquidGlass == false && abs(home.intensity - ember.intensity) < 0.001)
    }

    @Test func titlesReadOnEveryColourway() {
        for look in AlborColorway.all {
            for dark in [false, true] {
                for dimmed in [false, true] {
                    let resolved = look.theme.resolve(systemDark: dark, dimmed: dimmed)
                    for c in resolved.stops {
                        let title = resolved.isDark
                            ? ThemeRGB(r: c.r + (1 - c.r) * 0.92, g: c.g + (1 - c.g) * 0.92, b: c.b + (1 - c.b) * 0.92) : look.ink
                        #expect(ratio(title, c) >= 4.5, "\(look.name) dark=\(dark) dimmed=\(dimmed)")
                    }
                }
            }
        }
    }

    @Test func aDeepColourwayTakesWhiteTextButIsDeeperInDark() throws {
        let ocean = try #require(AlborColorway.named("ocean")).theme
        #expect(ocean.resolve(systemDark: false).isDark && ocean.resolve(systemDark: true).isDark)
        #expect(ocean.resolve(systemDark: false).stops != ocean.resolve(systemDark: true).stops)
    }

    @Test func aThemeRoundTripsAndLetsGoWhenRecoloured() throws {
        for look in AlborColorway.all {
            let back = try JSONDecoder().decode(SpaceTheme.self, from: JSONEncoder().encode(look.theme))
            #expect(back == look.theme && back.colorway == look.id)
        }
        var theme = AlborColorway.all[0].theme
        theme.grain = 0.9; theme.intensity = 0.1; theme.mode = .dark; theme.colorCount = 1
        #expect(theme.colorway == "smoke")
        theme.tone = 0.4
        #expect(theme.colorway == nil)
    }

    /// A space saved before colourways draws exactly as it did (values taken from the code before them).
    @Test func savedThemesAreUntouched() throws {
        let json = #"{"points":[{"x":0.7,"y":0.3}],"second":{"x":0.2,"y":0.4},"angle":135,"mode":"auto","intensity":0.7,"grain":0.5,"overlay":"linen","tone":0.72,"liquidGlass":true}"#
        let theme = try JSONDecoder().decode(SpaceTheme.self, from: Data(json.utf8))
        #expect(theme.colorway == nil && theme.overlay == .linen && theme.grain == 0.5)
        #expect(theme.resolve(systemDark: false).stops.map(\.hex) == ["#FFE0D3", "#C9F4DD"])
        #expect(theme.resolve(systemDark: true).stops.map(\.hex) == ["#4A2819", "#093C28"])
        #expect(theme.alborTint(0.1, liquid: true, systemDark: false) == 0.1)
    }

    @Test func eachColourPicksItsGlass() throws {
        let frosted = AlborColorway.all.filter { $0.theme.liquidGlass == false }.map(\.name)
        #expect(frosted == ["Smoke", "Silver", "Paper", "Ember", "Linen", "Denim", "Heather", "Shell"])
        #expect(AlborColorway.all.allSatisfy { $0.theme.glassEnabled == true })
        // The Glass setting can change it and the space keeps its colour, saved too.
        var theme = try #require(AlborColorway.named("paper")).theme
        theme.liquidGlass = true
        let back = try JSONDecoder().decode(SpaceTheme.self, from: JSONEncoder().encode(theme))
        #expect(back.liquidGlass == true && back.colorway == "paper")
    }

    /// The frost under a third of the colour, at its worst: Yab's veiled range, over any wallpaper.
    @Test func titlesReadOnFrostedGlass() {
        func mix(_ c: ThemeRGB, _ frost: Double, _ coat: Double) -> ThemeRGB {
            ThemeRGB(r: c.r * coat + frost * (1 - coat), g: c.g * coat + frost * (1 - coat), b: c.b * coat + frost * (1 - coat))
        }
        for look in AlborColorway.all {
            var theme = look.theme
            theme.wearGlass(liquid: false)
            for dark in [false, true] {
                let coat = theme.alborTint(0.1 + 0.88 * theme.intensity, liquid: false, systemDark: dark)
                #expect(look.id == "ember" ? coat > 0.6 && coat < 0.7 : coat > 0.3 && coat < 0.4, "\(look.name)")
                let resolved = theme.resolve(systemDark: dark)
                for frost in resolved.isDark ? [9.0 / 255, 57.0 / 255] : [204.0 / 255, 245.0 / 255] {
                    for stop in resolved.stops {
                        let c = mix(stop, frost, coat)
                        let title = resolved.isDark
                            ? ThemeRGB(r: c.r + (1 - c.r) * 0.92, g: c.g + (1 - c.g) * 0.92, b: c.b + (1 - c.b) * 0.92) : look.ink
                        #expect(ratio(title, c) >= 4.5, "\(look.name) dark=\(dark) frost=\(frost)")
                    }
                }
            }
        }
    }

    @Test func switchingGlassBringsItsColourAndKeepsTheSlider() {
        var sky = AlborColorway.named("sky")!.theme
        sky.wearGlass(liquid: false)
        #expect(sky.intensity == 0.28 && sky.liquidGlass == false && sky.colorway == "sky")
        sky.wearGlass(liquid: true)
        #expect(sky == AlborColorway.named("sky")!.theme)
        sky.intensity = 0.5
        sky.wearGlass(liquid: false)
        #expect(sky.intensity == 0.5)
    }

    private func title(_ theme: SpaceTheme, on c: ThemeRGB, dark: Bool) -> ThemeRGB {
        dark ? ThemeRGB(r: c.r + (1 - c.r) * 0.92, g: c.g + (1 - c.g) * 0.92, b: c.b + (1 - c.b) * 0.92) : theme.alborColorwayInk!
    }

    @Test func everyShadeReadsOnBothGlassesAndRunsLightToDeep() {
        for look in AlborColorway.all {
            for dark in [false, true] {
                var last = Double.infinity
                for shade in AlborColorway.shades {
                    var theme = look.theme
                    theme.shade = shade
                    let mid = look.swatch(shade: shade, dark: dark).luminance
                    #expect(mid < last, "\(look.name) \(shade) dark=\(dark)")
                    last = mid
                    for dimmed in [false, true] {
                        let resolved = theme.resolve(systemDark: dark, dimmed: dimmed)
                        theme.wearGlass(liquid: false)
                        let coat = theme.alborTint(0.1 + 0.88 * theme.intensity, liquid: false, systemDark: dark)
                        for stop in resolved.stops {
                            #expect(ratio(title(theme, on: stop, dark: resolved.isDark), stop) >= 4.5, "\(look.name) \(shade) dark=\(dark)")
                            for frost in resolved.isDark ? [9.0 / 255, 57.0 / 255] : [204.0 / 255, 245.0 / 255] {
                                let c = ThemeRGB(r: stop.r * coat + frost * (1 - coat), g: stop.g * coat + frost * (1 - coat), b: stop.b * coat + frost * (1 - coat))
                                #expect(ratio(title(theme, on: c, dark: resolved.isDark), c) >= 4.5, "\(look.name) \(shade) frosted dark=\(dark)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func aShadeKeepsItsColourAndIsSaved() throws {
        var mint = try #require(AlborColorway.named("mint")).theme
        let designed = mint.resolve(systemDark: true).stops
        mint.shade = 2
        #expect(mint.colorway == "mint" && mint.resolve(systemDark: true).stops != designed)
        let back = try JSONDecoder().decode(SpaceTheme.self, from: JSONEncoder().encode(mint))
        #expect(back == mint)
        mint.pickOwn(SpaceTheme.Point(hue: 20, saturation: 0.8))
        #expect(mint.colorway == nil && mint.shade == nil && mint.second == nil)
    }

    @Test func glassKeepsTheColour() {
        let sky = AlborColorway.named("sky")!.theme
        #expect(sky.alborTint(0.1, liquid: true, systemDark: false) == 0.8)
        #expect(sky.alborTint(0.95, liquid: true, systemDark: false) == 0.95)
    }
}
