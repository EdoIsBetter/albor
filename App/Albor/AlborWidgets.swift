// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWidgets.swift
//  Albor
//
//  The new tab widgets, ported from docs/albor/sketches/widgets-7.html and widgets-clock-focus.html
//  (owner, 6 Dec 2026). Tokens are the sketch's:
//   - sizes small 164, medium 344 × 164, large 344; 16 between widgets; padding 16;
//   - corners 20 (widget) → 14 (panel, inset 6) → 8 (chip);
//   - type 11 / 12 / 13 / 15, numbers in SF Rounded Light 40 / 44 / 56;
//   - blue (#2F84E6, dark #4C9BEF) for calendar and clock, coral → gold for time running out.
//  Cards: Liquid Glass, the Albor surface, or none (Customize).
//

import AppKit
import NookDesign
import NookUI
import SwiftUI

// MARK: - Tokens

enum AlborWidgetStyle {
    static let small: CGFloat = 164
    static let medium: CGFloat = 344
    static let gap: CGFloat = 16
    static let padding: CGFloat = 16
    static let radius: CGFloat = 20
    static let panelInset: CGFloat = 6
    static let panelRadius: CGFloat = 14     // 20 − 6
    static let chipRadius: CGFloat = 8       // 14 − 6
    static let row: CGFloat = 44

    static let blue = Color(red: 0x2F / 255, green: 0x84 / 255, blue: 0xE6 / 255)
    static let blueDark = Color(red: 0x4C / 255, green: 0x9B / 255, blue: 0xEF / 255)
    static let coral = Color(red: 0xEC / 255, green: 0x74 / 255, blue: 0x46 / 255)
    static let gold = Color(red: 0xF4 / 255, green: 0xB0 / 255, blue: 0x4B / 255)
    /// The focus timer's and countdown's fill: the space colour, like the toolbar timer.
    @MainActor static var warm: LinearGradient { AlborFocusColor.warm }

    /// Albor (owner, 19 Dec 2026, Apple: no Light weights at small sizes): Regular at 40 pt and under; Light only above.
    static func rounded(_ size: CGFloat, _ weight: Font.Weight? = nil) -> Font {
        .system(size: size, weight: weight ?? (size <= 40 ? .regular : .light), design: .rounded).monospacedDigit()
    }
}

enum AlborWidgetCard: String { case glass, albor, none }

extension EnvironmentValues {
    @Entry var alborWidgetCard: AlborWidgetCard = .glass
}

/// The sketch's light and dark values for ink, panels and the water.
struct AlborWidgetInk {
    let scheme: ColorScheme
    let card: AlborWidgetCard
    var dark: Bool { scheme == .dark }
    var ink: Color { dark ? Color(red: 1, green: 250 / 255, blue: 242 / 255).opacity(0.94) : Color(red: 30 / 255, green: 27 / 255, blue: 23 / 255) }
    var ink2: Color { ink.opacity(dark ? 0.62 : 0.58) }
    var ink3: Color { ink.opacity(dark ? 0.32 : 0.32) }
    var hair: Color { ink.opacity(dark ? 0.1 : 0.08) }
    /// The widgets' accent: the space colour (owner, 6 Dec 2026), else the icon blue.
    @MainActor var blue: Color { AlborAccent.shared.color ?? (dark ? AlborWidgetStyle.blueDark : AlborWidgetStyle.blue) }
    var rain: Color { dark ? Color(red: 124 / 255, green: 196 / 255, blue: 250 / 255) : Color(red: 47 / 255, green: 132 / 255, blue: 230 / 255) }
    var cool: Color { dark ? Color(red: 124 / 255, green: 196 / 255, blue: 250 / 255) : AlborWidgetStyle.blueDark }
    var warm: Color { dark ? Color(red: 0xF0 / 255, green: 0x8A / 255, blue: 0x4B / 255) : AlborWidgetStyle.coral }
    var surface: Color { dark ? Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x26 / 255) : Color.white }   // neutral (owner, 12 Dec 2026)
    var pane: Color {
        switch card {
        case .glass: dark ? .white.opacity(0.05) : .white.opacity(0.2)
        case .albor: ink.opacity(dark ? 0.06 : 0.035)
        case .none: dark ? .black.opacity(0.18) : Color(red: 1, green: 253 / 255, blue: 249 / 255).opacity(0.22)
        }
    }
    var paneEdge: Color {
        switch card {
        case .glass: dark ? .white.opacity(0.07) : .white.opacity(0.35)
        case .albor: ink.opacity(0.08)
        case .none: dark ? .white.opacity(0.06) : .white.opacity(0.28)
        }
    }
}

// MARK: - Shared pieces

