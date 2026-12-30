// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCoachCard.swift
//  Albor
//
//  The small card that teaches a feature the first time it is used, and the first days' tips
//  (owner, 26 Dec 2026; sketch onboarding/flow-src.html, `USE` and `TIP`). One at a time, never over
//  a private window. What has been learned and the tips' rules are in AlborLearned.
//

import SwiftUI
import AppKit
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

enum AlborCoachKind: String, CaseIterable {
    case splitTip = "split-tip", favouritesTip = "favourites-tip", spaceTip = "space-tip", pillTip = "pill-tip"
    case tabCardTip = "tab-card-tip", wideTip = "wide-tip"
    case split, spaces, notes, ramble, peek, ai, lecture, call

    var isTip: Bool { tipKey != nil }

    var tipKey: AlborLearned.Key? {
        switch self {
        case .splitTip: .splitTip
        case .favouritesTip: .favouritesTip
        case .spaceTip: .spaceTip
        case .pillTip: .pillTip
        case .tabCardTip: .tabCardTip
        case .wideTip: .wideTip
        default: nil
        }
    }

    /// The card waits while the person tries it on their own page, ticks as they do, and goes by itself
    /// (owner, 26 Dec 2026: "so that you actually try them rather than just see a little animation").
    var isTried: Bool { self == .pillTip || self == .tabCardTip || self == .wideTip }

    var lessonKey: AlborLearned.Key? {
        switch self {
        case .split: .splitLesson
        case .spaces: .spacesLesson
        case .notes: .notesLesson
        case .ramble: .rambleLesson
        case .peek: .peekLesson
        case .ai: .aiLesson
        case .lecture, .call: .recordingLesson
        default: nil
        }
    }

    var featureKey: AlborLearned.Key? {
        switch self {
        case .split: .splitView
        case .spaces: .spaces
        case .notes: .notes
        case .ramble: .ramble
        case .peek: .peek
        case .ai: .ai
        case .lecture, .call: .recording
        default: tipKey?.feature
        }
    }

    var scene: AlborTeachSceneKind {
        switch self {
        case .splitTip: .splitDrag
        case .split: .splitGrip
        case .favouritesTip: .favourites
        case .spaceTip: .spaceMake
        case .spaces: .spaces
        case .pillTip: .pill
        case .tabCardTip: .tabCard
        case .wideTip: .wide
        case .notes: .notes
        case .ramble: .ramble
        case .peek: .peek
        case .ai: .ai
        case .lecture: .recording
        case .call: .call
        }
    }

    var title: String {
        switch self {
        case .splitTip, .split: "Split View"
        case .favouritesTip: "Favourites"
        case .spaceTip: "A space for work"
        case .pillTip: "The side pill"
        case .tabCardTip: "The tab card"
        case .wideTip: "The whole window"
        case .spaces: "Two spaces"
        case .notes: "Notes"
        case .ramble: "Ramble"
        case .peek: "Peek"
        case .ai: "Albor AI"
        case .lecture, .call: "Recording"
        }
    }

    var line: String {
        switch self {
        case .splitTip: "Two pages side by side, without juggling windows."
        case .favouritesTip: "A site you use every day, always at the top."
        case .spaceTip: "Keep work and home apart, each with its own colour."
        case .pillTip: "Notes and extensions, one move away."
        case .tabCardTip: "Pin a tab, save it or put it beside another."
        case .wideTip: "Give a page all the room."
        case .split: "Two pages, side by side."
        case .spaces: "Each keeps its own tabs and colour."
        case .notes: "A place to write, beside the page."
        case .ramble: "Talk instead of typing."
        case .peek: "Look at a link without opening a tab for it. Your tab list stays clean."
        case .ai: "Ask about the page you’re on."
        case .lecture, .call: "Every word goes into the note as it’s said."
        }
    }

