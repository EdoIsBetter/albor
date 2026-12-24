// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPaperWidgets.swift
//  Albor
//
//  The new tab's widgets drawn on the page itself (owner, 6 Dec 2026: the look of round 1's corners,
//  docs/albor/sketches/widgets-place.html, option B): no cards, type and line art in the page's ink,
//  the space colour only for what's live (the timer's ring, the next meeting's bar, today's high).
//
//  Type: numbers in SF Pro Rounded Light, 46 for the time and the temperature, 28 for the timer and
//  the countdown; captions 12/500 secondary; the forecast row 11/500 days over 12/600 temperatures,
//  14 apart, 8 under the caption. The ring is 40 with a 3 line; the meeting's bar 3 × 30, 10 from its
//  text. Each widget lines up with the side of the page it sits on (`align`).
//

import AppKit
import NookDesign
import NookWeb
import SwiftUI
import NookUI

enum AlborPaperAlign {
    case leading, trailing, centre
    var horizontal: HorizontalAlignment { self == .leading ? .leading : self == .trailing ? .trailing : .center }
    var text: TextAlignment { self == .leading ? .leading : self == .trailing ? .trailing : .center }
    var frame: Alignment { self == .leading ? .leading : self == .trailing ? .trailing : .center }
}

enum AlborPaper {
    static let big: CGFloat = 46
    static let mid: CGFloat = 28
    /// Albor (owner, 19 Dec 2026, Apple: no Light weights at small sizes): Regular at 40 pt and under; lighter only above.
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: size <= 40 ? .regular : .light, design: .rounded).monospacedDigit() }
    static let caption = Font.system(size: 12, weight: .medium)
    static let title = Font.system(size: 13, weight: .semibold)
    static let ring: CGFloat = 40
    static let ringLine: CGFloat = 3

    static func greeting(name: String) -> String {
        let hello: String
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: hello = "Good morning"
        case 12..<18: hello = "Good afternoon"
        default: hello = "Good evening"
        }
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? hello : "\(hello), \(n)"
    }

    static var date: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) }
}

// MARK: - Time

/// The time, large, over a caption (the greeting and the date). It updates each minute.
struct AlborPaperTime: View {
    var size: CGFloat = AlborPaper.big
    var caption: String
    var align: AlborPaperAlign = .leading
    var captionFirst = false
    var onCaptionTap: (() -> Void)? = nil

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: align.horizontal, spacing: captionFirst ? 0 : 2) {
                if captionFirst { captionText }
                Text(context.date, format: .dateTime.hour().minute())
                    .font(AlborPaper.number(size))
                if !captionFirst { captionText }
            }
        }
    }

    private var captionText: some View {
        Text(caption)
            .font(AlborPaper.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(align.text)
            .onTapGesture { onCaptionTap?() }
    }
}

// MARK: - Weather