private struct AlborWidgetCardModifier: ViewModifier {
    let width: CGFloat
    let height: CGFloat
    @Environment(\.alborWidgetCard) private var card
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: AlborWidgetStyle.radius, style: .continuous)
        content
            .frame(width: width, height: height)
            .clipShape(shape)
            .background { surface(shape) }
            .contentShape(shape)
    }

    @ViewBuilder
    private func surface(_ shape: RoundedRectangle) -> some View {
        switch card {
        case .glass:
            // Glassmorphism (owner, 6 Dec 2026: Liquid Glass made the widgets the brightest thing on
            // the page and a different style from it): the page blurred through a thin frost, toned
            // down so the card is no brighter than the paper, a light top edge fading down the sides.
            if reduceTransparency {
                shape.fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.03))
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(scheme == .dark ? Color.black.opacity(0.10) : Color.black.opacity(0.045)))
                    .overlay(shape.strokeBorder(LinearGradient(
                        colors: scheme == .dark ? [.white.opacity(0.16), .white.opacity(0.04)] : [.white.opacity(0.7), .white.opacity(0.15)],
                        startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            }
        case .albor:
            Color.clear.nookControlSurface(in: shape)
        case .none:
            Color.clear
        }
    }
}

extension View {
    fileprivate func widgetCard(_ width: CGFloat, _ height: CGFloat = AlborWidgetStyle.small) -> some View {
        modifier(AlborWidgetCardModifier(width: width, height: height))
    }
}

/// The sketch's `.pane`: a panel inside a widget, 0.5 pt edge.
private struct Pane: ViewModifier {
    var radius: CGFloat = AlborWidgetStyle.panelRadius
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    func body(content: Content) -> some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(shape.fill(ink.pane)).overlay(shape.strokeBorder(ink.paneEdge, lineWidth: 0.5))
    }
}

extension View {
    fileprivate func pane(_ radius: CGFloat = AlborWidgetStyle.panelRadius) -> some View { modifier(Pane(radius: radius)) }
}

/// 11 semibold header with a 14 Lucide icon, and an optional right side.
private struct WidgetHead: View {
    let icon: [String]?
    let title: String
    var trailing: AnyView? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        HStack(spacing: 6) {
            if let icon { AlborLucideGlyph(icon, size: 14) }
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if let trailing { trailing.font(.system(size: 11, weight: .medium)) }
        }
        .frame(height: 16)
        .foregroundStyle(ink.ink2)
    }
}

/// 28 round button: a panel well, or the warm gradient for the main action.
private struct WidgetRoundButton: View {
    let icon: AlborIconName
    var primary = false
    var breakTime = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        Button(action: action) {
            AlborIcon(icon, size: 12, filled: true)
                .foregroundStyle(primary ? .white : ink.ink)
                .frame(width: 28, height: 28)
                .background {
                    if primary {
                        Circle().fill(breakTime ? AnyShapeStyle(AlborFocusColor.blue) : AnyShapeStyle(AlborWidgetStyle.warm))
                    } else {
                        Circle().fill(AlborButtonFill())
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct Chevron: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        AlborLucideGlyph(AlborLucide.chevronRight, size: 14)
            .foregroundStyle(ink.ink)
            .frame(width: 28, height: 28)
            .background(Circle().fill(AlborButtonFill()))
    }
}

private func hiLo(_ hi: Int, _ lo: Int, ink: AlborWidgetInk, trailing: Bool = false) -> some View {
    VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
        (Text("H ") + Text("\(hi)°").fontWeight(.semibold).foregroundColor(ink.ink))
        (Text("L ") + Text("\(lo)°").fontWeight(.semibold).foregroundColor(ink.ink))
    }
    .font(.system(size: 12, weight: .medium).monospacedDigit())
    .foregroundStyle(ink.ink2)
}

/// Placeholder text when a widget has nothing to show yet.
private struct WidgetNote: View {
    let text: String
    var action: (title: String, run: () -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        VStack(spacing: 8) {
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).multilineTextAlignment(.center)
            if let action {
                Button(action.title, action: action.run).buttonStyle(AlborSecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AlborWidgetStyle.padding)
    }
}

// MARK: - Weather

/// The refined water (round 5): a still pool rising with the chance of rain, from 20% up, with a
/// 1 pt surface line that drifts slowly.
private struct RainWater: View {
    let chance: Int
    let ink: AlborWidgetInk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if chance >= 20 {
            GeometryReader { geo in
                let h = geo.size.height * CGFloat(chance) / 100
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ZStack(alignment: .top) {
                        LinearGradient(colors: [ink.rain.opacity(0.09), ink.rain.opacity(0.20)], startPoint: .top, endPoint: .bottom)
                        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { ctx in
                            let phase = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7) / 7
                            Canvas { gc, size in
                                var line = Path()
                                let w = size.width, shift = CGFloat(phase) * w
                                line.move(to: CGPoint(x: -shift, y: 2))
                                for i in 0..<8 {
                                    let x0 = -shift + CGFloat(i) * w / 4
                                    line.addQuadCurve(to: CGPoint(x: x0 + w / 4, y: 2),
                                                      control: CGPoint(x: x0 + w / 8, y: i % 2 == 0 ? 1 : 3))
                                }
                                gc.stroke(line, with: .color(ink.rain.opacity(0.55)), lineWidth: 1)
                            }
                            .frame(height: 4)
                            .offset(y: -2)
                        }
                    }
                    .frame(height: h)
                }
            }
        }
    }
}