    var steps: [String] {
        switch self {
        case .splitTip: ["Drag a tab onto the page. It makes room on the side you choose.", "Or point at the address, press Split and pick a tab."]
        case .favouritesTip: ["Drag its tab to the top of the sidebar."]
        case .spaceTip: ["Press + at the bottom of the sidebar, then New Space.", "Name it and pick a colour."]
        case .pillTip: ["Rest your pointer on the right edge, near the middle."]
        case .tabCardTip: ["Rest your pointer on any tab."]
        case .wideTip: ["Press ⌘ S, or the button at the top left. The tabs slide away.", "Do it again. They’re back."]
        case .split: ["Drag the six dots at the left of a page’s bar to move it.", "Press the name at the top to rename it or add a colour.", "Press Add for another page."]
        case .spaces: ["Swipe sideways with two fingers on the sidebar.", "Or press its icon at the bottom."]
        case .notes: ["Type. It saves as you go.", "In its ••• menu, press Attach to This Site. It opens when you’re back there."]
        case .ramble: ["Click in the address field, a note or Albor AI.", "Hold the right Option key and talk, or press the mic.", "Let go, or press it again. The words arrive tidied up."]
        case .peek: ["Close it, or give it a tab, with the buttons beside it.", "On any page, hold Option and click a link."]
        case .ai: ["Write a question. The page goes with it.", "Before it pays, sends or deletes, it asks you."]
        // The sketch's last line, split into what is true for each.
        case .lecture: ["Tell the others you’re recording.", "Listen, and add your own lines at any time.", "Stop, and choose a summary or study notes."]
        case .call: ["Tell the others you’re recording.", "Listen, and add your own lines at any time.", "Stop. A call gets a summary."]
        }
    }

    var button: String {
        switch self {
        case .splitTip: "Show both"
        case .favouritesTip: "Keep it there"
        case .spaceTip: "Make a space"
        default: "Got it"
        }
    }
}

// MARK: - Coordinator

/// Which card shows, and where. The features' own code calls `used`; BrowserManager's tab hooks feed the tips.
@MainActor @Observable
final class AlborCoach {
    static let shared = AlborCoach()

    struct Card {
        let kind: AlborCoachKind
        let window: UUID
        var action: () -> Void = {}
    }

    private(set) var card: Card?
    /// How many of the card's steps the person has done.
    private(set) var done = 0
    /// It is over: the card says so for a moment, then goes (owner, 26 Dec 2026: "no signal that the tutorial ended").
    private(set) var ended = false
    /// The step its arrow is showing.
    var pointing: Int?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// Ramble's lesson waits until the key is let go.
    @ObservationIgnored private var waiting: (kind: AlborCoachKind, window: UUID)?
    @ObservationIgnored weak var browser: BrowserManager?
    @ObservationIgnored private var switches: [UUID: [(id: UUID, at: Date)]] = [:]
    @ObservationIgnored private var consideration: Task<Void, Never>?
    private var learned: AlborLearned { .shared }

    // MARK: Lessons

    /// The person really used a feature: its tip is over, and its lesson shows if it never has.
    func used(_ kind: AlborCoachKind, in window: BrowserWindowState? = nil) {
        guard let window = window ?? browser?.windowRegistry?.activeWindow, !window.isIncognito,
              learned.startedAt != nil else { return }
        if let feature = kind.featureKey { learned.mark(feature) }
        if let card, card.kind.isTip, card.kind.featureKey == kind.featureKey { finish() }
        guard let lesson = kind.lessonKey, !learned.has(lesson), !AlborWelcome.shared.isActive else { return }
        if let card, !card.kind.isTip, !ended {
            // A call opens Notes on its way: recording is what was asked for, Notes waits for next time.
            guard card.kind == .notes, lesson == .recordingLesson else { return }
            learned.unmark(.notesLesson)
        }
        if kind == .ramble, AlborRamble.shared.phase != .idle { waiting = (kind, window.id); return }
        show(Card(kind: kind, window: window.id))
    }

    func rambleRested() {
        guard AlborRamble.shared.phase == .idle, let next = waiting else { return }
        waiting = nil
        guard card == nil || ended || card?.kind.isTip == true else { return }
        show(Card(kind: next.kind, window: next.window))
    }

    /// A person made a space here (never an import, sync or an AI).
    func madeSpace(in window: BrowserWindowState? = nil) {
        guard let tabs = browser?.tabs, tabs.orderedSpaces.filter({ !$0.isAgent }).count > 1 else { return }
        used(.spaces, in: window)
    }

    /// One of the things to try happened: its card ticks a step, or never needs to come.
    func tried(_ kind: AlborCoachKind, step: Int = 1) {
        guard learned.startedAt != nil, !AlborWelcome.shared.isActive else { return }
        if let feature = kind.featureKey { learned.mark(feature) }
        guard card?.kind == kind, step == done + 1 else { return }
        withAnimation(NookDesign.Motion.panel) { done = step }
        if done >= kind.steps.count { finish() }
    }

