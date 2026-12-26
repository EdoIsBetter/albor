// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMovingPicture.swift
//  Albor
//
//  The welcome's small moving pictures (owner, 26 Dec 2026: "refine animations, and motion graphics").
//  Each tells what its choice really does: side tabs keep their names as more open, top tabs squeeze.
//  A picture is a pure function of the seconds since it began, on springs, and every story starts and
//  ends on the same resting frame, so it can stop without a jump. SwiftUI only, so stills can be
//  rendered on their own.
//

import SwiftUI

enum AlborMovingStory: String, CaseIterable {
    case sideTabs, topTabs, link

    /// Seconds for one telling.
    var length: Double {
        switch self {
        case .sideTabs, .topTabs: 8
        case .link: 5.6
        }
    }

    /// The most telling moment, for Reduce Motion; the others rest at 0.
    var still: Double {
        switch self {
        case .sideTabs, .topTabs: 4.2
        case .link: 4
        default: 0
        }
    }
}

struct AlborMovingPicture: View {
    let story: AlborMovingStory
    let tint: Color
    /// Told while true; when it turns false the telling runs to its end and rests.
    var playing = true
    var reduced = false
    /// Fixes the moment, for rendering stills.
    var time: Double?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var began: Date?
    @State private var resting: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: began == nil || scenePhase == .background)) { now in
                let s = time ?? (reduced ? story.still
                    : began.map { max(0, now.date.timeIntervalSince($0)).truncatingRemainder(dividingBy: story.length) } ?? 0)
                AlborMovingFrame(story: story, s: s, w: geo.size.width, h: geo.size.height, tint: tint, dark: scheme == .dark)
            }
        }
        .onChange(of: playing && !reduced, initial: true) { _, on in on ? play() : rest() }
        .onDisappear { resting?.cancel(); began = nil }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func play() {
        resting?.cancel()
        if began == nil { began = Date() }
    }

    private func rest() {
        guard let began else { return }
        let left = story.length - Date().timeIntervalSince(began).truncatingRemainder(dividingBy: story.length)
        resting = Task {
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { self.began = nil }
        }
    }
}

// MARK: - Motion

/// 0 to 1 on a spring let go at `at`: quick to leave, soft to land.
private func go(_ s: Double, _ at: Double, response: Double = 0.5, damping: Double = 0.84) -> Double {
    let t = s - at
    guard t > 0 else { return 0 }
    let omega = 2 * .pi / response, decay = damping * omega
    let ring = omega * (1 - damping * damping).squareRoot()
    return 1 - exp(-decay * t) * (cos(ring * t) + decay / ring * sin(ring * t))
}

/// There at `from`, back at `to`.
private func stay(_ s: Double, _ from: Double, _ to: Double, response: Double = 0.5, damping: Double = 0.84) -> Double {
    go(s, from, response: response, damping: damping) - go(s, to, response: response, damping: 1 - 1e-6)
}

/// A value that moves through stops, each on its own spring.
private func path(_ s: Double, _ start: Double, _ stops: [(at: Double, to: Double)], response: Double = 0.7) -> Double {
    var value = start, last = start
    for stop in stops {
        value += (stop.to - last) * go(s, stop.at, response: response, damping: 0.95)
        last = stop.to
    }
    return value
}