struct AlborWeatherWidget: View {
    let size: String   // small, medium, large
    let open: (URL) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    @State private var weather = AlborWeather.shared
    @AppStorage(AlborWidgetKeys.city) private var city = ""
    @AppStorage(AlborWidgetKeys.useLocation) private var useLocation = false
    @State private var editing = false

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        Group {
            if let now = weather.now, useLocation || !city.trimmingCharacters(in: .whitespaces).isEmpty {
                switch size {
                case "small": small(now, ink)
                case "large": large(now, ink)
                default: medium(now, ink)
                }
            } else {
                WidgetNote(text: !useLocation && city.trimmingCharacters(in: .whitespaces).isEmpty ? "Click to choose a place."
                                                                                    : weather.problem ?? "Loading the weather…")
            }
        }
        .foregroundStyle(ink.ink)
        .widgetCard(size == "small" ? AlborWidgetStyle.small : AlborWidgetStyle.medium,
                    size == "large" ? AlborWidgetStyle.medium : AlborWidgetStyle.small)
        // The city is set on the widget itself (Customize, option B).
        .onTapGesture { editing = true }
        .popover(isPresented: $editing, arrowEdge: .bottom) { AlborWeatherCityEditor(open: open) }
        .help("Click to change the place")
        .task(id: "\(useLocation)|\(city)") { weather.refresh() }
    }

    private func medium(_ now: AlborWeatherNow, _ ink: AlborWidgetInk) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                AlborWeatherIcon(kind: now.kind, size: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text(now.city).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(now.kind.name).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(now.temp)°").font(AlborWidgetStyle.rounded(44)).padding(.trailing, 4)
                if let today = now.days.first { hiLo(today.high, today.low, ink: ink) }
            }
            .frame(height: 44)
            HStack(spacing: 4) {
                ForEach(Array(now.days.prefix(6).enumerated()), id: \.offset) { i, day in
                    VStack {
                        Text(i == 0 ? "Now" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2)
                        Spacer(minLength: 0)
                        AlborWeatherIcon(kind: i == 0 ? now.kind : day.kind, size: 20)
                        Spacer(minLength: 0)
                        Text("\(i == 0 ? now.temp : day.high)°").font(.system(size: 12, weight: .semibold).monospacedDigit())
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { RainWater(chance: day.rain, ink: ink) }
                    .background { if i == 0 { Capsule().fill(ink.pane).overlay(Capsule().strokeBorder(ink.paneEdge, lineWidth: 0.5)) } }
                    .clipShape(Capsule())
                    .help(day.rain > 0 ? "\(day.rain)% chance of rain" : "")
                }
            }
        }
        .padding(AlborWidgetStyle.padding)
    }

    private func small(_ now: AlborWeatherNow, _ ink: AlborWidgetInk) -> some View {
        let wet = [.rain, .storm, .snow].contains(now.kind)
        return VStack {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(now.city).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(now.kind.name).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // 64, tucked 6 into the corner (owner: "the icons can be much bigger").
                AlborWeatherIcon(kind: now.kind, size: 64).padding(.top, -6).padding(.trailing, -6)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                Text("\(now.temp)°").font(AlborWidgetStyle.rounded(40))
                Spacer(minLength: 0)
                if wet {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(now.rainNow)%").fontWeight(.semibold).foregroundStyle(ink.rain)
                        Text("rain")
                    }
                    .font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(ink.ink2)
                } else if let today = now.days.first {
                    hiLo(today.high, today.low, ink: ink)
                }
            }
        }
        .padding(AlborWidgetStyle.padding)
    }

    private func large(_ now: AlborWeatherNow, _ ink: AlborWidgetInk) -> some View {
        let lows = now.days.prefix(7).map(\.low), highs = now.days.prefix(7).map(\.high)
        let lo = Double(lows.min() ?? 0), hi = Double(max((highs.max() ?? 1), (lows.min() ?? 0) + 1))
        let time = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute()
        return VStack(spacing: AlborWidgetStyle.panelInset) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    AlborWeatherIcon(kind: now.kind, size: 56)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(now.city).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text("\(now.kind.name) · feels \(now.feels)°").font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(now.temp)°").font(AlborWidgetStyle.rounded(56))
                }
                if let rise = now.sunrise, let set = now.sunset {
                    let mins = Int(set.timeIntervalSince(rise) / 60)
                    HStack(spacing: 8) {
                        AlborLucideGlyph(AlborLucide.sunrise, size: 14)
                        Text(rise.formatted(time)).fontWeight(.semibold).foregroundStyle(ink.ink)
                        dashed(ink)
                        Text("\(mins / 60) h \(mins % 60) m")
                        dashed(ink)
                        Text(set.formatted(time)).fontWeight(.semibold).foregroundStyle(ink.ink)
                        AlborLucideGlyph(AlborLucide.sunset, size: 14)
                    }
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink.ink2)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .pane(AlborWidgetStyle.chipRadius)
                }
            }
            .padding(12)
            .pane()
            HStack(spacing: 8) {
                stat("Rain", "\(now.rainNow)%", ink)
                stat("Humidity", "\(now.humidity)%", ink)
                stat("Wind", "\(now.wind) km/h", ink)
            }
            .padding(.horizontal, 12).padding(.vertical, 2)
            HStack(spacing: 2) {
                ForEach(Array(now.days.prefix(7).enumerated()), id: \.offset) { i, day in
                    VStack {
                        Text(i == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2).lineLimit(1)
                        Spacer(minLength: 0)
                        AlborWeatherIcon(kind: day.kind, size: 22)
                        Spacer(minLength: 0)
                        Text("\(day.high)°").font(.system(size: 12, weight: .semibold).monospacedDigit())
                        tempBar(lo: lo, hi: hi, day: day, ink: ink)
                        Text("\(day.low)°").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(ink.ink3)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if i == 0 { RoundedRectangle(cornerRadius: AlborWidgetStyle.panelRadius, style: .continuous).fill(ink.pane) } }
                }
            }
        }
        .padding(AlborWidgetStyle.panelInset)
    }

    private func dashed(_ ink: AlborWidgetInk) -> some View {
        Line().stroke(ink.hair, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1).frame(maxWidth: .infinity)
    }

    private func stat(_ title: String, _ value: String, _ ink: AlborWidgetInk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2)
            Text(value).font(.system(size: 13, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A 4 × 28 track; the day's range is filled from cool to warm.
    private func tempBar(lo: Double, hi: Double, day: AlborWeatherDay, ink: AlborWidgetInk) -> some View {
        let top = 1 - (Double(day.high) - lo) / (hi - lo), bottom = (Double(day.low) - lo) / (hi - lo)
        return Capsule().fill(ink.hair).frame(width: 4, height: 28)
            .overlay(alignment: .top) {
                Capsule().fill(LinearGradient(colors: [ink.warm, ink.cool], startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: max(4, 28 * (1 - top - bottom)))
                    .offset(y: 28 * top)
            }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: rect.minX, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)); return p
    }
}

