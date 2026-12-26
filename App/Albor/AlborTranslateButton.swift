// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTranslateButton.swift
//  Albor
//
//  Translating a page (owner, 25 Dec 2026): a button at the end of the address field and the card
//  under it. On a page in a foreign language the button says "Translate" for a moment, then only
//  its icon stays. A click translates and opens the card; the card closes itself once the page is
//  done. A translated page's button names the language it is now in. The page's own language is
//  always detected, never asked for. It replaces the toolbar button and the toast of 16 Dec 2026.
//
//  Spacing: the button is one of the field's own, 28 pt, r10, icon 14, 7 to the icon, 6 to the words,
//  9 after them. Card: 300 wide, 12 padding and gaps, 32 pt tiles and rows (r12), as the ⌘D card.
//

import AppKit
import NookDesign
import NookUI
import NookWeb
import SwiftUI

// MARK: - Button

struct AlborTranslateButton: View {
    /// A narrow pane keeps its field for the address: the icon alone.
    let showsWords: Bool

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var hovering = false

    private var session: PageSession? { browserManager.tabs.controllableSession(in: windowState) }
    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }

    var body: some View {
        let session = session
        Group {
            if let session, session.canTranslate,
               session.foreignLanguage != nil || session.isTranslated || session.translationPhase != .idle {
                button(session)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(NookDesign.Motion.spring, value: session?.foreignLanguage)
        .animation(NookDesign.Motion.spring, value: words)
        .animation(NookDesign.Motion.quick, value: session?.isTranslated)
    }

    private var words: String? {
        guard showsWords, let session else { return nil }
        if session.isTranslated, session.translationPhase == .done { return AlborTranslateRules.name(session.translationTarget) }
        return session.translationOffer == nil ? nil : "Translate"
    }

    private func button(_ session: PageSession) -> some View {
        let lit = session.isTranslated || session.translationPhase.isWorking
        let shape = NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius)
        return Button { press(session) } label: {
            HStack(spacing: NookDesign.Spacing.sm) {
                AlborIcon(.translate, size: 14)
                if let words {
                    Text(words)
                        .font(NookDesign.Font.secondary)
                        .fixedSize()
                        .padding(.trailing, NookDesign.Spacing.xxs)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(lit || words != nil ? Color.primary : Color.secondary)
            .padding(.horizontal, 7)
            .frame(height: TopBarMetrics.buttonHeight)
            .background {
                // On is shown by frosted glass, never by colour (owner, 24 Dec 2026).
                if lit || ui.translateCardOpen {
                    Color.clear.nookFrostedControl(in: shape)
                } else if hovering || words != nil {
                    shape.fill(NookDesign.Surface.fill)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .pointerStyle(.default)
        .onHover { hovering = $0; ui.translateButtonHover = $0 }
        .onDisappear { ui.translateButtonHover = false }
        .environment(\.alborIconHover, hovering)
        .alborHelp(lit ? "Translation" : "Translate page")
        .accessibilityLabel(lit ? "Translation" : "Translate page")
        .anchorPreference(key: AlborTranslateAnchorKey.self, value: .bounds) { $0 }
        // Counts only while the page is on show, so a tab opened behind still says it once.
        .task(id: session.translationOffer) {
            guard session.translationOffer != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            session.settleTranslationOffer()
        }
    }

    private func press(_ session: PageSession) { AlborTranslateCardOverlay.press(session, ui) }
}

// MARK: - Card

/// Where the button sits, so the card can hang off it.
struct AlborTranslateAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The card in the window, as the other toolbar panels. Nothing lies over the page meanwhile, so it
/// can be read and scrolled while it is being translated; a click elsewhere closes the card.
struct AlborTranslateCardOverlay: View {
    let anchor: Anchor<CGRect>?

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var appeared = false
    @State private var hovering = false
    @State private var clicks: Any?

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }
    private var session: PageSession? { browserManager.tabs.controllableSession(in: windowState) }

    private struct Shown: Equatable {
        let page: UUID?
        let phase: AlborTranslationPhase
        let silent: Bool
    }

    private var shown: Shown {
        Shown(page: session?.itemID, phase: session?.translationPhase ?? .idle, silent: session?.translationIsSilent ?? false)
    }

    var body: some View {
        GeometryReader { proxy in
            if ui.translateCardOpen, let session, let anchor {
                let place = AlborPanelMetrics.place(under: proxy[anchor], in: proxy.size)
                ZStack(alignment: .topLeading) {
                    AlborTranslateCard(session: session, close: close, settings: openSettings)
                        .alborPanelSurface(arrowX: place.arrowX)
                        .fixedSize()
                        .onHover { hovering = $0 }
                        .scaleEffect(appeared ? 1 : 0.88, anchor: place.growth)
                        .opacity(appeared ? 1 : 0)
                        .onAppear {
                            withAnimation(NookDesign.Motion.panel) { appeared = true }
                            watchClicks()
                        }
                        .onDisappear {
                            appeared = false
                            hovering = false
                            stopWatching()
                        }
                        .offset(x: place.origin.x, y: place.origin.y)

                    // Escape, even while the page has the keyboard.
                    Button("Close", action: close)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .transition(.opacity)
                .onExitCommand { close() }
                // Done, and nobody is using it: it leaves by itself.
                .task(id: Leaving(done: session.translationPhase == .done, by: ui.translateCardLeaves, hovering: hovering)) {
                    guard session.translationPhase == .done, ui.translateCardLeaves, !hovering else { return }
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    close()
                }
                // One of its menus is open: it stays until it is closed.
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                    ui.translateCardLeaves = false
                }
            }
        }
        .ignoresSafeArea()
        .onChange(of: windowState.selectedItemID) { _, _ in close() }
        .onChange(of: shown) { old, new in
            if new.phase == .idle { return close() }
            // Started from the menu bar or a right-click: the card opens only for what takes a while or went wrong.
            guard old.page == new.page, !new.silent, !ui.translateCardOpen else { return }
            switch (old.phase, new.phase) {
            case (.downloading, .downloading), (.failed, .failed): break
            case (_, .downloading), (_, .failed): Self.open(ui, leaves: true)
            default: break
            }
        }
        // One toolbar panel at a time.
        .onChange(of: ui.translateCardOpen) { _, open in
            guard open else { return }
            ui.bookmarkCardID = nil
            ui.siteInfoHost = nil
            ui.appMenuOpen = false
            windowState.isExtensionLibraryVisible = false
        }
        .onChange(of: ui.bookmarkCardID) { _, id in if id != nil { close() } }
        .onChange(of: ui.siteInfoHost) { _, host in if host != nil { close() } }
        .onChange(of: ui.appMenuOpen) { _, open in if open { close() } }
        .onChange(of: windowState.isExtensionLibraryVisible) { _, shown in if shown { close() } }
    }

    private struct Leaving: Equatable { let done: Bool, by: Bool, hovering: Bool }

    /// The button: translates at once and shows the card; on a page already dealt with, the card alone.
    static func press(_ session: PageSession, _ ui: AlborWindowUI) {
        if ui.translateCardOpen {
            withAnimation(NookDesign.Motion.panelOut) { ui.translateCardOpen = false }
        } else if session.translationPhase == .idle {
            session.translate()
            open(ui, leaves: true)
        } else {
            open(ui, leaves: session.translationPhase.isWorking)
        }
    }

    private static func open(_ ui: AlborWindowUI, leaves: Bool) {
        ui.translateCardLeaves = leaves
        ui.translateCardOpen = true
    }

    private func close() {
        guard ui.translateCardOpen else { return }
        withAnimation(NookDesign.Motion.panelOut) { ui.translateCardOpen = false }
    }

    private func openSettings() {
        close()
        AlborSettingsTab.open(in: windowState, tabs: browserManager.tabs, page: .general, pane: .translation)
    }

    private func watchClicks() {
        guard clicks == nil else { return }
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            // The button closes it itself.
            if !hovering, !ui.translateButtonHover, event.window === windowState.window { close() }
            return event
        }
    }

    private func stopWatching() {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
    }
}

private struct AlborTranslateCard: View {
    let session: PageSession
    let close: () -> Void
    let settings: () -> Void

    @State private var targets: [String] = []

    private var rules: AlborTranslateRules { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                if let source = session.translationSource { languages(source) }
                status
            }
            if let source = session.translationSource, source != session.translationTarget {
                Toggle(isOn: always(source)) {
                    Text("Always translate \(AlborTranslateRules.name(source))").font(NookDesign.Font.body)
                }
                .toggleStyle(AlborSettingsToggleStyle())
            }
            Rectangle().fill(NookDesign.Surface.hairline).frame(height: 1)
            HStack {
                more
                Spacer()
                mainButton
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: AlborPanelMetrics.width)
        .task(id: session.translationSource) {
            guard let source = session.translationSource else { return }
            targets = await PageSession.translationTargets(from: source)
        }
    }

    // MARK: Languages

    /// "French → English": the first is what Albor detected, the second a menu.
    private func languages(_ source: Locale.Language) -> some View {
        let target = session.translationTarget
        let mine = PageSession.readerLanguages.filter(targets.contains)
        return HStack(spacing: NookDesign.Spacing.md) {
            Text(AlborTranslateRules.name(source)).font(NookDesign.Font.body).lineLimit(1)
            AlborIcon(.arrowRight, size: 12).foregroundStyle(.secondary).accessibilityLabel("to")
            Menu {
                ForEach(mine, id: \.self) { row($0, target) }
                if !mine.isEmpty { Divider() }
                ForEach(targets.filter { !mine.contains($0) }, id: \.self) { row($0, target) }
            } label: {
                HStack(spacing: NookDesign.Spacing.md) {
                    Text(AlborTranslateRules.name(target)).lineLimit(1)
                    Spacer(minLength: 0)
                    AlborIcon(.chevronsUpDown, size: 12).foregroundStyle(.secondary)
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(AlborTranslateCardButton(padding: NookDesign.Spacing.md))
            .accessibilityLabel("Translate into")
        }
    }

    private func row(_ code: String, _ target: Locale.Language) -> some View {
        Toggle(AlborTranslateRules.name(code: code), isOn: Binding(
            get: { AlborTranslateRules.code(target) == code },
            set: { _ in
                guard AlborTranslateRules.code(target) != code else { return }
                let language = Locale.Language(identifier: code)
                // "Always" goes with the language it is translated into.
                if let source = session.translationSource, rules.alwaysTarget(for: source) != nil { rules.setAlways(source, into: language) }
                session.translate(into: language)
            }
        ))
    }

    // MARK: Status

    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
            Text(statusText)
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let progress { AlborToastProgressLine(fraction: progress) }
        }
    }

    private var progress: Double? {
        switch session.translationPhase {
        case .preparing: 0
        case .downloading(let done), .translating(let done): done
        case .idle, .done, .failed: nil
        }
    }

    private var statusText: String {
        let source = session.translationSource.map { AlborTranslateRules.name($0) } ?? "this language"
        let target = AlborTranslateRules.name(session.translationTarget)
        switch session.translationPhase {
        case .idle, .preparing, .translating: return "Translating\u{2026}"
        case .downloading: return "Downloading \(source), first time only"
        case .done: return "Translated on this Mac"
        case .failed(.unknownLanguage): return "Albor can't tell what language this page is in."
        case .failed(.sameLanguage): return "This page is already in \(target)."
        case .failed(.unsupported): return "Albor can't translate \(source) into \(target) yet."
        case .failed(.broken): return "Couldn't translate this page. Check your connection and try again."
        }
    }

    // MARK: Choices

    private func always(_ source: Locale.Language) -> Binding<Bool> {
        Binding(get: { rules.alwaysTarget(for: source) != nil }, set: { on in
            if on { rules.setAlways(source, into: session.translationTarget) } else { rules.removeAlways(AlborTranslateRules.code(source)) }
        })
    }

    private var more: some View {
        Menu {
            if let source = session.translationSource {
                Button("Never Translate \(AlborTranslateRules.name(source))") { rules.setNever(source); never() }
            }
            // A private window leaves no trace of its sites.
            if !session.isPrivate {
                Button("Never on \(AlborTranslateRules.site(session.url))") { rules.setNever(site: session.url); never() }
            }
            Divider()
            Button("Translation Settings\u{2026}", action: settings)
        } label: {
            AlborIcon(.more, size: 14).frame(width: NookDesign.Size.row)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(AlborTranslateCardButton(padding: 0, quiet: true))
        .fixedSize()
        .accessibilityLabel("More options")
    }

    private func never() {
        close()
        session.stopOfferingTranslation()
    }

    @ViewBuilder private var mainButton: some View {
        switch session.translationPhase {
        case .failed(.broken):
            Button("Try again") { session.translate() }.buttonStyle(AlborTranslateCardButton())
        case .failed:
            Button("Close", action: close).buttonStyle(AlborTranslateCardButton())
        case .downloading:
            Button("Cancel") { session.showOriginal() }.buttonStyle(AlborTranslateCardButton())
        case .idle, .preparing, .translating, .done:
            Button("Show original") { session.showOriginal() }.buttonStyle(AlborTranslateCardButton())
        }
    }
}

/// A 32 pt soft tile (r12), as the ⌘D card's. `quiet` has no fill until the pointer is over it.
private struct AlborTranslateCardButton: ButtonStyle {
    var padding: CGFloat = NookDesign.Spacing.lg
    var quiet = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, padding: padding, quiet: quiet) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let padding: CGFloat
        let quiet: Bool
        @State private var hovering = false

        var body: some View {
            let shape = NookDesign.Radius.shape(NookDesign.Radius.md)
            configuration.label
                .font(NookDesign.Font.body)
                .padding(.horizontal, padding)
                .frame(height: NookDesign.Size.row)
                .background(shape.fill(configuration.isPressed || hovering ? NookDesign.Surface.fillPressed : quiet ? .clear : NookDesign.Surface.fill))
                .contentShape(shape)
                .onHover { hovering = $0 }
                .animation(NookDesign.Motion.hover(hovering), value: hovering)
        }
    }
}

// MARK: - Settings

/// Settings › General › Translation: what was chosen for good in the card, to undo it.
struct AlborTranslationPage: View {
    private var rules: AlborTranslateRules { .shared }

    var body: some View {
        Form {
            if rules.isEmpty {
                Section {
                    Text("Nothing here yet. When you translate a page, choose \u{201C}Always translate\u{201D} or \u{201C}Never translate\u{201D} and it shows here.")
                        .foregroundStyle(.secondary)
                }
            }
            if !rules.always.isEmpty {
                Section("Always translate") {
                    ForEach(named(Array(rules.always.keys)), id: \.self) { code in
                        AlborPrefButton(AlborTranslateRules.name(code: code), value: "Into \(AlborTranslateRules.name(code: rules.always[code] ?? ""))", "Remove") {
                            rules.removeAlways(code)
                        }
                    }
                }
            }
            if !rules.neverLanguages.isEmpty {
                Section("Never translate") {
                    ForEach(named(rules.neverLanguages), id: \.self) { code in
                        AlborPrefButton(AlborTranslateRules.name(code: code), "Remove") { rules.removeNever(language: code) }
                    }
                }
            }
            if !rules.neverSites.isEmpty {
                Section("Never on these sites") {
                    ForEach(rules.neverSites.sorted(), id: \.self) { site in
                        AlborPrefButton(site, "Remove") { rules.removeNever(site: site) }
                    }
                }
            }
        }
        .alborSettingsForm()
    }

    private func named(_ codes: [String]) -> [String] {
        codes.sorted { AlborTranslateRules.name(code: $0) < AlborTranslateRules.name(code: $1) }
    }
}
