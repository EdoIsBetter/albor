import AppKit
import Combine
import SwiftUI
import YabStore

/// The host supplies Albor's saved-chat payload. The panel view remains the original ChatColumn.
@MainActor
public final class AlborOriginalPanelMount {
    private let browser: Browser
    /// Albor host hook: 0 for a window's first panel, 1 for the second beside it. Each is its own Browser.
    private let panel: Int
    private static var loadedDemo = false

    /// Albor's stores: the installed app's and Debug's (App/Main.swift).
    nonisolated static var isPreview: Bool { Store.world == "albor-panel" || Store.world == "albor-panel-probe" }

    public init(panel: Int = 0) {
        browser = Browser(windowID: UUID())
        self.panel = panel
    }

    /// Smoke-test entry point. Copy only a made-up chat into Yab's isolated test world.
    public func makePreview(savedConversation data: Data, width: CGFloat = 380) throws -> NSView {
        guard Store.testing, Self.isPreview else { throw PreviewError.testProfileRequired }
        // Albor host hook: Albor's saved chats are the history, answered by Albor's assistants
        // (AlborHost). The synthetic demo chat (albor-panel-demo.json) is no longer loaded.
        AlborHost.isOn = true
        LiquidGlass.alone = true
        AlborHost.register(browser, panel: panel)
        browser.chatPinned = nil
        browser.chatOpen = true
        return InteractivePanel(browser: browser, panel: panel, width: width)
    }

    private final class InteractivePanel: NSView {
        private let browser: Browser
        private let panel: ChatColumnView
        private var changes: Set<AnyCancellable> = []
        private var picker: StagedHost?
        /// Albor host hook: what the panel asks (rename, archive, delete a chat), over the window as Yab's own.
        private var question: NSHostingView<QuestionLayer>?
        private enum ProjectOverlay: Equatable {
            case form
            case details(String)
        }

        private var projectOverlay: (kind: ProjectOverlay, view: StagedHost)?
        private let index: Int
        /// Albor host hook: the note that stands in for a chat the other panel shows, and the click watch.
        private var elsewhere: StagedHost?
        private var activity: Any?
        private var keys: Any?