// MARK: - Clocks

/// Square analogue clock. A: ticks only. C: all twelve numerals.
struct AlborClockWidget: View {
    let style: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        let numerals = style == "C"
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Canvas { gc, _ in
                let c = CGPoint(x: 82, y: 82)
                for i in 0..<60 {
                    let a = Double(i) * .pi / 30, hr = i % 5 == 0
                    let r1 = 72.0, r2 = hr ? (numerals ? 66.0 : 62.0) : 68.0
                    var t = Path()
                    t.move(to: CGPoint(x: c.x + sin(a) * r1, y: c.y - cos(a) * r1))
                    t.addLine(to: CGPoint(x: c.x + sin(a) * r2, y: c.y - cos(a) * r2))
                    gc.stroke(t, with: .color(hr ? ink.ink3 : ink.hair), style: StrokeStyle(lineWidth: hr ? 2 : 1, lineCap: .round))
                }
                if numerals {
                    for n in 1...12 {
                        let a = Double(n % 12) * .pi / 6
                        gc.draw(Text("\(n)").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundColor(ink.ink),
                                at: CGPoint(x: c.x + sin(a) * 55, y: c.y - cos(a) * 55))
                    }
                }
                let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: context.date)
                let s = Double(comps.second ?? 0), m = Double(comps.minute ?? 0) + s / 60, h = Double((comps.hour ?? 0) % 12) + m / 60
                let mY: CGFloat = numerals ? 32 : 24, hY: CGFloat = numerals ? 50 : 46
                func hand(_ angle: Double, x: CGFloat, w: CGFloat, top: CGFloat, bottom: CGFloat, color: Color) {
                    var g = gc
                    g.translateBy(x: c.x, y: c.y)
                    g.rotate(by: .radians(angle))
                    g.translateBy(x: -c.x, y: -c.y)
                    g.fill(Path(roundedRect: CGRect(x: x, y: top, width: w, height: bottom - top), cornerRadius: w / 2), with: .color(color))
                }
                hand(h * .pi / 6, x: 80.25, w: 3.5, top: hY, bottom: 86, color: ink.ink)
                hand(m * .pi / 30, x: 80.75, w: 2.5, top: mY, bottom: 86, color: ink.ink)
                hand(s * .pi / 30, x: 81.4, w: 1.2, top: mY - 6, bottom: 94, color: ink.blue)
                let pin = Path(ellipseIn: CGRect(x: 77.5, y: 77.5, width: 9, height: 9))
                gc.fill(pin, with: .color(ink.surface))
                gc.stroke(pin, with: .color(ink.ink), lineWidth: 1.5)
            }
        }
        .widgetCard(AlborWidgetStyle.small)
        .accessibilityLabel("Clock")
    }
}