    /// The tutorial is over: the card becomes a tick and goes by itself (AlborCoachEnding). Where a feature's
    /// lesson follows its tip, the lesson comes at once instead.
    private func finish() {
        guard let kind = card?.kind, !ended else { return }
        withAnimation(NookDesign.Motion.isReduced ? nil : NookDesign.Motion.panel) { ended = true; pointing = nil }
        leaving?.cancel()
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: "\(kind.title). All done",
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
            try? await Task.sleep(for: .seconds(AlborCoachEnding.whole - 0.1))
            if !Task.isCancelled, self?.card?.kind == kind { self?.dismiss() }
        }
    }

    /// A favourite was made, by hand or from the card.
    func madeFavourite(in window: UUID) {
        if let card, card.kind == .favouritesTip, card.window == window { finish() }
    }

    // MARK: Showing

    private func show(_ next: Card) {
        if let lesson = next.kind.lessonKey { learned.mark(lesson) }
        leaving?.cancel()
        done = 0
        ended = false
        pointing = nil
        withAnimation(NookDesign.Motion.isReduced ? nil : NookDesign.Motion.standard) { card = next }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(next.kind.title). \(next.kind.line)",
            .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    func dismiss() {
        leaving?.cancel()
        withAnimation(NookDesign.Motion.isReduced ? nil : NookDesign.Motion.standard) { card = nil }
    }

    /// The main button.
    func accept() {
        guard let card, !ended else { return }
        // A space is still to be named and made.
        if card.kind == .spaceTip { dismiss() } else { finish() }
        card.action()
    }

    func closed(_ window: UUID) {
        if card?.window == window { card = nil }
        if waiting?.window == window { waiting = nil }
        switches[window] = nil
    }

    #if DEBUG
    func debug(_ word: String, in window: BrowserWindowState) {
        if word == "coach-off" { return dismiss() }
        if word == "coach-accept" { return accept() }
        if word.hasPrefix("coach-try"), let kind = card?.kind {   // as if the person had done it on the page
            if kind == .favouritesTip, let tabs = browser?.tabs, let item = window.selectedItemID, let space = window.spaceID {
                return tabs.pin(item, to: .favorites(spaceID: space))
            }
            return tried(kind, step: done + 1)
        }
        guard word.hasPrefix("coach:"), let kind = AlborCoachKind(rawValue: String(word.dropFirst(6))) else { return }
        leaving?.cancel()
        done = 0
        ended = false
        card = Card(kind: kind, window: window.id)
    }
    #endif

    #if DEBUG
    @ObservationIgnored private var played: URL?
    @ObservationIgnored private var playing: Task<Void, Never>?

    /// http://localhost:8797/try/<card>: opening it makes that card the next to come, by its own real trigger.
    private func stage(_ session: PageSession) {
        let parts = session.url.path().split(separator: "/")
        guard session.url.host == "localhost", session.url.port == 8797, parts.count == 2, parts[0] == "try",
              let kind = AlborCoachKind(rawValue: String(parts[1])), let key = kind.tipKey ?? kind.lessonKey else { return }
        if card != nil { dismiss() }
        waiting = nil
        learned.stage(key, feature: kind.featureKey, host: "localhost")
        // A tip comes as its tab opens; the page's button (?play=) restarts any of them.
        let pressed = isNewPress(session.url)
        if pressed { played = session.url }
        playing?.cancel()
        guard pressed || kind.isTip, let window = browser?.tabs.window(for: session) else { return }
        playing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { await self?.play(kind, session, window) }
        }
    }

    private func isNewPress(_ url: URL) -> Bool { url.port == 8797 && url.query()?.hasPrefix("play=") == true && url != played }

    /// The event itself, without the pointer, the wait or the microphone.
    private func play(_ kind: AlborCoachKind, _ session: PageSession, _ window: BrowserWindowState) async {
        guard let browser else { return }
        let tabs = browser.tabs, ui = AlborWindowUI.of(window.id)
        let recipes = tabs.orderedSpaces.flatMap { tabs.items(inSpace: $0.id) }.first { tabs.currentURL(for: $0)?.absoluteString.hasSuffix(":8797/recipes") == true }?.id
        func reopenNotes() async {
            ui.notesOpen = false
            try? await Task.sleep(for: .milliseconds(500))
            ui.notesOpen = true
        }
        browser.peekManager.dismissPeek()
        if ui.notesOpen { ui.notesOpen = false }
        if window.isSidebarAIChatVisible, kind != .ai { browser.toggleAISidebar(for: window) }
        switch kind {
        case .splitTip:
            if let recipes, let own = window.selectedItemID { switches[window.id] = [own, recipes, own, recipes, own].map { ($0, Date()) } }
            show(splitTip(tabs, window) ?? Card(kind: kind, window: window.id))
        case .favouritesTip: show(favouritesTip(tabs, window) ?? Card(kind: kind, window: window.id))
        case .spaceTip: show(spaceTip(tabs, window) ?? Card(kind: kind, window: window.id))
        case .pillTip, .tabCardTip, .wideTip: show(Card(kind: kind, window: window.id))
        case .peek: browser.peekManager.presentExternalURL(URL(string: "http://127.0.0.1:8797/other")!, from: session)
        case .split: if let recipes { browser.splitManager.enterSplit(with: recipes, in: window) }
        case .spaces:
            if tabs.orderedSpaces.filter({ !$0.isAgent }).count < 2 { _ = tabs.createSpace(name: "Try it", icon: "star", accentHex: "#5B8DEF", after: tabs.orderedSpaces.last { !$0.isAgent }?.id) }
            madeSpace(in: window)
        case .notes: await reopenNotes()
        case .ai:
            if window.isSidebarAIChatVisible {
                browser.toggleAISidebar(for: window)
                try? await Task.sleep(for: .milliseconds(600))
            }
            browser.toggleAISidebar(for: window)
        case .ramble:
            AlborRamble.shared.debugDemo()
            used(.ramble, in: window)
            try? await Task.sleep(for: .seconds(2.5))
            if AlborRamble.shared.phase == .listening { AlborRamble.shared.debugDemo() }
        case .lecture, .call:
            await reopenNotes()
            used(kind, in: window)
        }
    }
    #endif

    // MARK: Tips

    /// A tab was chosen.
    func activated(_ session: PageSession, previous: PageSession?) {
        #if DEBUG
        stage(session)
        #endif
        guard learned.tipsPending, !session.isPrivate, !session.isAgentPage,
              let window = browser?.tabs.window(for: session), !window.isIncognito else { return }
        if learned.pending(.splitTip), let previous, previous.itemID != session.itemID, window.shownSplit == nil {
            var log = switches[window.id] ?? []
            if log.isEmpty { log.append((previous.itemID, Date())) }
            log.append((session.itemID, Date()))
            switches[window.id] = Array(log.suffix(5))
        }
        consider()
    }

    /// A tab's address changed.
    func visited(_ session: PageSession) {
        #if DEBUG
        if isNewPress(session.url) { stage(session) }   // a page reports itself twice
        #endif
        guard learned.tipsPending, !session.isPrivate, !session.isAgentPage,
              ["http", "https"].contains(session.url.scheme), let host = session.url.host else { return }
        learned.visited(host)
        consider()
    }

    /// Once things have been still for a moment. One wait, re-armed by the next event; no polling.
    private func consider() {
        guard card == nil, learned.tipAllowed() else { return }
        consideration?.cancel()
        consideration = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.offerTip() }
        }
    }

    private var idle: Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 5
            && NSEvent.pressedMouseButtons == 0
    }

    private func offerTip() {
        #if DEBUG
        let front = browser?.windowRegistry?.activeWindow
        UserDefaults.standard.set("card \(card != nil) allowed \(learned.tipAllowed()) welcome \(AlborWelcome.shared.isActive) active \(NSApp.isActive) idle \(idle) window \(front != nil) key \(front?.window?.isKeyWindow == true) full \(front?.window?.styleMask.contains(.fullScreen) == true)", forKey: "albor.debug.tip")
        #endif
        guard card == nil, waiting == nil, learned.tipAllowed(), !AlborWelcome.shared.isActive, NSApp.isActive, idle,
              AlborRamble.shared.phase == .idle, let browser,
              let window = browser.windowRegistry?.activeWindow, !window.isIncognito,
              // Full screen counts too (owner, 26 Dec 2026: none came). A video has a window of its own, so it is left alone.
              window.window?.isKeyWindow == true else { return }
        let tabs = browser.tabs
        // What fits the moment comes first; on the first day only the three that hide.
        let fitting = learned.isFirstDay() ? nil : splitTip(tabs, window) ?? favouritesTip(tabs, window) ?? spaceTip(tabs, window)
        guard let next = fitting ?? hiddenTip(window),
              let key = next.kind.tipKey else { return }
        learned.showedTip(key)
        show(next)
    }

    private func splitTip(_ tabs: TabsController, _ window: BrowserWindowState) -> Card? {
        guard learned.pending(.splitTip), window.shownSplit == nil, let shown = window.selectedItemID,
              let (a, b) = AlborTipRules.backAndForth(switches[window.id] ?? []), shown == a || shown == b else { return nil }
        let other = shown == a ? b : a
        guard tabs.item(other) != nil else { return nil }
        return Card(kind: .splitTip, window: window.id) { [weak browser, weak window] in
            if let window { browser?.splitManager.enterSplit(with: other, in: window) }
        }
    }

    private func favouritesTip(_ tabs: TabsController, _ window: BrowserWindowState) -> Card? {
        guard learned.pending(.favouritesTip) else { return nil }
        // Someone with a favourite already knows how.
        if tabs.orderedSpaces.contains(where: { !$0.isAgent && !tabs.favorites(of: $0.id).isEmpty }) {
            learned.mark(.favourites)
            learned.forgetVisits()
            return nil
        }
        guard let session = tabs.selectedSession(in: window), let host = session.url.host, let space = window.spaceID,
              AlborTipRules.openedOften(learned.visits[host] ?? []) else { return nil }
        let item = session.itemID
        return Card(kind: .favouritesTip, window: window.id) { [weak tabs] in
            if tabs?.item(item) != nil { tabs?.pin(item, to: .favorites(spaceID: space)) }
        }
    }

    private func spaceTip(_ tabs: TabsController, _ window: BrowserWindowState) -> Card? {
        guard learned.pending(.spaceTip) else { return nil }
        let spaces = tabs.orderedSpaces.filter { !$0.isAgent }
        if spaces.count > 1 { learned.mark(.spaces); return nil }
        let counts = spaces.map { space in
            tabs.items(inSpace: space.id).filter { tabs.section(of: $0.id) == .tabs(spaceID: space.id) }.count
        }
        guard AlborTipRules.wantsSpace(tabsPerSpace: counts) else { return nil }
        return Card(kind: .spaceTip, window: window.id) { [weak browser, weak window] in
            guard let browser, let window else { return }
            if !window.isSidebarVisible, UserDefaults.standard.string(forKey: AlborTabLayout.key) != AlborTabLayout.top.rawValue {
                browser.toggleSidebar(for: window)
            }
            withAnimation(NookDesign.Motion.standard) { window.spaceDraftTheme = .randomPreset() }
        }
    }

    private func hiddenTip(_ window: BrowserWindowState) -> Card? {
        [.pillTip, .tabCardTip, .wideTip].first { $0.tipKey.map(learned.pending) == true }.map { Card(kind: $0, window: window.id) }
    }
}

