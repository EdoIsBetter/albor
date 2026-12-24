// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGlanceChip.swift
//  Albor
//
//  One glance beside the focus timer while you browse (docs/albor/sketches/widgets-reach.html §6),
//  only when it matters and one at a time, in this order:
//   1. a meeting starting within 15 minutes (or begun less than 10 ago), with Join for a call link;
//   2. rain starting within the hour, for the weather widget's city;
//   3. the countdown's day.
//  Each can be switched off in Customize › While browsing. Plain like the timer: no box until hovered.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct AlborGlanceChip: View {
    var height: CGFloat = 28
    /// Light or dark as the bar it sits on, which takes the page's colour; nil follows the window.
    var barScheme: ColorScheme? = nil
    @Environment(\.colorScheme) private var windowScheme
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @AppStorage(AlborWidgetKeys.chipMeeting) private var meetingOn = true
    @AppStorage(AlborWidgetKeys.chipRain) private var rainOn = true
    @AppStorage(AlborWidgetKeys.chipCountdown) private var countdownOn = true
    @AppStorage(AlborWidgetKeys.countdownTitle) private var countdownTitle = "Holiday"
    @AppStorage(AlborWidgetKeys.countdownDate) private var countdownDate = 0.0
    @State private var agenda = AlborAgenda.shared
    @State private var weather = AlborWeather.shared

    var body: some View {
        // Re-checked every 30 s, so "in 8 min" stays true and the chip leaves when it's over.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            content
        }
        .onAppear { if rainOn { weather.refresh() } }
    }

    private func open(_ url: URL) {
        _ = browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
    }

    @ViewBuilder
    private var content: some View {
        if meetingOn, let event = agenda.upcoming {
            chip(help: event.joinURL != nil ? "Join \(event.title)" : event.title, action: {
                if let url = event.joinURL { open(url) } else { NSWorkspace.shared.open(URL(string: "ical://")!) }
            }) {
                RoundedRectangle(cornerRadius: 1.5).fill(event.color).frame(width: 3, height: 14)
                Text(event.title).font(NookDesign.Font.secondary.weight(.semibold)).lineLimit(1).frame(maxWidth: 160, alignment: .leading)
                Text(AlborTodayWidget.relative(event.start)).font(NookDesign.Font.secondary.monospacedDigit()).foregroundStyle(.secondary)
                if event.joinURL != nil {
                    Text("Join").font(NookDesign.Font.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).frame(height: 20)
                        .background(Capsule().fill(AlborWidgetStyle.blue))
                }
            }
        } else if rainOn, let starts = weather.now?.rainStarts, starts > Date() {
            let mins = max(1, Int(starts.timeIntervalSinceNow / 60))
            chip(help: "Rain expected in \(weather.now?.city ?? "your city") in about \(mins) minutes", action: nil) {
                AlborFlatWeatherIcon(kind: .rain, size: 18)
                Text("Rain in \(mins) min").font(NookDesign.Font.secondary.weight(.semibold).monospacedDigit())
            }
        } else if countdownOn, countdownDate > 0, AlborCountdown.daysLeft == 0 {
            chip(help: "\(AlborCountdown.title) is today", action: nil) {
                AlborLucideGlyph(AlborLucide.flag, size: 14).foregroundStyle(AlborWidgetStyle.coral)
                Text("\(AlborCountdown.title) today").font(NookDesign.Font.secondary.weight(.semibold)).lineLimit(1)
            }
        }
    }

    private func chip<Label: View>(help: String, action: (() -> Void)?, @ViewBuilder label: () -> Label) -> some View {
        Button { action?() } label: {
            HStack(spacing: NookDesign.Spacing.sm) { label() }
                .padding(.horizontal, 8)
                .frame(height: height)
        }
        .buttonStyle(AlborFocusChipStyle())
        .environment(\.colorScheme, barScheme ?? windowScheme)
        .allowsHitTesting(action != nil)
        .alborHelp(help)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}