/// Square digital clock. A: stacked, blue minutes, date. B: one line plus a seconds ruler.
/// C: poster, bold hours over light minutes.
struct AlborDigitalWidget: View {
    let style: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let d = context.date
            let hh = d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted))), mm = d.formatted(.dateTime.minute(.twoDigits))
            let ss = Calendar.current.component(.second, from: d)
            Group {
                switch style {
                case "B":
                    VStack(alignment: .leading) {
                        WidgetHead(icon: AlborLucide.clock, title: Self.place, trailing: AnyView(Text(String(format: "%02d", ss)).monospacedDigit()))
                        Spacer(minLength: 0)
                        Text("\(hh):\(mm)").font(AlborWidgetStyle.rounded(52))
                        Spacer(minLength: 0)
                        Canvas { gc, _ in
                            for i in 0..<60 {
                                let x = CGFloat(i) * 2.2 + 1
                                var l = Path(); l.move(to: CGPoint(x: x, y: i % 5 == 0 ? 0 : 4)); l.addLine(to: CGPoint(x: x, y: 12))
                                gc.stroke(l, with: .color(i <= ss ? (i == ss ? ink.blue : ink.ink3) : ink.hair), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                            }
                        }
                        .frame(width: 132, height: 12)
                    }
                    .padding(AlborWidgetStyle.padding)
                case "C":
                    ZStack(alignment: .topTrailing) {
                        VStack(alignment: .leading, spacing: -12) {
                            Text(hh).font(.system(size: 76, weight: .semibold, design: .rounded).monospacedDigit()).kerning(-3)
                            Text(mm).font(.system(size: 76, weight: .ultraLight, design: .rounded).monospacedDigit()).kerning(-3)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        Text(String(format: "%02d", ss)).font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(ink.blue).padding(16)
                    }
                default:
                    VStack(spacing: -4) {
                        Text(d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2).padding(.bottom, 6)
                        Text(hh).font(AlborWidgetStyle.rounded(60))
                        Text(mm).font(AlborWidgetStyle.rounded(60)).foregroundStyle(ink.blue)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .foregroundStyle(ink.ink)
        }
        .widgetCard(AlborWidgetStyle.small)
    }

    /// The time zone's city, as "Amsterdam".
    static var place: String {
        TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "Local time"
    }
}

// MARK: - Focus

/// The new tab focus timer, driving the same session as the toolbar. A: a full draining ring.
/// B: big number and bar, sessions as dots. C: the icon sun sets as the session runs out.
struct AlborFocusWidget: View {
    let style: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        let focus = AlborFocus.shared
        let frac = focus.isActive ? focus.fraction : 1
        let isBreak = focus.phase.isBreak
        Group {
            switch style {
            case "B": styleB(focus, frac, isBreak, ink)
            case "C": styleC(focus, frac, isBreak, ink)
            default: styleA(focus, frac, isBreak, ink)
            }
        }
        .foregroundStyle(ink.ink)
        .widgetCard(AlborWidgetStyle.small)
    }

    private func title(_ focus: AlborFocus) -> String {
        focus.phase.isBreak ? focus.phaseTitle : "Focus · \(focus.session) of \(AlborFocus.sessionsPerSet)"
    }

    private func playButton(_ focus: AlborFocus, _ isBreak: Bool) -> some View {
        let running = focus.isActive && !focus.isPaused && !focus.isWaiting
        return WidgetRoundButton(icon: running ? .pause : .play, primary: true, breakTime: isBreak) {
            if focus.isActive { focus.toggle() } else { focus.start() }
        }
        .help(running ? "Pause" : focus.isActive ? "Resume" : "Start a focus session")
    }

    private func pips(_ focus: AlborFocus, _ ink: AlborWidgetInk) -> some View {
        let done = focus.phase == .focus ? focus.session - 1 : (focus.isActive ? focus.session : 0)
        return HStack(spacing: 4) {
            ForEach(0..<AlborFocus.sessionsPerSet, id: \.self) { i in
                Circle().fill(i < done ? AnyShapeStyle(AlborWidgetStyle.warm) : AnyShapeStyle(ink.hair)).frame(width: 6, height: 6)
            }
        }
    }

    private func styleA(_ focus: AlborFocus, _ frac: Double, _ isBreak: Bool, _ ink: AlborWidgetInk) -> some View {
        ZStack {
            Canvas { gc, _ in
                let c = CGPoint(x: 82, y: 82), R = 72.0, lit = Int((frac * 60).rounded(.up))
                let warm = GraphicsContext.Shading.linearGradient(Gradient(colors: [AlborFocusColor.coral, AlborFocusColor.gold]),
                                                                    startPoint: CGPoint(x: 26, y: 140), endPoint: CGPoint(x: 138, y: 40))
                for i in 0..<60 {
                    let a = Double(i) * .pi / 30, major = i % 5 == 0, r2 = R - (major ? 8 : 5)
                    var t = Path()
                    t.move(to: CGPoint(x: c.x + sin(a) * R, y: c.y - cos(a) * R))
                    t.addLine(to: CGPoint(x: c.x + sin(a) * r2, y: c.y - cos(a) * r2))
                    let shading: GraphicsContext.Shading = i < lit ? (isBreak ? .color(AlborFocusColor.blue) : warm) : .color(ink.hair)
                    gc.stroke(t, with: shading, style: StrokeStyle(lineWidth: major ? 2 : 1.5, lineCap: .round))
                }
            }
            VStack(spacing: 4) {
                Text(title(focus)).font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2)
                Text(focus.timeLabel).font(AlborWidgetStyle.rounded(34)).contentTransition(.numericText(countsDown: true))
                playButton(focus, isBreak).padding(.top, 4)
            }
        }
    }

    private func styleB(_ focus: AlborFocus, _ frac: Double, _ isBreak: Bool, _ ink: AlborWidgetInk) -> some View {
        VStack(alignment: .leading) {
            WidgetHead(icon: AlborLucide.timer, title: focus.phase.isBreak ? focus.phaseTitle : "Focus", trailing: AnyView(pips(focus, ink)))
            Spacer(minLength: 0)
            Text(focus.timeLabel).font(AlborWidgetStyle.rounded(44)).contentTransition(.numericText(countsDown: true))
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                GeometryReader { geo in
                    Capsule().fill(ink.hair)
                        .overlay(alignment: .leading) {
                            Capsule().fill(isBreak ? AnyShapeStyle(AlborFocusColor.blue) : AnyShapeStyle(AlborWidgetStyle.warm))
                                .frame(width: max(6, geo.size.width * frac))
                        }
                }
                .frame(height: 6)
                playButton(focus, isBreak)
            }
        }
        .padding(AlborWidgetStyle.padding)
    }

    private func styleC(_ focus: AlborFocus, _ frac: Double, _ isBreak: Bool, _ ink: AlborWidgetInk) -> some View {
        ZStack {
            Canvas { gc, _ in
                let cy = 70 + (1 - frac) * 62
                gc.drawLayer { sky in
                    sky.clip(to: Path(CGRect(x: 0, y: 0, width: 164, height: 104)))
                    sky.drawLayer { glow in
                        glow.addFilter(.blur(radius: 10))
                        glow.opacity = 0.28
                        glow.fill(Path(ellipseIn: CGRect(x: 42, y: cy - 40, width: 80, height: 80)), with: .color(AlborFocusColor.gold))
                    }
                    sky.fill(Path(ellipseIn: CGRect(x: 56, y: cy - 26, width: 52, height: 52)),
                             with: .linearGradient(Gradient(stops: [.init(color: AlborFocusColor.coral, location: 0.1), .init(color: AlborFocusColor.gold, location: 0.9)]),
                                                   startPoint: CGPoint(x: 56, y: cy - 26), endPoint: CGPoint(x: 108, y: cy + 26)))
                }
                var horizon = Path(); horizon.move(to: CGPoint(x: 16, y: 104)); horizon.addLine(to: CGPoint(x: 148, y: 104))
                gc.stroke(horizon, with: .color(ink.hair), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            VStack {
                WidgetHead(icon: AlborLucide.timer, title: focus.phase.isBreak ? focus.phaseTitle : "Focus", trailing: AnyView(pips(focus, ink)))
                Spacer(minLength: 0)
                HStack {
                    Text(focus.timeLabel).font(AlborWidgetStyle.rounded(34)).contentTransition(.numericText(countsDown: true))
                    Spacer(minLength: 0)
                    playButton(focus, isBreak)
                }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 14)
        }
    }
}

// MARK: - Countdown

struct AlborCountdownWidget: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    @AppStorage(AlborWidgetKeys.countdownTitle) private var title = "Holiday"
    @AppStorage(AlborWidgetKeys.countdownDate) private var date = 0.0
    @State private var editing = false

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        let left = max(0, AlborCountdown.daysLeft)
        let shown = 30, past = shown - min(left, shown)
        VStack(alignment: .leading) {
            WidgetHead(icon: AlborLucide.flag, title: AlborCountdown.title,
                       trailing: AnyView(Text(AlborCountdown.date.formatted(.dateTime.day().month(.abbreviated))).monospacedDigit()))
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(left == 0 ? "Today" : "\(left)").font(AlborWidgetStyle.rounded(40))
                if left > 0 { Text(left == 1 ? "day" : "days").font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2) }
            }
            Spacer(minLength: 0)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 4) {
                ForEach(0..<shown, id: \.self) { i in
                    Circle().fill(i < past ? AnyShapeStyle(ink.hair) : AnyShapeStyle(AlborWidgetStyle.warm)).aspectRatio(1, contentMode: .fit)
                }
            }
        }
        .foregroundStyle(ink.ink)
        .padding(AlborWidgetStyle.padding)
        .widgetCard(AlborWidgetStyle.small)
        .onTapGesture { editing = true }
        .popover(isPresented: $editing, arrowEdge: .bottom) { AlborCountdownEditor() }
        .help("Click to change the date")
        .id("\(title)\(date)")
    }
}