struct AlborPaperWeather: View {
    var align: AlborPaperAlign = .trailing
    var week = true
    @AppStorage(AlborWidgetKeys.city) private var city = ""
    @State private var editing = false
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let weather = AlborWeather.shared
        Group {
            if let now = weather.now {
                VStack(alignment: align.horizontal, spacing: 2) {
                    HStack(spacing: 10) {
                        AlborFlatWeatherIcon(kind: now.kind, size: 34)
                        Text("\(now.temp)°").font(AlborPaper.number(AlborPaper.big))
                    }
                    Text(caption(now)).font(AlborPaper.caption).foregroundStyle(.secondary).lineLimit(1)
                    if week && now.days.count > 1 {
                        let days = Array(now.days.dropFirst().prefix(5))
                        let warmest = days.map(\.high).max()
                        HStack(spacing: 14) {
                            ForEach(days) { day in
                                VStack(spacing: 2) {
                                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                    Text("\(day.high)°")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(day.high == warmest ? AnyShapeStyle(tint.map { NookDesign.Surface.readable($0) } ?? .primary) : AnyShapeStyle(.primary))
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            } else {
                VStack(alignment: align.horizontal, spacing: 2) {
                    HStack(spacing: 10) {
                        AlborFlatWeatherIcon(kind: .cloudy, size: 34).opacity(0.5)
                        Text("—°").font(AlborPaper.number(AlborPaper.big)).foregroundStyle(.tertiary)
                    }
                    Text(city.isEmpty ? "Click to choose a city" : (weather.problem ?? "Loading weather…"))
                        .font(AlborPaper.caption).foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = true }
        .popover(isPresented: $editing, arrowEdge: .bottom) { AlborWeatherCityEditor() }
        .help("Click to choose a city")
        .task(id: city) { AlborWeather.shared.refresh() }
    }

    private func caption(_ now: AlborWeatherNow) -> String {
        var parts = [now.city, now.kind.name]
        if let today = now.days.first { parts.append("H \(today.high)° L \(today.low)°") }
        return parts.joined(separator: " · ")
    }
}

/// The weather icon as the layout sketch drew it (newtab-layout.html, owner 6 Dec 2026: "go with the
/// icons you made for the demonstrations"): a flat silhouette in the page's ink at 55%, no colour.
/// Cloudy is the sketch's own cloud path; the other kinds use the matching filled SF Symbol.
struct AlborFlatWeatherIcon: View {
    let kind: AlborWeatherKind
    var size: CGFloat = 34

    var body: some View {
        Group {
            if kind == .cloudy {
                SketchCloud().fill(Color.primary.opacity(0.55))
            } else {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.primary.opacity(0.55))
                    .padding(size * 0.08)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(kind.name)
    }

    private var symbol: String {
        switch kind {
        case .sun: "sun.max.fill"
        case .moon: "moon.fill"
        case .partly: "cloud.sun.fill"
        case .nightcloud: "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .rain: "cloud.rain.fill"
        case .storm: "cloud.bolt.fill"
        case .snow: "cloud.snow.fill"
        case .fog: "cloud.fog.fill"
        }
    }

    /// The sketch's cloud: M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z in a 24 box.
    private struct SketchCloud: Shape {
        func path(in rect: CGRect) -> Path {
            let k = min(rect.width, rect.height) / 24
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
            var p = Path()
            p.move(to: pt(17.5, 19))
            p.addLine(to: pt(9, 19))
            // The big lobe: radius 7, centre (9, 12), from the bottom round to (15.71, 10).
            p.addArc(center: pt(9, 12), radius: 7 * k, startAngle: .degrees(90),
                     endAngle: .degrees(-atan2(2, 6.71) * 180 / .pi), clockwise: false)
            p.addLine(to: pt(17.5, 10))
            // The small lobe: radius 4.5, centre (17.5, 14.5), from the top round to the bottom.
            p.addArc(center: pt(17.5, 14.5), radius: 4.5 * k, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            p.closeSubpath()
            return p
        }
    }
}

// MARK: - Focus

struct AlborPaperFocus: View {
    var align: AlborPaperAlign = .leading
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let focus = AlborFocus.shared
        let running = focus.isActive && !focus.isPaused && !focus.isWaiting
        HStack(spacing: 12) {
            if align == .trailing { label(focus); ring(focus) } else { ring(focus); label(focus) }
        }
        .contentShape(Rectangle())
        .onTapGesture { if focus.isActive { focus.toggle() } else { focus.start() } }
        .help(running ? "Pause" : focus.isActive ? "Resume" : "Start a focus session")
    }

    private func ring(_ focus: AlborFocus) -> some View {
        let isBreak = focus.phase.isBreak
        let colour = isBreak ? AlborFocusColor.blue : (tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? AlborFocusColor.coral)
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: AlborPaper.ringLine)
            Circle()
                .trim(from: 0, to: focus.isActive ? focus.fraction : 1)
                .stroke(focus.isPaused && !focus.isWaiting ? AnyShapeStyle(Color.primary.opacity(0.3)) : AnyShapeStyle(colour),
                        style: StrokeStyle(lineWidth: AlborPaper.ringLine, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(focus.isActive ? 1 : 0.35)
            if !focus.isActive || focus.isPaused {
                AlborIcon(.play, size: 12, filled: true).foregroundStyle(colour)
            }
        }
        .padding(AlborPaper.ringLine / 2)
        .frame(width: AlborPaper.ring, height: AlborPaper.ring)
        .animation(.linear(duration: 0.25), value: focus.fraction)
    }

    private func label(_ focus: AlborFocus) -> some View {
        VStack(alignment: align == .trailing ? .trailing : .leading, spacing: 0) {
            Text(focus.timeLabel)
                .font(AlborPaper.number(AlborPaper.mid))
                .contentTransition(.numericText(countsDown: true))
            Text(focus.isActive
                 ? (focus.phase.isBreak ? focus.phaseTitle : "Focus · \(focus.session) of \(AlborFocus.sessionsPerSet)")
                 : "Focus · click to start")
                .font(AlborPaper.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Next meeting

struct AlborPaperNext: View {
    var align: AlborPaperAlign = .trailing
    var open: (URL) -> Void
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let agenda = AlborAgenda.shared
        let next = agenda.events.first { !$0.isAllDay } ?? agenda.events.first
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5).fill(tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? Color.accentColor).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 0) {
                if !agenda.eventsAllowed {
                    Text("Calendar").font(AlborPaper.title)
                    Button("Allow Calendar Access") { agenda.requestAccess() }
                        .buttonStyle(.link).font(AlborPaper.caption)
                } else if let next {
                    HStack(spacing: 8) {
                        Text(next.title).font(AlborPaper.title).lineLimit(1)
                        if let url = next.joinURL, agenda.upcoming?.id == next.id {
                            Button("Join") { open(url) }.buttonStyle(.link).font(AlborPaper.caption)
                        }
                    }
                    Text(when(next)).font(AlborPaper.caption).foregroundStyle(.secondary)
                } else {
                    Text("Nothing else today").font(AlborPaper.title)
                    Text("Calendar").font(AlborPaper.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 240, alignment: .leading)
        }
        .fixedSize()
    }

    private func when(_ e: AlborAgendaEvent) -> String {
        if e.isAllDay { return "All day" }
        let time = e.start.formatted(.dateTime.hour().minute())
        let minutes = Int(e.start.timeIntervalSinceNow / 60)
        if minutes <= 0 { return "\(time) · now" }
        if minutes < 60 { return "\(time) · in \(minutes) min" }
        return time
    }
}

// MARK: - Countdown

struct AlborPaperCountdown: View {
    var align: AlborPaperAlign = .leading
    @State private var editing = false
    @AppStorage(AlborWidgetKeys.countdownDate) private var stamp = 0.0
    @AppStorage(AlborWidgetKeys.countdownTitle) private var titleValue = ""

    var body: some View {
        let _ = (stamp, titleValue)
        let left = AlborCountdown.daysLeft
        VStack(alignment: align.horizontal, spacing: 0) {
            Text(left == 0 ? "Today" : "\(left)").font(AlborPaper.number(AlborPaper.mid))
            Text(left == 0 ? AlborCountdown.title : "\(left == 1 ? "day" : "days") to \(AlborCountdown.title)")
                .font(AlborPaper.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = true }
        .popover(isPresented: $editing, arrowEdge: .bottom) { AlborCountdownEditor() }
        .help("Click to change the countdown")
    }
}

// MARK: - Continue reading

struct AlborPaperReading: View {
    var align: AlborPaperAlign = .leading
    var open: (URL) -> Void

    var body: some View {
        let items = AlborReading.shared.items
        VStack(alignment: align.horizontal, spacing: 4) {
            Text("Continue reading").font(AlborPaper.caption).foregroundStyle(.secondary)
            if items.isEmpty {
                Text("Pages you read today show up here").font(AlborPaper.caption).foregroundStyle(.tertiary)
            } else {
                ForEach(items) { item in
                    AlborReadingRow(url: item.url, title: item.title, trailing: align == .trailing) { open(item.url) }
                }
            }
        }
    }
}

/// One page in Continue reading (owner, 7 Dec 2026: make it clear it's clickable): the site's icon,
/// the title, and on hover a faint fill, an arrow (just outside the row) and the hand pointer. The
/// fill reaches 6 past the text on each side, so the text still lines up with the caption above.
private struct AlborReadingRow: View {
    let url: URL
    let title: String
    /// On the right of the page the arrow sits before the icon, so the titles keep the right edge.
    var trailing = false
    let action: () -> Void
    @State private var hovering = false
    @State private var icon: NSImage?

    static let icon: CGFloat = 14
    static let iconGap: CGFloat = 8
    static let pad: CGFloat = 6

    var body: some View {
        Button(action: action) {
            HStack(spacing: Self.iconGap) {
                Group {
                    if let icon { Image(nsImage: icon).resizable().scaledToFit() }
                    else { Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(.secondary) }
                }
                .frame(width: Self.icon, height: Self.icon)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: 260, alignment: .leading)
            // The arrow is drawn outside the row's size, so showing it moves nothing.
            .overlay(alignment: trailing ? .leading : .trailing) {
                AlborIcon(.arrowUpRight, size: 11)
                    .foregroundStyle(.secondary)
                    .opacity(hovering ? 1 : 0)
                    .offset(x: trailing ? -14 : 14)
            }
            .padding(.horizontal, Self.pad)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering ? 0.06 : 0)))
            .padding(.horizontal, -Self.pad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onDisappear { if hovering { NSCursor.pop() } }
        .animation(NookDesign.Motion.quick, value: hovering)
        .help(url.absoluteString)
        .task(id: url) {
            icon = await FaviconCache.shared.cachedImage(forPage: url)
        }
    }
}

// MARK: - The widgets in slots

/// The widgets that take a place on the page (the time has its own place in each layout).
enum AlborPaperWidget: String, CaseIterable {
    case weather, focus, next, countdown, reading

    var enabledKey: String {
        switch self {
        case .weather: AlborWidgetKeys.weather
        case .focus: AlborWidgetKeys.focus
        case .next: AlborWidgetKeys.today
        case .countdown: AlborWidgetKeys.countdown
        case .reading: AlborWidgetKeys.reading
        }
    }

    /// Turned on, in the user's order.
    @MainActor static var shown: [AlborPaperWidget] {
        guard UserDefaults.standard.object(forKey: AlborWidgetKeys.enabled) as? Bool ?? true else { return [] }
        return AlborWidgetOrder.load().filter { UserDefaults.standard.bool(forKey: $0.enabledKey) }
    }

    @MainActor @ViewBuilder
    func view(align: AlborPaperAlign, week: Bool = true, open: @escaping (URL) -> Void) -> some View {
        switch self {
        case .weather: AlborPaperWeather(align: align, week: week)
        case .focus: AlborPaperFocus(align: align)
        case .next: AlborPaperNext(align: align, open: open)
        case .countdown: AlborPaperCountdown(align: align)
        case .reading: AlborPaperReading(align: align, open: open)
        }
    }
}

/// The order widgets take the page's places in; dragging one onto another swaps them.
enum AlborWidgetOrder {
    static func load() -> [AlborPaperWidget] {
        let stored = (UserDefaults.standard.string(forKey: AlborWidgetKeys.order) ?? "")
            .split(separator: ",").compactMap { AlborPaperWidget(rawValue: String($0)) }
        // Any widget missing from the stored order goes at the end.
        return stored + AlborPaperWidget.allCases.filter { !stored.contains($0) }
    }

    static func swap(_ a: AlborPaperWidget, _ b: AlborPaperWidget) {
        var list = load()
        guard let i = list.firstIndex(of: a), let j = list.firstIndex(of: b), i != j else { return }
        list.swapAt(i, j)
        UserDefaults.standard.set(list.map(\.rawValue).joined(separator: ","), forKey: AlborWidgetKeys.order)
    }
}
