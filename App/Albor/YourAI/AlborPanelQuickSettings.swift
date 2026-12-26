// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPanelQuickSettings.swift
//  Albor
//
//  Chat Settings in the AI panel (owner, 25 Dec 2026): what a person changes while chatting, on a screen over the
//  chats, and a row at its foot that opens the whole AI page of Settings in its tab. The switches and menus are that
//  page's own (AlborPrefToggle, AlborPrefPicker) on the same keys, so the two always agree. The groups are drawn as
//  a project's card draws its own (vendor/YabOriginal, ChatProjectCard.swift, Apache-2.0).
//

import AppKit
import NookUI
import SwiftUI
import WebKit
import YabDesign

struct AlborPanelQuickSettings: View {
    let window: () -> NSWindow?
    let back: () -> Void
    let close: () -> Void
    let openAll: () -> Void

    @AppStorage(AlborControlLevel.key) private var level = AlborControlLevel.default.rawValue
    @AppStorage(AlborAIAccess.sendPageInfoKey) private var pageInfo = true
    @AppStorage(AlborMemory.key) private var memory = true
    @AppStorage(AlborAIAccess.textScaleKey) private var scale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focusOnOpen = true
    @AppStorage(AlborAIAccess.escClosesKey) private var escCloses = true
    @State private var keys: Any?

    var body: some View {
        VStack(spacing: 0) {
            head
            ScrollView {
                VStack(spacing: 0) {
                    caption("Answers")
                    group {
                        row { AlborPrefPicker("Without asking, it may", AlborControlLevel.allCases.map { ($0.rawValue, $0.settingsLabel) }, selection: $level) }
                        rule
                        row { AlborPrefToggle("Send the page's address", detail: "With your question. Never from private windows", isOn: $pageInfo) }
                        rule
                        row { AlborPrefToggle("Remember what I tell it", isOn: $memory) }
                    }
                    caption("Reading")
                    group {
                        row { textSize }
                        rule
                        row { AlborPrefToggle("Bold text", isOn: $bold) }
                    }
                    caption("Opening and closing")
                    group {
                        row { AlborPrefToggle("Start typing when it opens", isOn: $focusOnOpen) }
                        rule
                        row { AlborPrefToggle("Esc closes the panel", isOn: $escCloses) }
                    }
                    group {
                        Button(action: openAll) {
                            HStack(spacing: 8) {
                                Text("All AI Settings").font(.system(size: 13.5))
                                Spacer(minLength: 0)
                                YabDesign.Symbol("arrow.up.right", size: 12).foregroundStyle(YabDesign.Palette.muted)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .alborHelp("Open the AI page of Settings in a tab")
                    }
                    .padding(.top, 20)
                }
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { watchEsc(true) }
        .onDisappear { watchEsc(false) }
        #if DEBUG
        // `chat-settings:<all|back|close>`: a press of that button.
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            switch note.object as? String {
            case "chat-settings:all": openAll()
            case "chat-settings:back": back()
            case "chat-settings:close": close()
            default: break
            }
        }
        #endif
    }

    /// Esc goes back to the chats, wherever the keyboard is, but for a page being used (as the notes' format bar).
    private func watchEsc(_ on: Bool) {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        guard on else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, !event.modifierFlags.contains(.shift), let window = window(), event.window === window else { return event }
            var view = window.firstResponder as? NSView
            while let at = view {
                if at is WKWebView { return event }
                view = at.superview
            }
            back()
            return nil
        }
    }

    private var head: some View {
        HStack(spacing: 8) {
            AlborNotesHeadButton(title: "Back to Chats", symbol: "chevron.left", alone: true, action: back)
            Text("Chat Settings")
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            AlborNotesHeadButton(title: "Hide Chat", symbol: "xmark", size: 14, alone: true, action: close)
        }
        .padding(.horizontal, 12)
        .frame(height: AlborNotesMetrics.head)
    }

    /// The same 5% steps as the full page; the slider under its name, the panel being narrow.
    private var textSize: some View {
        AlborPrefRow("Text size") {
            HStack(spacing: 8) {
                if abs(scale - 1) > 0.001 { Button("Reset") { scale = 1 }.buttonStyle(.link) }
                Text("\(Int((scale * 100).rounded()))%").monospacedDigit().foregroundStyle(YabDesign.Palette.muted)
            }
        } below: {
            Slider(value: Binding(get: { scale }, set: { scale = ($0 * 20).rounded() / 20 }), in: AlborAIAccess.textScales)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel("Text size")
                .accessibilityValue("\(Int((scale * 100).rounded())) percent")
        }
    }

    // MARK: The groups, as ChatProjectCard's

    private func caption(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 12))
            .foregroundStyle(YabDesign.Palette.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(Self.well, in: RoundedRectangle(cornerRadius: YabDesign.Radius.floating, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: YabDesign.Radius.floating, style: .continuous))
            .padding(.horizontal, 12)
    }

    private var rule: some View {
        Rectangle().fill(YabDesign.Palette.hairline).frame(height: 0.5).padding(.leading, 12)
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    /// AlborHost.well in vendor/YabOriginal: see-through, so it takes the space's colour.
    private static let well = Color(nsColor: NSColor(name: nil) { look in
        NSColor(white: 0, alpha: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.22 : 0.05)
    })
}