// MARK: - Today and Up next

private struct EventRow: View {
    let event: AlborAgendaEvent
    let ink: AlborWidgetInk
    let open: (URL) -> Void

    var body: some View {
        Button {
            if let url = event.joinURL { open(url) } else { NSWorkspace.shared.open(URL(string: "ical://")!) }
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 3, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(ink.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if event.joinURL != nil {
                    Text("Join").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(ink.blue))
                } else {
                    Chevron()
                }
            }
            .padding(.leading, 12).padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: AlborWidgetStyle.row, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pane()
    }

    private var detail: String {
        if event.isAllDay { return "All day · \(event.calendar)" }
        let time = event.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
        let mins = Int(event.start.timeIntervalSinceNow / 60)
        if mins <= 0 { return "\(time) · now" }
        return mins < 60 ? "\(time) · in \(mins) min" : "\(time) · \(event.calendar)"
    }
}

private struct ReminderRow: View {
    let reminder: AlborAgendaReminder
    let ink: AlborWidgetInk

    var body: some View {
        HStack(spacing: 12) {
            Button { AlborAgenda.shared.complete(reminder) } label: {
                Circle().strokeBorder(ink.ink3, lineWidth: 1.5).frame(width: 16, height: 16).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Mark as done")
            VStack(alignment: .leading, spacing: 0) {
                Text(reminder.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text("Reminder · today").font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 9).padding(.trailing, 8)
        .frame(maxWidth: .infinity, minHeight: AlborWidgetStyle.row, maxHeight: .infinity)
        .pane()
    }
}

struct AlborTodayWidget: View {
    let size: String   // medium = up next, large = today
    let open: (URL) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    @State private var agenda = AlborAgenda.shared

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        Group {
            if !agenda.eventsAllowed && !agenda.remindersAllowed {
                WidgetNote(text: "See today's events and reminders here. They stay on your Mac.",
                           action: agenda.eventsUndecided ? ("Allow Calendar Access", { agenda.requestAccess() })
                                                          : ("Open Privacy Settings", { Self.openPrivacy() }))
            } else if size == "large" {
                large(ink)
            } else {
                medium(ink)
            }
        }
        .foregroundStyle(ink.ink)
        .widgetCard(AlborWidgetStyle.medium, size == "large" ? AlborWidgetStyle.medium : AlborWidgetStyle.small)
        .onAppear { agenda.reload() }
    }

    static func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    private func medium(_ ink: AlborWidgetInk) -> some View {
        let next = agenda.events.first
        return VStack(spacing: AlborWidgetStyle.panelInset) {
            WidgetHead(icon: AlborLucide.calendar, title: "Up next",
                       trailing: next.map { e in AnyView(Text(Self.relative(e.start)).monospacedDigit()) })
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 2)
            if let next { EventRow(event: next, ink: ink, open: open) }
            if let r = agenda.reminders.first { ReminderRow(reminder: r, ink: ink) }
            if next == nil && agenda.reminders.isEmpty {
                Text("Nothing else today").font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).pane()
            }
        }
        .padding(AlborWidgetStyle.panelInset)
    }

