// Licensed under GPL-3.0. See LICENSE.
//
//  OnboardingView.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//
//  Albor (owner, 26 Dec 2026): the first screens. Welcome, where you come from, macOS's permission
//  when the files are locked, the import, what came over. Then the window itself opens and the rest
//  is asked there (App/Albor/AlborWelcomePage.swift).
//

import AppKit
import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI
import UniformTypeIdentifiers

struct OnboardingView: View {
    @Environment(\.nookSettings) var nookSettings
    @EnvironmentObject var browserManager: BrowserManager
    @ObservedObject private var extensionManager = ExtensionManager.shared

    private enum Page: Equatable { case welcome, from, locked, exportFile, bringing, choose, here, nothing, extensions }
    @State private var page: Page = .welcome
    @State private var move = AlborMove()
    @State private var installed: [AlborFirstSource] = []
    @State private var stillLocked = false
    @State private var extensionChoices: [ExtensionChoice] = []
    @State private var busy = false

    private var source: AlborFirstSource? { move.source }
    /// The browser being brought over, kept across the restart macOS asks for with Full Disk Access.
    private static let waitingKey = "albor.onboarding.waitingFor"

    var body: some View {
        ZStack {
            AlborDawnBackdrop(quiet: page != .welcome).ignoresSafeArea()
            current
                .id(page)
                // The old screen goes at once; the new one's parts arrive in turn.
                .transition(NookDesign.Motion.isReduced ? .identity
                            : .asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.14))))
                .padding(40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .light)
        // The view stays in the window, hidden, after onboarding: its keys must not.
        .disabled(nookSettings.didFinishOnboarding)
        .onAppear(perform: start)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard page == .locked, let source, source.access != .blocked else { return }
            bring(source)
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            guard let word = note.object as? String else { return }
            if word == "intro-stills" { AlborIntro.renderStills([0.8, 1.6, 2.6, 3.6, 4.6, 6.5, 9.5, 12.6]) }
            if word == "intro", let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
                AlborIntro.present(over: window)
            }
            guard word.hasPrefix("first:") else { return }
            move.source = source ?? .chrome
            let pages: [String: Page] = ["welcome": .welcome, "from": .from, "locked": .locked, "file": .exportFile,
                                         "bringing": .bringing, "choose": .choose, "here": .here, "nothing": .nothing]
            if word.hasPrefix("first:bring:"), let from = AlborFirstSource(rawValue: String(word.dropFirst(12))) { move.source = from; ask(from); return }
            if word == "first:all" { installed = AlborFirstSource.allCases; show(.from); return }   // every tile at once
            if word == "first:go" { bringChosen(); return }
            if word == "first:done" { finish() } else if let next = pages[String(word.dropFirst(6))] { show(next) }
        }
        #endif
    }

    // MARK: Screens

    @ViewBuilder private var current: some View {
        switch page {
        case .welcome: AlborHello { show(.from) }
        case .from: fromPage
        case .locked: lockedPage
        case .exportFile:
            SafariImportFlow(isLoading: $busy, onBack: { show(.locked) }, onComplete: { afterImport() })
        case .bringing:
            AlborFirstPage(title: "Bringing your things over.",
                           line: foundLine ?? (source?.asksDia == true ? "macOS may ask if Albor can see \(name)’s open tabs." : "This takes a moment.")) {
                AlborCrossing(from: source?.icon)
            }
        case .choose: choosePage
        case .here: herePage
        case .nothing: nothingPage
        case .extensions:
            ExtensionsStage(choices: extensionChoices, preview: { await extensionManager.consentPreview(of: $0) }) { chosen in
                extensionManager.install(chosen)
                finish()
            }
        }
    }

    private var name: String { source?.name ?? "" }
    /// What is on its way, once the browser has been read.
    private var foundLine: String? {
        let tabs = move.chosen.map(\.place.tabCount).reduce(0, +)
        return tabs == 0 ? nil : "Found \(tabs.formatted()) tab\(tabs == 1 ? "" : "s") to bring."
    }

    private var fromPage: some View {
        AlborFirstPage(title: "Where are you coming from?", line: "Your things come with you. They stay on this Mac.") {
            VStack(spacing: 0) {
                VStack(spacing: 14) {
                    ForEach(tileRows, id: \.first) { row in
                        HStack(spacing: 14) { ForEach(row) { tile($0) } }
                    }
                }
                .animation(NookDesign.Motion.panel, value: source)
                Text(source?.brings ?? "")
                    .contentTransition(.opacity).animation(NookDesign.Motion.standard, value: source)
                    .font(.system(size: 15)).foregroundStyle(AlborFirst.soft)
                    .frame(height: 44).padding(.top, 16)
                HStack(spacing: 8) {
                    Button("Bring my things") { if let source { ask(source) } }
                        .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                        .disabled(source == nil)
                    Button("Start fresh") { finish() }.buttonStyle(AlborFirstButtonStyle(main: false))
                }
                .padding(.top, 20)
                Text(source?.key != nil ? "Passwords and sign-ins come next, if you want them."
                     : source?.passwordSteps == nil ? " " : "Passwords come next, from a file.")
                    .font(.system(size: 14)).foregroundStyle(AlborFirst.soft)
                    .padding(.top, 18)
            }
        }
    }

    /// Up to four big tiles in a row; with more browsers, smaller ones, five to a row.
    private var tileRows: [[AlborFirstSource]] {
        let across = installed.count > 4 ? 5 : 4
        return stride(from: 0, to: installed.count, by: across).map { Array(installed[$0..<min($0 + across, installed.count)]) }
    }

    private func tile(_ item: AlborFirstSource) -> some View {
        let small = installed.count > 4
        return Button { move.source = item } label: {
            VStack(spacing: small ? 8 : 12) {
                if let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: small ? 56 : 88, height: small ? 56 : 88)
                        .scaleEffect(source == item || NookDesign.Motion.isReduced ? 1 : 0.9)
                }
                Text(item.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(AlborFirst.ink)
            }
            .padding(.top, small ? 16 : 24).padding(.bottom, small ? 14 : 18)
            .frame(width: small ? 128 : 172)
            .modifier(AlborFirstGlass(glass: source == item ? 0.75 : 0.3, plain: source == item ? 0.85 : 0.4,
                                      shape: NookDesign.Radius.shape(NookDesign.Radius.xxl)) {
                AlborIconLight(icon: item.icon, size: small ? 56 : 88, lit: source == item)
            })
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.xxl))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(source == item ? .isSelected : [])
    }

    private var choosePage: some View {
        AlborFirstPage(title: "Bring these over?", line: "Each one becomes a space, with its own tabs and colour.") {
            VStack(spacing: 0) {
                AlborMoveList(move: move, ink: AlborFirst.ink, soft: AlborFirst.soft)
                HStack(spacing: 8) {
                    Button("Bring them over", action: bringChosen)
                        .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                        .disabled(move.chosen.isEmpty)
                    Button("Back") { show(.from) }.buttonStyle(AlborFirstButtonStyle(main: false))
                }
                .padding(.top, 24)
            }
        }
    }

    private var lockedPage: some View {
        AlborFirstPage(icon: source?.icon,
                       title: stillLocked ? "\(name)’s files are still locked." : "macOS keeps \(name)’s files locked.",
                       line: "You unlock them in System Settings, with Full Disk Access.") {
            VStack(spacing: 0) {
                AlborFirstSteps(steps: ["Turn on Albor in the list. Not there? Press + and choose it.",
                                        "Press Quit & Reopen. Albor carries on from here."])
                Text("This lets Albor read other files too, such as Mail and Messages. It only opens \(name)’s. You can turn it off again afterwards.")
                    .font(.system(size: 14)).foregroundStyle(AlborFirst.soft)
                    .frame(maxWidth: 460).padding(.top, 24)
                HStack(spacing: 8) {
                    Button("Open System Settings") {
                        UserDefaults.standard.set(source?.rawValue, forKey: Self.waitingKey)
                        NSWorkspace.shared.open(AlborChromeImport.fullDiskAccessURL)
                    }
                    .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                    Button("Go on without \(name)") { finish() }.buttonStyle(AlborFirstButtonStyle(main: false))
                }
                .padding(.top, 24)
                if source == .safari {
                    Button("Use a Safari export file instead") { show(.exportFile) }
                        .buttonStyle(.plain).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AlborFirst.soft).padding(12)
                }
            }
        }
    }

    private var herePage: some View {
        AlborFirstPage(icon: source?.icon, title: "Your things are here.", line: move.summary) {
            VStack(spacing: 0) {
                if let line = move.passwordLine {
                    VStack(spacing: 12) {
                        Text(line).font(.system(size: 15, weight: .semibold)).foregroundStyle(AlborFirst.ink)
                            .frame(maxWidth: 480).contentTransition(.opacity)
                        if let steps = move.fileSteps { AlborFirstSteps(steps: steps) }
                    }
                    .padding(.bottom, 24)
                }
                HStack(spacing: 8) {
                    Button("Continue") { afterImport() }
                        .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                    if move.offersSignIns {
                        Button(move.signIns == .refused ? "Try again" : "Bring them too") { Task { await move.bringSignIns(into: browserManager) } }
                            .buttonStyle(AlborFirstButtonStyle(main: false))
                    }
                    if move.fileSteps != nil {
                        Button("Choose the file…") { move.choosePasswordsFile() }.buttonStyle(AlborFirstButtonStyle(main: false))
                    }
                }
                .disabled(busy || move.signIns == .working)
            }
            .animation(NookDesign.Motion.standard, value: move.signIns)
        }
    }

    private var nothingPage: some View {
        AlborFirstPage(icon: source?.icon, title: "Nothing came over from \(name).",
                       line: "It may be empty, or macOS said no. You can try again.") {
            HStack(spacing: 8) {
                Button("Try again") { if let source { ask(source) } }
                .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                Button("Go on without \(name)") { finish() }.buttonStyle(AlborFirstButtonStyle(main: false))
            }
        }
    }

    // MARK: Moving on

    private func show(_ next: Page) {
        withAnimation(NookDesign.Motion.isReduced ? nil : .easeInOut(duration: 0.3)) { page = next }
    }

    private func start() {
        // The onboarding view stays in the window (hidden) after onboarding, so check that it is really showing.
        guard !nookSettings.didFinishOnboarding else { return }
        installed = AlborFirstSource.installed
        move.source = installed.first
        if let waiting = UserDefaults.standard.string(forKey: Self.waitingKey).flatMap(AlborFirstSource.init) {
            move.source = waiting
            if waiting.access == .blocked { stillLocked = true; page = .locked } else { bring(waiting) }
            return
        }
        // First light, the full-screen intro, plays once ever as onboarding opens.
        guard AlborIntro.shouldPlay else { return }
        AlborIntro.played = true
        AlborIntro.seen = true
        AlborIntro.isPlaying = true          // the welcome screen holds its mark for the hand-off
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }) {
                AlborIntro.present(over: window)
            } else {
                AlborIntro.isPlaying = false
                NotificationCenter.default.post(name: .alborIntroHandoff, object: nil)
            }
        }
    }

    private func ask(_ source: AlborFirstSource) {
        if source.access == .blocked { stillLocked = false; show(.locked) } else { bring(source) }
    }

    private func bring(_ source: AlborFirstSource) {
        guard !busy else { return }
        busy = true
        UserDefaults.standard.removeObject(forKey: Self.waitingKey)
        show(.bringing)
        Task {
            try? await Task.sleep(for: .milliseconds(600))   // let the screen appear: reading holds the main thread
            let began = ContinuousClock.now
            await move.look(at: source, for: browserManager)
            await crossing(since: began, for: .seconds(1.4))
            busy = false
            if move.plan.count > 1 { show(.choose) } else { bringChosen() }
        }
    }

    private func bringChosen() {
        guard !busy else { return }
        busy = true
        if page != .bringing { show(.bringing) }
        Task {
            try? await Task.sleep(for: .milliseconds(400))   // placing holds the main thread too
            let began = ContinuousClock.now
            let came = await move.bring(into: browserManager)
            if came { await crossing(since: began, for: .seconds(3.4)) }
            busy = false
            show(came ? .here : .nothing)
        }
    }

    /// The crossing stays long enough to be seen (owner, 26 Dec 2026): two laps of it while things are placed.
    private func crossing(since began: ContinuousClock.Instant, for least: Duration) async {
        guard !NookDesign.Motion.isReduced else { return }
        try? await Task.sleep(until: began + least, clock: .continuous)
    }

    /// Extensions to offer, if any, then the window.
    private func afterImport() {
        guard !busy else { return }
        busy = true
        Task {
            extensionChoices = await browserManager.extensionChoices(from: source)
            busy = false
            if extensionChoices.isEmpty { finish() } else { show(.extensions) }
        }
    }

    private func finish() {
        guard !nookSettings.didFinishOnboarding else { return }
        UserDefaults.standard.removeObject(forKey: Self.waitingKey)
        // Spaces an import brought without an icon get one guessed from their name.
        for space in browserManager.tabs.orderedSpaces where !space.isAgent && SpaceIcon.isDot(space.icon) {
            if let guess = AlborSpaceLook.suggested(for: space.name)?.icon {
                browserManager.tabs.updateSpace(space.id, name: nil, icon: guess, accentHex: nil)
            }
        }
        AlborLearned.shared.start()   // before the flag: an install that already has it is not new
        AlborWelcome.shared.begin()
        nookSettings.didFinishOnboarding = true
        // The welcome sits on a new tab, whatever page an import or a first launch left in front.
        // The window registers itself a moment after the flag brings it in.
        let browser = browserManager
        Task { @MainActor in
            for _ in 0..<40 {
                if let window = browser.windowRegistry?.mostRecentRegularWindow, let session = browser.tabs.selectedSession(in: window) {
                    if session.url.host == TabsController.homeURL.host {   // the first launch's own tab gives way to it
                        AlborNewTab.open(in: window, tabs: browser.tabs)
                        browser.tabs.close(session.itemID)
                        AlborToastCenter.shared.dismiss(key: "tab-closed", windowID: window.id)   // nobody closed it
                    } else if !AlborNewTab.isNewTab(session.url) {
                        AlborNewTab.open(in: window, tabs: browser.tabs)
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