// MARK: - In the window

/// Lies over one window's content; only the card itself takes clicks.
struct AlborCoachLayer: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue

    @State private var room = CGSize.zero

    private var coach: AlborCoach { .shared }

    var body: some View {
        let card = coach.card.flatMap { $0.window == windowState.id && !windowState.isIncognito ? $0 : nil }
        ZStack {
            Color.clear.allowsHitTesting(false)
                .alborSpot("window")
                .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
            if let card {
                let spot = spot(card.kind)
                // Placed inside what fades, so a closing card stays where it was.
                AlborCoachStage(kind: card.kind, window: room, alignment: spot.alignment, insets: spot.insets)
                    .id(card.kind)
                    .transition(NookDesign.Motion.isReduced ? .identity : .opacity)
            }
        }
        .onAppear { coach.browser = browserManager }
        .onDisappear { coach.closed(windowState.id) }
        .onChange(of: AlborRamble.shared.phase) { coach.rambleRested() }
        .onChange(of: AlborTabCard.shared.itemID) { _, item in
            if item != nil, AlborTabCard.shared.windowID == windowState.id { coach.tried(.tabCardTip) }
        }
        .onChange(of: favourites) { old, new in if new > old { coach.madeFavourite(in: windowState.id) } }
        .onChange(of: tabsHidden) { _, hidden in coach.tried(.wideTip, step: hidden ? 1 : 2) }
        .onChange(of: windowState.isSidebarAIChatVisible) { _, open in
            if open, windowState.devPanelTab == .agent { coach.used(.ai, in: windowState) }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            coach.browser = browserManager
            if let word = note.object as? String { coach.debug(word, in: windowState) }
        }
        #endif
    }

    /// Counted only while its card is up.
    private var favourites: Int {
        guard coach.card?.kind == .favouritesTip, let space = windowState.spaceID else { return .max }
        return browserManager.tabs.favorites(of: space).count
    }

    private var tabsHidden: Bool {
        tabLayout == AlborTabLayout.top.rawValue ? AlborWindowUI.of(windowState.id).rowHidden : !windowState.isSidebarVisible
    }

    /// The sketch's placement lines, worked out from where the sidebar and panels are.
    private func spot(_ kind: AlborCoachKind) -> (alignment: Alignment, insets: EdgeInsets) {
        let left = nookSettings.sidebarPosition == .left
        let rail = windowState.isSidebarVisible && tabLayout != AlborTabLayout.top.rawValue ? windowState.sidebarWidth : 0
        /// `near`: from the sidebar's side of the window; else from the panels' side.
        func at(_ vertical: VerticalAlignment, near: Bool, _ x: CGFloat, top: CGFloat = 0, bottom: CGFloat = 0) -> (Alignment, EdgeInsets) {
            let leading = near == left
            return (Alignment(horizontal: leading ? .leading : .trailing, vertical: vertical),
                    EdgeInsets(top: top, leading: leading ? x : 0, bottom: bottom, trailing: leading ? 0 : x))
        }
        var besideNotes: CGFloat {
            let ui = AlborWindowUI.of(windowState.id)
            return ui.notesOpen ? ui.fittedNotesWidth(in: .of(windowState.id), settings: nookSettings, card: !nookSettings.hideWebContentBorder) + 20 : 16
        }
        switch kind {
        case .splitTip, .split: return at(.top, near: true, rail + 16, top: 96)      // by the split's name
        case .favouritesTip: return at(.top, near: true, rail + 8, top: 56)          // by the favourites
        case .spaceTip, .spaces: return at(.bottom, near: true, rail + 8, bottom: 16) // by the space icons, the sidebar left clear
        case .pillTip: return (.trailing, EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 64))
        case .tabCardTip: return at(.bottom, near: false, 16, bottom: 16)            // clear of the tab's own card
        case .wideTip: return (.bottom, EdgeInsets(top: 0, leading: 0, bottom: 24, trailing: 0))   // stays put as the tabs go
        case .notes: return at(.top, near: false, besideNotes, top: 56)              // beside the panel's top
        case .lecture, .call: return at(.bottom, near: false, besideNotes, bottom: 16)
        case .ramble: return (.bottom, EdgeInsets(top: 0, leading: left ? rail : 0, bottom: 72, trailing: left ? 0 : rail))
        case .peek: return at(.bottom, near: false, 16, bottom: 16)
        case .ai: return at(.bottom, near: false, 16, bottom: 128)                   // above the question field
        }
    }
}