    private func large(_ ink: AlborWidgetInk) -> some View {
        let cal = Calendar.current, now = Date()
        let week = cal.dateInterval(of: .weekOfYear, for: now)!
        let days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: week.start)! }
        let symbols = cal.veryShortWeekdaySymbols
        let first = cal.firstWeekday - 1
        let events = Array(agenda.events.prefix(2)), reminders = Array(agenda.reminders.prefix(4 - events.count).prefix(2))
        return VStack(spacing: AlborWidgetStyle.panelInset) {
            VStack(spacing: 8) {
                HStack {
                    Text(now.formatted(.dateTime.month(.wide))).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(now.formatted(.dateTime.year())).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2)
                }
                .frame(height: 16)
                Grid(horizontalSpacing: 0, verticalSpacing: 4) {
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in
                            Text(symbols[(i + first) % 7]).font(.system(size: 11, weight: .medium)).foregroundStyle(ink.ink2).frame(maxWidth: .infinity)
                        }
                    }
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in
                            let today = cal.isDate(days[i], inSameDayAs: now)
                            Text("\(cal.component(.day, from: days[i]))")
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(today ? .white : ink.ink)
                                .frame(width: 28, height: 28)
                                .background { if today { Circle().fill(ink.blue) } }
                        }
                    }
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in
                            Circle().fill(agenda.weekWithEvents.contains(i) ? ink.blue : .clear).frame(width: 4, height: 4)
                        }
                    }
                }
            }
            .padding(12)
            .pane()
            ForEach(events) { EventRow(event: $0, ink: ink, open: open) }
            ForEach(reminders) { ReminderRow(reminder: $0, ink: ink) }
            if events.isEmpty && reminders.isEmpty {
                Text("Nothing else today").font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).pane()
            }
        }
        .padding(AlborWidgetStyle.panelInset)
    }

    static func relative(_ date: Date) -> String {
        let mins = Int(date.timeIntervalSinceNow / 60)
        if mins <= 0 { return "now" }
        if mins < 60 { return "in \(mins) min" }
        return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }
}

// MARK: - Continue reading