        init(browser: Browser, panel index: Int, width: CGFloat) {
            self.browser = browser
            self.index = index
            panel = ChatColumnView(browser: browser, corner: Radius.surface, width: width)
            super.init(frame: .zero)
            wantsLayer = true
            panel.autoresizingMask = [.width, .height]
            addSubview(panel)
            panel.slide(shown: true)

            browser.changes(\.chatOpen).dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] open in if !open { self?.notify("AlborOriginalPanelClose") } }
                .store(in: &changes)
            // Albor host hook: what this panel shows or will ask, for Albor, and the note for a chat the other panel has.
            Publishers.Merge(browser.changes(\.chatPinned).map { _ in () }, browser.changes(\.chatShown).map { _ in () })
                .receive(on: DispatchQueue.main)
                .sink { _ in AlborHost.shownChanged(browser) }
                .store(in: &changes)
            browser.changes(\.chatNext).receive(on: DispatchQueue.main)
                .sink { _ in AlborHost.announce(browser) }
                .store(in: &changes)
            NotificationCenter.default.publisher(for: Notification.Name("AlborHost.shownChanged"))
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.updateElsewhere() }
                .store(in: &changes)
            Publishers.Merge4(
                browser.changes(\.chatProjectSheet).map { _ in () },
                browser.changes(\.chatProjectInfo).map { _ in () },
                browser.changes(\.chatProject).map { _ in () },
                browser.changes(\.chatHistory).map { _ in () }
            )
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateProjectOverlay() }
            .store(in: &changes)
            Questions.shared.$current.receive(on: DispatchQueue.main)
                .sink { [weak self] asked in self?.showQuestion(asked) }
                .store(in: &changes)
            browser.changes(\.modelPicker).dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] request in self?.showPicker(request) }
                .store(in: &changes)
        }

        required init?(coder: NSCoder) { nil }

        /// Albor host hook: edge to edge, the panel drops its box (called by name from Albor).
        @objc func alborSetFlush(_ on: NSNumber) {
            guard let edges = AlborHost.mount(of: browser)?.edges, edges.flush != on.boolValue else { return }
            edges.flush = on.boolValue
        }

        /// Albor host hook: the colour of the card the panel stands on (called by name from Albor).
        @objc func alborSetGround(_ color: NSColor) {
            guard let edges = AlborHost.mount(of: browser)?.edges, edges.ground != color else { return }
            edges.ground = color
        }

        override func layout() {
            super.layout()
            panel.frame = bounds
            // Albor host hook: the column is as wide as the room given it. At a fixed 380 it ran past the window.
            if bounds.width > 0 { panel.dress(corner: Radius.surface, width: bounds.width, leading: browser.chatLeads) }
        }

        /// The picker hangs on the window's frame view, outside this view, so it is told the panel's light or dark.
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            picker?.appearance = effectiveAppearance
            question?.appearance = effectiveAppearance
            if window != nil { AlborHost.isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                picker?.removeFromSuperview()   // no window left to fade in
                picker = nil
                // The panel gone, nothing would show what it asks: that is a no.
                if question != nil { showQuestion(nil); Questions.shared.answer(false) }
                if let activity { NSEvent.removeMonitor(activity) }
                activity = nil
                if let keys { NSEvent.removeMonitor(keys) }
                keys = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            AlborHost.isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            AlborHost.sync(window) // Albor host hook: Albor sends its chats and models
            AlborHost.announce(browser)
            updateElsewhere()
            DispatchQueue.main.async { [weak self] in if let self { AlborHost.seen(self.browser) } }
            // Albor host hook: ⇧Esc hides the chat, as its menu says, wherever the keyboard is.
            if keys == nil {
                keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                    let hides = MainActor.assumeIsolated { self?.hides(event) == true }
                    if hides { MainActor.assumeIsolated { self?.browser.moveChat(open: false) } }
                    return hides ? nil : event
                }
            }
            // Albor host hook: a click in this panel makes it the one Albor's commands follow.
            if activity == nil {
                activity = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                    MainActor.assumeIsolated {
                        guard let self, event.window === self.window,
                              self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return }
                        AlborHost.tell(self.browser, "AlborPanel.active", [:])
                    }
                    return event
                }
            }
        }

        /// ⇧Esc in this window; of two panels, for the one with the keyboard, else the second.
        private func hides(_ event: NSEvent) -> Bool {
            guard event.keyCode == 53, let window, event.window === window,
                  event.modifierFlags.intersection([.shift, .command, .option, .control]) == .shift else { return false }
            let panels = AlborHost.panels(in: window)
            guard panels.count > 1 else { return true }
            let holder = panels.first { browser in
                (window.firstResponder as? NSView).map { view in browser.chatColumnView.map(view.isDescendant(of:)) ?? false } ?? false
            }
            return holder.map { $0 === browser } ?? (index == 1)
        }

        private func notify(_ name: String) {
            guard let window else { return }
            NotificationCenter.default.post(name: Notification.Name(name), object: window, userInfo: ["panel": index])
        }

        /// Albor host hook: a chat is shown in one panel only; the later one says so instead of showing it twice.
        private func updateElsewhere() {
            defer { veilColumn() }
            let needed = window != nil && AlborHost.shownElsewhere(browser)
            if needed, elsewhere == nil {
                let view = StagedHost(ElsewhereNote(browser: browser), transition: ChatColumn.haze(depth: 1.03), motion: Motion.chatIn, covers: true)
                view.frame = bounds
                addSubview(view, positioned: .above, relativeTo: nil)
                view.enter()
                elsewhere = view
            } else if !needed, let view = elsewhere {
                view.leave()
                elsewhere = nil
            }
        }

        /// Albor host hook: what stands in the column's place has no ground of its own, which showed as a second
        /// card over the one the panels share; the column fades from behind it instead (owner, 24 Dec 2026).
        private func veilColumn() {
            let away: CGFloat = projectOverlay != nil || elsewhere != nil ? 0 : 1
            guard panel.alphaValue != away else { return }
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { panel.alphaValue = away; return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = away == 0 ? 0.15 : 0.3
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                panel.animator().alphaValue = away
            }
        }

        private func updateProjectOverlay() {
            defer { veilColumn() }
            let kind: ProjectOverlay?
            if browser.chatProjectSheet {
                kind = .form
            } else if browser.chatHistory, browser.chatProjectInfo, let project = browser.chatProjects.project(browser.chatProject) {
                kind = .details(project.id)
            } else {
                kind = nil
            }
            guard kind != projectOverlay?.kind else { return }
            projectOverlay?.view.leave()
            projectOverlay = nil
            guard let kind else { return }

            // As the column's own: the form grows out of its button, a screen comes through a haze.
            let root: AnyView, transition: AnyTransition
            switch kind {
            case .form:
                transition = ChatColumn.sheetMove
                root = AnyView(ChatNewProjectSheet(browser: browser))
            case .details(let id):
                transition = ChatColumn.haze(depth: 1.03)
                root = AnyView(ProjectDetails(browser: browser, id: id, projects: browser.chatProjects))
            }
            // AppKit places this above the chat's nested hosting views so its controls get the click.
            let surface = root.frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            let view = StagedHost(surface.alborPanelSizing(), transition: transition, motion: Motion.chatIn, covers: true)
            view.frame = bounds
            addSubview(view, positioned: .above, relativeTo: panel)
            view.enter()
            projectOverlay = (kind, view)
        }

        private func showQuestion(_ asked: Question?) {
            guard let asked, let window, asked.place != .settings, asked.anchor == nil,
                  Questions.shared.stands(in: window), AlborHost.drawsQuestions(browser),
                  let inner = window.contentView, let content = inner.superview ?? Optional(inner) else {
                question?.removeFromSuperview()
                question = nil
                return
            }
            guard question == nil else { return }
            let view = NSHostingView(rootView: QuestionLayer(browser: browser))
            view.sizingOptions = []
            view.safeAreaRegions = []   // the toolbar is dimmed too
            view.appearance = effectiveAppearance
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view, positioned: .above, relativeTo: nil)
            question = view
        }

        private func showPicker(_ request: ModelPickerRequest?) {
            picker?.leave()
            picker = nil
            // Albor host hook: Albor's content view is a SwiftUI hosting view, which never draws a subview added to it; its frame view does.
            guard let request, let inner = window?.contentView, let content = inner.superview ?? Optional(inner) else { return }
            // The layer's own transition, on the curve the model line opens it with.
            let view = StagedHost(ModelPickerLayer(browser: browser, request: request), transition: .opacity.combined(with: .scale(scale: 0.98)),
                                  motion: Motion.chatQuick, safeArea: true)
            view.appearance = effectiveAppearance
            view.frame = content.bounds
            content.addSubview(view, positioned: .above, relativeTo: nil)
            view.enter()
            picker = view
        }
    }

    private final class Stage: ObservableObject { @Published var up = false }

    private struct Staged: View {
        @ObservedObject var stage: Stage
        let content: AnyView
        let transition: AnyTransition

        var body: some View {
            ZStack { if stage.up { content.transition(transition) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Albor host hook: what the mount lays over the column (AppKit, so its controls get the clicks) comes and
    /// goes with the transition the original gives it. Put in and taken out whole, none of them ever played.
    private final class StagedHost: NSHostingView<Staged> {
        private let stage: Stage
        private let motion: Animation?
        private var leaving = false
        /// Stands in the column's place: clicks beside its controls stay here, not on the column faded behind.
        private let covers: Bool

        init(_ content: some View, transition: AnyTransition, motion: Animation, safeArea: Bool = false, covers: Bool = false) {
            let stage = Stage()
            self.stage = stage
            self.covers = covers
            self.motion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : motion
            super.init(rootView: Staged(stage: stage, content: AnyView(content), transition: transition))
            sizingOptions = []
            if !safeArea { safeAreaRegions = [] }
            autoresizingMask = [.width, .height]
        }

        @available(*, unavailable) required init(rootView: Staged) { fatalError() }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        /// Drawn once without it first: a view there from the start has nothing to come from.
        func enter() {
            layoutSubtreeIfNeeded()
            DispatchQueue.main.async { [self] in
                guard !leaving else { return }
                withAnimation(motion) { stage.up = true }
            }
        }

        /// It takes no clicks or keys from here on, and goes once it has faded.
        func leave() {
            leaving = true
            if let held = window?.firstResponder as? NSView, held.isDescendant(of: self) { window?.makeFirstResponder(nil) }
            guard motion != nil, stage.up else { return removeFromSuperview() }
            withAnimation(motion) { stage.up = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in removeFromSuperview() }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            if leaving { return nil }
            return super.hitTest(point) ?? (covers && frame.contains(point) ? self : nil)
        }
    }

    /// Albor host hook: in the place of a chat the other panel is showing.
    private struct ElsewhereNote: View {
        let browser: Browser

        var body: some View {
            VStack(spacing: 12) {
                Text(AlborHost.provider(browser) == "mac" ? "Albor AI is open in the other panel." : "This chat is open in the other panel.")
                    .chatFont(13)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button("New Chat Here") { browser.newChat() }
                        .buttonStyle(.yab(.secondary, .regular))
                    Button("Hide Panel") { browser.hideChat() }
                        .buttonStyle(.yab(.quiet, .regular))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .alborPanelSizing()
        }
    }

    private struct ProjectDetails: View {
        let browser: Browser
        let id: String
        @ObservedObject var projects: Projects

        var body: some View {
            if let project = projects.project(id) {
                ChatProjectCard(browser: browser, project: project)
            }
        }
    }

    static func requestTabScreenshot(in window: NSWindow, panel: Int = 0, reply: @escaping @MainActor (NSImage?) -> Void) {
        NotificationCenter.default.post(name: Notification.Name("AlborOriginalPanelScreenshot"),
                                        object: window, userInfo: ["reply": reply, "panel": panel])
    }

    static func showScreenshotUnavailable(in window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn’t take a screenshot of this tab"
        alert.informativeText = "Select a loaded webpage without filled password or payment fields and try again."
        alert.beginSheetModal(for: window)
    }

    static func showSendUnavailable(in window: NSWindow?) {
        guard let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Live chat is unavailable in this preview"
        alert.informativeText = "You can explore the panel and type a draft. Sending through Albor is still being connected."
        alert.beginSheetModal(for: window)
    }

    private enum PreviewError: Error { case testProfileRequired }

    private struct SavedConversation: Decodable {
        let id: String
        let title: String
        let plan: String?
        let created: Date
        let updated: Date
        let messages: [Message]

        struct Message: Decodable {
            let role: String
            let content: String
            let timestamp: Date
        }
    }
}

@_cdecl("albor_yab_original_make_panel")
@MainActor
public func albor_yab_original_make_panel(
    _ bytes: UnsafeRawPointer?, _ count: Int, _ width: Double, _ panel: Int
) -> UnsafeMutableRawPointer? {
    guard AlborOriginalPanelMount.isPreview,
          let bytes, count > 0 else { return nil }
    do {
        let view = try AlborOriginalPanelMount(panel: panel).makePreview(
            savedConversation: Data(bytes: bytes, count: count), width: CGFloat(width)
        )
        return Unmanaged.passRetained(view).toOpaque()
    } catch {
        NSLog("Albor AI panel failed to mount: %@", String(describing: error))
        return nil
    }
}