// MARK: - Card

struct AlborCoachCard: View {
    static let width: CGFloat = 320

    let kind: AlborCoachKind

    @AppStorage(AlborPrefs.Key.pinsPeek) private var pinsPeek = true
    @Environment(\.alborSpaceAccent) private var spaceAccent
    @FocusState private var focused: Bool
    /// The tick's one beat, the light that leaves it, and its going.
    @State private var swell = 1.0
    @State private var pulse = 1.0
    @State private var leaves = false

    private var coach: AlborCoach { .shared }
    private var still: Bool { NookDesign.Motion.isReduced }
    private var done: Int { coach.done }

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.page), ended = coach.ended
        VStack(alignment: .leading, spacing: 0) {
            AlborTeachScene(kind.scene, still: NookDesign.Motion.isReduced, held: coach.ended)
            Group {
                Text(kind.title)
                    .font(NookDesign.Font.heading)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                Text(kind.line)
                    .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(kind.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            ZStack(alignment: .trailing) {
                                Text(verbatim: "\(index + 1).").opacity(index < done ? 0 : 1)
                                if index < done {
                                    AlborIcon(.check, size: 14).foregroundStyle(NookDesign.Surface.good)
                                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                                        .transition(NookDesign.Motion.isReduced ? .identity : .scale(scale: 0.3).combined(with: .opacity))
                                }
                            }
                            .frame(width: 14, alignment: .trailing)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                        // Brighter while the arrow in the window shows it.
                        .foregroundStyle(coach.card?.kind == kind && coach.pointing == index ? AnyShapeStyle(Color.primary) : AnyShapeStyle(NookDesign.Surface.glassSecondaryText))
                        .animation(NookDesign.Motion.standard, value: coach.pointing)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(index < done ? "Done" : "")
                    }
                }
                .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                .padding(.top, 8)
                if kind == .peek {   // it can open by itself, so the way to stop that is right here
                    Toggle(isOn: $pinsPeek) {
                        Text("Pinned tabs open links in Peek").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    .padding(.top, 12)
                }
                HStack(spacing: 8) {
                    if !kind.isTried {
                        Button(action: coach.accept) {
                            Text(kind.button)
                                .foregroundStyle(NookDesign.Surface.onAction(accent: spaceAccent))
                                .padding(.horizontal, 16)
                                .frame(height: 36)
                                .background(NookDesign.Surface.action(accent: spaceAccent), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                                .contentShape(Rectangle())
                        }
                    }
                    if kind.isTip {
                        Button(action: coach.dismiss) {
                            Text("Not now")
                                .foregroundStyle(NookDesign.Surface.glassSecondaryText)
                                .padding(.horizontal, kind.isTried ? 0 : 12)
                                .frame(height: 36)
                                .contentShape(Rectangle())
                        }
                    }
                }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .padding(.top, 12)
            }
            .font(.system(size: 14))
            .padding(.horizontal, 8)
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 16, trailing: 10))   // scene radius 10 in a 20 card
        .frame(width: Self.width)
        // Over: its words blur away as the glass draws in, and the tick comes out of the same blur.
        .blur(radius: ended && !still ? 14 : 0)
        .scaleEffect(ended && !still ? 0.6 : 1)
        .opacity(ended ? 0 : 1)
        .animation(.easeOut(duration: 0.3), value: ended)
        .accessibilityHidden(ended)
        .background {
            glass(NookDesign.Radius.shape(ended ? AlborCoachEnding.circle / 2 : NookDesign.Radius.page))
                .frame(maxWidth: ended ? AlborCoachEnding.circle : .infinity, maxHeight: ended ? AlborCoachEnding.circle : .infinity)
                .animation(still ? nil : AlborCoachEnding.morph, value: ended)
                .opacity(leaves ? 0 : 1)
        }
        .background {
            AlborDawnLight(size: CGSize(width: 340, height: 340), still: true)
                .scaleEffect(0.45 + 0.8 * pulse)
                .opacity(pulse < 1 ? 1 - pulse : 0)
        }
        .overlay { if ended { AlborCoachTick(leaves: leaves).transition(.identity) } }
        .scaleEffect(swell)
        .task(id: ended) { await end(ended) }
        .contentShape(shape)
        // Focus only when asked for (a click or Tab), so typing stays with the page.
        .focusable()
        .focused($focused)
        .onTapGesture { focused = true }
        .onKeyPress(.escape) { coach.dismiss(); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.title)
    }

    private func end(_ ended: Bool) async {
        leaves = false; swell = 1; pulse = 1
        guard ended else { return }
        func wait(_ seconds: Double) async -> Bool {
            try? await Task.sleep(for: .seconds(seconds))
            return !Task.isCancelled
        }
        guard await wait(AlborCoachEnding.beat) else { return }
        if !still {
            pulse = 0
            withAnimation(.easeOut(duration: 0.8)) { pulse = 1 }
            withAnimation(.easeOut(duration: 0.13)) { swell = 1.12 }
        }
        guard await wait(0.13) else { return }
        if !still { withAnimation(.spring(duration: 0.42, bounce: 0.3)) { swell = 1 } }
        guard await wait(AlborCoachEnding.leaves - AlborCoachEnding.beat - 0.13) else { return }
        withAnimation(.easeOut(duration: 0.24)) { leaves = true; if !still { swell = 0.85 } }
    }

    @ViewBuilder private func glass(_ shape: RoundedRectangle) -> some View {
        if #available(macOS 26, *) {
            Color.clear.alborGlass(.regular, in: shape)
        } else {
            Color.clear.nookFloatingSurface(in: shape)
        }
    }
}