struct AlborReadingWidget: View {
    let open: (URL) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborWidgetCard) private var card
    @State private var reading = AlborReading.shared

    var body: some View {
        let ink = AlborWidgetInk(scheme: scheme, card: card)
        VStack(spacing: AlborWidgetStyle.panelInset) {
            WidgetHead(icon: AlborLucide.book, title: "Continue reading",
                       trailing: reading.items.isEmpty ? nil : AnyView(Text("\(reading.items.count) \(reading.items.count == 1 ? "page" : "pages")")))
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 2)
            if reading.items.isEmpty {
                Text("Pages you read today and closed show up here.")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).pane()
            }
            ForEach(reading.items.prefix(2)) { item in
                Button { open(item.url) } label: {
                    HStack(spacing: 12) {
                        Text(String((item.url.host ?? "?").replacingOccurrences(of: "www.", with: "").prefix(1)).uppercased())
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: AlborWidgetStyle.chipRadius, style: .continuous).fill(Self.tint(item.url.host ?? "")))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text("\((item.url.host ?? "").replacingOccurrences(of: "www.", with: "")) · \(item.visited.formatted(.relative(presentation: .named)))")
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(ink.ink2).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Chevron()
                    }
                    .padding(.leading, 8).padding(.trailing, 8)
                    .frame(maxWidth: .infinity, minHeight: AlborWidgetStyle.row, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pane()
                .help(item.url.absoluteString)
            }
        }
        .foregroundStyle(ink.ink)
        .padding(AlborWidgetStyle.panelInset)
        .widgetCard(AlborWidgetStyle.medium)
    }

    /// A steady colour per site for its letter tile.
    static func tint(_ host: String) -> Color {
        let palette: [Color] = [Color(red: 0.23, green: 0.44, blue: 0.85), Color(red: 0.18, green: 0.18, blue: 0.18), Color(red: 0.31, green: 0.6, blue: 0.42),
                                Color(red: 0.78, green: 0.5, blue: 0.42), Color(red: 0.55, green: 0.42, blue: 0.75), Color(red: 0.85, green: 0.45, blue: 0.27)]
        let sum = host.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return palette[sum % palette.count]
    }
}

// MARK: - Board

/// One widget on the board, with its size for the layout.
struct AlborBoardItem: Identifiable {
    let id: String
    let width: CGFloat
    let height: CGFloat
    let view: AnyView
}

/// Rows of widgets, centred, wrapping at `maxWidth`, 16 apart.
struct AlborWidgetFlow: Layout {
    var maxWidth: CGFloat
    var gap: CGFloat = AlborWidgetStyle.gap
    var rowGap: CGFloat? = nil
    var centred = true

    private func rows(_ subviews: Subviews) -> [[(Int, CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty && x + gap + size.width > maxWidth { rows.append([]); x = 0 }
            x += (rows[rows.count - 1].isEmpty ? 0 : gap) + size.width
            rows[rows.count - 1].append((i, size))
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(subviews)
        let width = r.map { row in row.map(\.1.width).reduce(0, +) + gap * CGFloat(max(0, row.count - 1)) }.max() ?? 0
        let height = r.map { $0.map(\.1.height).max() ?? 0 }.reduce(0, +) + (rowGap ?? gap) * CGFloat(max(0, r.count - 1))
        return CGSize(width: centred ? width : maxWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews) {
            let w = row.map(\.1.width).reduce(0, +) + gap * CGFloat(max(0, row.count - 1))
            var x = centred ? bounds.midX - w / 2 : bounds.minX
            for (i, size) in row {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + gap
            }
            y += (row.map(\.1.height).max() ?? 0) + (rowGap ?? gap)
        }
    }
}

/// The widgets the user turned on, in a fixed order, from Customize's settings.
struct AlborWidgetBoardItems {
    @MainActor
    static func items(open: @escaping (URL) -> Void) -> [AlborBoardItem] {
        let d = UserDefaults.standard
        var list: [AlborBoardItem] = []
        let s = AlborWidgetStyle.small, m = AlborWidgetStyle.medium
        if d.bool(forKey: AlborWidgetKeys.today) {
            let size = d.string(forKey: AlborWidgetKeys.todaySize) ?? "medium"
            list.append(.init(id: "today", width: m, height: size == "large" ? m : s, view: AnyView(AlborTodayWidget(size: size, open: open))))
        }
        if d.bool(forKey: AlborWidgetKeys.weather) {
            let size = d.string(forKey: AlborWidgetKeys.weatherSize) ?? "medium"
            list.append(.init(id: "weather", width: size == "small" ? s : m, height: size == "large" ? m : s, view: AnyView(AlborWeatherWidget(size: size, open: open))))
        }
        if d.bool(forKey: AlborWidgetKeys.clock) {
            list.append(.init(id: "clock", width: s, height: s, view: AnyView(AlborClockWidget(style: d.string(forKey: AlborWidgetKeys.clockStyle) ?? "A"))))
        }
        if d.bool(forKey: AlborWidgetKeys.digital) {
            list.append(.init(id: "digital", width: s, height: s, view: AnyView(AlborDigitalWidget(style: d.string(forKey: AlborWidgetKeys.digitalStyle) ?? "A"))))
        }
        if d.bool(forKey: AlborWidgetKeys.focus) {
            list.append(.init(id: "focus", width: s, height: s, view: AnyView(AlborFocusWidget(style: d.string(forKey: AlborWidgetKeys.focusStyle) ?? "A"))))
        }
        if d.bool(forKey: AlborWidgetKeys.countdown) {
            list.append(.init(id: "countdown", width: s, height: s, view: AnyView(AlborCountdownWidget())))
        }
        if d.bool(forKey: AlborWidgetKeys.reading) {
            list.append(.init(id: "reading", width: m, height: s, view: AnyView(AlborReadingWidget(open: open))))
        }
        return list
    }
}