/// A short dip, for a press.
private func press(_ s: Double, _ at: Double) -> Double {
    let t = (s - at) / 0.26
    return t > 0 && t < 1 ? sin(t * .pi) : 0
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

// MARK: - Frame

private struct AlborMovingFrame: View {
    let story: AlborMovingStory
    let s: Double
    let w: CGFloat
    let h: CGFloat
    let tint: Color
    let dark: Bool

    private static let names = ["Recipes", "Flights", "Inbox", "Photos", "Maps", "Music"]
    private static let hues: [Color] = [
        Color(red: 0.87, green: 0.55, blue: 0.30), Color(red: 0.27, green: 0.63, blue: 0.70),
        Color(red: 0.72, green: 0.45, blue: 0.72), Color(red: 0.42, green: 0.66, blue: 0.42),
        Color(red: 0.32, green: 0.56, blue: 0.85), Color(red: 0.86, green: 0.45, blue: 0.47),
    ]

    private var sheet: Color { Color(white: dark ? 0.17 : 1) }
    private var ink: Color { dark ? .white : .black }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: dark ? 0.12 : 1)
            tint.opacity(dark ? 0.42 : 0.3)
            scene
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private var scene: some View {
        switch story {
        case .sideTabs: sideTabs
        case .topTabs: topTabs
        case .link: link
        }
    }

    // MARK: Tabs

    /// Three more tabs open one after another, one is chosen, and they close again.
    private func shown(_ i: Int) -> Double {
        i < 3 ? 1 : stay(s, 0.7 + Double(i - 3) * 0.42, 6.5 + Double(5 - i) * 0.12, damping: 0.8)
    }
    /// Which tab is open, as a position that glides between them.
    private var chosen: Double { path(s, 2, [(0.7, 3), (1.12, 4), (1.54, 5), (2.9, 4), (6.1, 2)], response: 0.4) }
    /// The pages, each over the last as its tab is chosen; at the end the first one again.
    private var openings: [(hue: Int, at: Double)] { [(3, 0.75), (4, 1.17), (5, 1.59), (4, 2.95), (2, 6.15)] }

    @ViewBuilder private func pages(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        page(x: x, y: y, w: w, h: h, hue: 2, bar: true)
        ForEach(Array(openings.enumerated()), id: \.offset) { _, next in
            page(x: x, y: y, w: w, h: h, hue: next.hue, bar: true).opacity(clamp(go(s, next.at, response: 0.3, damping: 0.95)))
        }
    }

    @ViewBuilder private var sideTabs: some View {
        let rail = w * 0.31, row: CGFloat = 16, gap: CGFloat = 3, top: CGFloat = 9
        box(x: 6, y: top + chosen * (row + gap), w: rail - 6, h: row, r: 5, fill: raised).shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        ForEach(0..<6, id: \.self) { i in
            let on = shown(i)
            HStack(spacing: 4) {
                dot(i, 7)
                Text(verbatim: Self.names[i]).font(.system(size: 8, weight: .medium)).foregroundStyle(ink.opacity(0.72))
            }
            .frame(width: rail - 12, height: row, alignment: .leading)
            .offset(x: 12 - 14 * (1 - on), y: top + CGFloat(i) * (row + gap))
            .opacity(clamp(on))
        }
        pages(x: rail + 6, y: 6, w: w - rail - 12, h: h - 12)
    }

    @ViewBuilder private var topTabs: some View {
        let count = (0..<6).reduce(0.0) { $0 + shown($1) }
        let room = w - 12, gap: CGFloat = 3
        let each = min(62, (room - gap * (count - 1)) / count)
        box(x: 6 + chosen * (each + gap), y: 6, w: each, h: 16, r: 5, fill: raised).shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        ForEach(0..<6, id: \.self) { i in
            let on = clamp(shown(i))
            HStack(spacing: 4) {
                dot(i, 7)
                Text(verbatim: Self.names[i]).font(.system(size: 8, weight: .medium)).foregroundStyle(ink.opacity(0.72)).fixedSize()
            }
            .padding(.leading, 6)
            .frame(width: max(0, each - 2), height: 16, alignment: .leading)
            // The name runs out of room, as it does in a full row.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            .offset(x: 6 + CGFloat(i) * (each + gap) + 10 * (1 - on), y: 6)
            .opacity(on)
        }
        pages(x: 6, y: 26, w: w - 12, h: h - 32)
    }

    // MARK: Links

    /// A link pressed in a message opens as a tab beside the others.
    @ViewBuilder private var link: some View {
        let talk = w * 0.3, left = talk + 22, inner = w - left - 10
        let fly = stay(s, 1.35, 5.0, response: 0.62, damping: 0.9), dip = press(s, 1.15)
        // the message
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(sheet)
            box(x: 11, y: 13, w: talk * 0.62, h: 5, r: 2.5, fill: ink.opacity(0.24))
            box(x: 11, y: 25, w: talk * 0.44, h: 5, r: 2.5, fill: ink.opacity(0.24))
            Text(verbatim: "flights.com").font(.system(size: 10, weight: .semibold)).underline().foregroundStyle(dark ? Color(red: 0.55, green: 0.74, blue: 1) : Color(red: 0.13, green: 0.4, blue: 0.75))
                .scaleEffect(1 - 0.08 * dip, anchor: .leading)
                .offset(x: 11, y: 37)
        }
        .frame(width: talk, height: 62, alignment: .topLeading)
        .offset(x: 12, y: h / 2 - 31)
        // the window
        let rowsTop: CGFloat = 26
        box(x: left, y: 10, w: inner, h: h - 20, r: 10, fill: tint.opacity(dark ? 0.6 : 0.36))
        let room = stay(s, 1.6, 5.15, response: 0.45, damping: 0.95)   // a new tab goes right under the open one
        box(x: left + 5, y: rowsTop - 2, w: inner * 0.34 - 9, h: 18, r: 6, fill: raised).opacity(1 - clamp(fly))
        ForEach([0, 2, 3], id: \.self) { i in
            let n = CGFloat([0: 0, 2: 1, 3: 2][i] ?? 0)
            label(i, x: left + 9, y: rowsTop + (n + (i == 0 ? 0 : room)) * 19)
        }
        page(x: left + inner * 0.34, y: 16, w: inner * 0.66 - 6, h: h - 32, hue: 0, bar: true)
        page(x: left + inner * 0.34, y: 16, w: inner * 0.66 - 6, h: h - 32, hue: 1, bar: true).opacity(clamp(stay(s, 1.95, 5.0, response: 0.4, damping: 0.95)))
        // the link on its way, landing under the open tab
        let landX = left + 6, landY = rowsTop + 19 - 2
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(raised).shadow(color: .black.opacity(0.22 * (1 - clamp(go(s, 1.9))) + 0.08), radius: 4, y: 2)
            HStack(spacing: 4) { dot(1, 7); Text(verbatim: "Flights").font(.system(size: 8, weight: .medium)).foregroundStyle(ink.opacity(0.72)) }.padding(.leading, 6)
        }
        .frame(width: inner * 0.34 - 10, height: 18)
        .offset(x: 23 + (landX - 23) * min(fly, 1.02), y: h / 2 + 4 + (landY - h / 2 - 4) * fly - 26 * sin(clamp(fly) * .pi))
        // Gone at once on the way back, or it lies over the link like a ghost (owner, 26 Dec 2026).
        .opacity(clamp((fly - 0.06) * 6) * (1 - clamp(go(s, 5, response: 0.25, damping: 0.98))))
        pointer(x: path(s, talk * 0.95, [(0.4, 48), (2, talk * 0.95)]), y: path(s, h - 24, [(0.4, h / 2 + 11), (2, h - 24)]), dip: dip)
    }

    // MARK: Pieces

    private var raised: Color { Color(white: dark ? 0.34 : 1) }

    private func dot(_ i: Int, _ size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).fill(Self.hues[i]).frame(width: size, height: size)
    }

    private func label(_ i: Int, x: CGFloat, y: CGFloat) -> some View {
        HStack(spacing: 4) {
            dot(i, 7)
            Text(verbatim: Self.names[i]).font(.system(size: 8, weight: .medium)).foregroundStyle(ink.opacity(0.72)).fixedSize()
        }
        .frame(height: 14).offset(x: x, y: y)
    }

    private func box(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat, fill: Color) -> some View {
        RoundedRectangle(cornerRadius: r, style: .continuous).fill(fill)
            .frame(width: max(0, w), height: max(0, h)).offset(x: x, y: y)
    }

    /// A web page: its picture in the site's colour, then its words.
    private func page(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, hue: Int, bar: Bool = false, scroll: CGFloat = 0) -> some View {
        let head: CGFloat = bar ? 11 : 0
        return ZStack(alignment: .topLeading) {
            sheet
            pageBody(w: max(0, w), h: h - head, hue: hue).offset(y: head - scroll)
            if bar {   // the toolbar: reload, the address, ⋯
                sheet.overlay(ink.opacity(0.05)).frame(width: max(0, w), height: head)
                Circle().strokeBorder(ink.opacity(0.4), lineWidth: 1).frame(width: 5, height: 5).offset(x: 6, y: 3)
                Capsule().fill(ink.opacity(0.22)).frame(width: max(0, min(46, w * 0.4)), height: 3).offset(x: 15, y: 4)
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(ink.opacity(0.4)).frame(width: 1.5, height: 1.5).offset(x: w - 13 + CGFloat(i) * 2.8, y: 4.8)
                }
            }
        }
        .frame(width: max(0, w), height: max(0, h), alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .offset(x: x, y: y)
    }

    private func pageBody(w: CGFloat, h: CGFloat, hue: Int) -> some View {
        let pad = min(10, max(5, w * 0.07)), hero = h * 0.46
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [Self.hues[hue].opacity(0.32), Self.hues[hue].opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: max(0, w - pad * 2), height: max(0, hero)).offset(x: pad, y: pad)
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(ink.opacity(i == 0 ? 0.3 : 0.13))
                    .frame(width: max(0, (w - pad * 2) * [0.52, 0.94, 0.86, 0.7][i]), height: i == 0 ? 5 : 3.5)
                    .offset(x: pad, y: pad + hero + 8 + CGFloat(i) * 9)
            }
        }
    }

    private func pointer(x: CGFloat, y: CGFloat, dip: Double = 0) -> some View {
        ZStack {
            AlborPointerShape().fill(Color(white: 0.1))
            AlborPointerShape().stroke(.white, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
        }
        .frame(width: 14, height: 14)
        .scaleEffect(1 - 0.18 * dip, anchor: .topLeading)
        .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
        .offset(x: x - 2.5, y: y - 1.6)
    }
}

/// The Mac's arrow, drawn in a 22-unit box.
struct AlborPointerShape: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(4, 2.5), (4, 17.5), (8, 13.8), (10.6, 19.6), (13.3, 18.4), (10.7, 12.7), (16.3, 12.7)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0 * rect.width / 22, y: $0.1 * rect.height / 22) })
        path.closeSubpath()
        return path
    }
}
