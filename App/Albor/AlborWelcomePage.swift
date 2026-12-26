// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWelcomePage.swift
//  Albor
//
//  The welcome in the real window (owner, 26 Dec 2026): five questions where the new tab page would be,
//  until finished or skipped. From the approved sketch, docs/albor/sketches/onboarding/flow-src.html
//  (steps 2 to 5 and 7). The later steps are in AlborWelcomeSteps.swift.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

struct AlborWelcomePage: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) private var scheme

    private var welcome: AlborWelcome { .shared }
    private static var closedPanel = false

    /// The window's space's main-action colour, as WindowView works it out.
    private var accent: Color? {
        guard let id = windowState.spaceID, let space = browserManager.tabs.space(id) else { return nil }
        return space.alborKeyPoint(draft: windowState.spaceDraftTheme).map { .alborAction($0) }
    }

    var body: some View {
        let look = AlborWelcomeLook(accent: accent)
        GeometryReader { geo in
            if let step = welcome.step {
                let side = sidePadding(step, width: geo.size.width)
                ZStack(alignment: .bottom) {
                    ScrollView {
                        content(step, width: geo.size.width - side.leading - side.trailing, height: geo.size.height)
                            .padding(.leading, side.leading)
                            .padding(.trailing, side.trailing)
                            .padding(.top, 24)
                            .padding(.bottom, 56)   // clear of the bars and Skip
                            .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .leading)
                            .id(step)
                            // The old step goes at once; the new one's parts arrive in turn (`alborArrives`).
                            .transition(NookDesign.Motion.isReduced ? .identity
                                        : .asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.12))))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.never)   // the bar flashed whenever the tabs changed over (owner, 26 Dec 2026)
                    footer(step, leading: side.leading, look: look)
                }
                .animation(NookDesign.Motion.standard, value: step)
            }
        }
        .environment(\.alborWelcomeLook, look)
        // New windows open with the AI panel; the welcome asks about it first. Once a launch, so opening it stays possible.
        .onAppear {
            guard !Self.closedPanel else { return }
            Self.closedPanel = true
            windowState.isSidebarAIChatVisible = false
        }
        .background(scheme == .dark ? NookDesign.Surface.raised : AlborNewTab.paperLight)
    }

    @ViewBuilder
    private func content(_ step: AlborWelcome.Step, width: CGFloat, height: CGFloat) -> some View {
        switch step {
        case .tabs: AlborWelcomeTabs(pictureHeight: min(132, max(88, height - 340)))   // short window: Continue stays clear of the bars
        case .look: AlborWelcomeSpace(width: width)
        case .switches: AlborWelcomeSwitches(width: width)
        case .choices: AlborWelcomeChoices()
        case .links: AlborWelcomeLinks()
        }
    }

    /// The sketch's clamp(28px, 8%, 110px); the picker takes what it needs.
    private func sidePadding(_ step: AlborWelcome.Step, width: CGFloat) -> (leading: CGFloat, trailing: CGFloat) {
        let side = min(max(28, width * 0.08), 110).rounded()
        switch step {
        case .look:
            let fit = min(side, max(16, ((width - AlborWelcomeSpace.pickerWidth) / 2).rounded(.down)))
            return (fit, fit)
        default:
            return (side, side)
        }
    }

    private func footer(_ step: AlborWelcome.Step, leading: CGFloat, look: AlborWelcomeLook) -> some View {
        let at = AlborWelcome.Step.allCases.firstIndex(of: step) ?? 0
        return ZStack(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(Array(AlborWelcome.Step.allCases.enumerated()), id: \.element) { index, _ in
                    Capsule().fill(index <= at ? look.action.opacity(index == at ? 1 : 0.45) : Color.primary.opacity(0.12))
                        .frame(width: index == at ? 36 : 18, height: 4)
                }
            }
            .animation(NookDesign.Motion.panel, value: at)
            .accessibilityElement()
            .accessibilityLabel("Step \(at + 1) of \(AlborWelcome.Step.allCases.count)")
            .padding(.leading, leading)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)

            if step != .links {
                Button("Skip setup") {
                    welcome.finish()
                }
                .buttonStyle(AlborWelcomeQuietStyle(size: 13, height: 36))
                .padding(.trailing, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

// MARK: - Shared parts

struct AlborWelcomeLook {
    var accent: Color?
    var action: Color { NookDesign.Surface.action(accent: accent) }
    var onAction: Color { NookDesign.Surface.onAction(accent: accent) }
    /// A quiet ground.
    var faint: Color { action.opacity(0.07) }
}

extension EnvironmentValues {
    @Entry var alborWelcomeLook = AlborWelcomeLook()
}

struct AlborWelcomeHeading: View {
    let title: String
    let line: String
    var size: CGFloat = 40
    var titleGap: CGFloat = 10
    var gap: CGFloat = 26
    var measure: CGFloat = 440

    var body: some View {
        VStack(alignment: .leading, spacing: titleGap) {
            Text(title)
                .font(.system(size: size, weight: .semibold))
                .tracking(-0.02 * size)
                .accessibilityAddTraits(.isHeader)
            Text(line)
                .font(.system(size: 17))
                .lineSpacing(3)
                .foregroundStyle(.primary.opacity(0.7))
                .frame(maxWidth: measure, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .id(title)
        .transition(NookDesign.Motion.isReduced ? .identity : AnyTransition(.blurReplace))
        .padding(.bottom, gap)
        .alborArrives(0)
    }
}

/// A part of a step coming in, a moment after the one above it.
private struct AlborArrives: ViewModifier {
    let order: Int
    @State private var here = NookDesign.Motion.isReduced

    func body(content: Content) -> some View {
        content
            .opacity(here ? 1 : 0)
            .blur(radius: here ? 0 : 5)
            .offset(y: here ? 0 : 14)
            .onAppear {
                guard !here else { return }
                withAnimation(.interpolatingSpring(Spring(response: 0.55, dampingRatio: 0.92)).delay(0.05 + Double(order) * 0.075)) { here = true }
            }
    }
}

extension View {
    func alborArrives(_ order: Int) -> some View { modifier(AlborArrives(order: order)) }
}

/// The main action and, from the second step, a quiet Back.
struct AlborWelcomeButtons: View {
    var title = "Continue"
    var back = true
    var action: () -> Void = { AlborWelcome.shared.next() }
    var goBack: () -> Void = { AlborWelcome.shared.back() }

    var body: some View {
        HStack(spacing: 8) {
            Button(title, action: action).buttonStyle(AlborWelcomeGoStyle())
            if back { Button("Back", action: goBack).buttonStyle(AlborWelcomeQuietStyle()) }
        }
        .alborArrives(3)
    }
}

struct AlborWelcomeGoStyle: ButtonStyle {
    @Environment(\.alborWelcomeLook) private var look

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(look.onAction)
            .padding(.horizontal, 24)
            .frame(height: 46)
            .background(look.action, in: NookDesign.Radius.shape(NookDesign.Radius.control))
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.control))
            .scaleEffect(configuration.isPressed && !NookDesign.Motion.isReduced ? 0.97 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}

struct AlborWelcomeQuietStyle: ButtonStyle {
    var size: CGFloat = 15
    var height: CGFloat = 46

    func makeBody(configuration: Configuration) -> some View {
        AlborWelcomeQuietLabel(label: configuration.label, size: size, height: height)
    }
}

private struct AlborWelcomeQuietLabel<Label: View>: View {
    let label: Label
    let size: CGFloat
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
        label
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.primary.opacity(hovering ? 1 : 0.7))
            .padding(.horizontal, 14)
            .frame(height: height)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// A picture above its name, filled more strongly when chosen (no ring). The picture tells its story
/// while it is the chosen one, or under the pointer.
struct AlborWelcomeChoice<Picture: View>: View {
    let label: String
    let selected: Bool
    var corner: CGFloat = 20
    var inset: CGFloat = 12
    let action: () -> Void
    @ViewBuilder let picture: (_ playing: Bool) -> Picture
    @Environment(\.alborWelcomeLook) private var look
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                picture(selected || hovering)
                    .clipShape(NookDesign.Radius.shape(corner - inset))
                    .accessibilityHidden(true)
                HStack(spacing: 6) {
                    if selected {
                        AlborIcon(.check, size: 14)
                            .transition(NookDesign.Motion.isReduced ? .identity : .scale(scale: 0.3).combined(with: .opacity))
                    }
                    Text(label).font(.system(size: 14, weight: .semibold))
                }
                .opacity(selected ? 1 : 0.75)
            }
            .padding(inset)
            // A stronger fill for the chosen one, whatever the space's colour: a grey one must show too.
            .background {
                let shape = NookDesign.Radius.shape(corner)
                shape.fill(look.action.opacity(selected ? 0.2 : hovering ? 0.12 : 0.07))
                shape.fill(Color.primary.opacity(selected ? 0.12 : 0))
            }
            .contentShape(NookDesign.Radius.shape(corner))
        }
        .buttonStyle(AlborWelcomePressStyle())
        .onHover { hovering = $0 }
        .animation(NookDesign.Motion.hover(hovering), value: hovering)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(NookDesign.Motion.standard, value: selected)
    }
}

private struct AlborWelcomePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !NookDesign.Motion.isReduced ? 0.98 : 1)
            .animation(NookDesign.Motion.panel, value: configuration.isPressed)
    }
}

// MARK: - 1. Tabs

private struct AlborWelcomeTabs: View {
    let pictureHeight: CGFloat
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.alborWelcomeLook) private var look
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue
    /// The choice just made, while the window is still on its way to it.
    @State private var wanted: Bool?

    var body: some View {
        let top = wanted ?? (tabLayout == AlborTabLayout.top.rawValue)
        VStack(alignment: .leading, spacing: 0) {
            AlborWelcomeHeading(
                title: top ? "Your tabs are on top." : "Your tabs are on the side.",
                line: top ? "Just as before. The side gives pages the full height, and you can switch any time."
                    : "Pages get the full height, and every title stays readable. Prefer the top, as before? One click.")
            HStack(spacing: 16) {
                AlborWelcomeChoice(label: "Down the side", selected: !top, action: { choose(top: false) }) { playing in
                    picture(.sideTabs, playing)
                }
                AlborWelcomeChoice(label: "Across the top", selected: top, action: { choose(top: true) }) { playing in
                    picture(.topTabs, playing)
                }
            }
            .frame(maxWidth: 560)
            .padding(.bottom, 26)
            .alborArrives(1)
            AlborWelcomeButtons(back: false)
        }
        .animation(NookDesign.Motion.standard, value: top)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            if let word = note.object as? String, word == "welcome-top" || word == "welcome-side" { choose(top: word == "welcome-top") }
        }
        #endif
    }

    private func picture(_ story: AlborMovingStory, _ playing: Bool) -> some View {
        AlborMovingPicture(story: story, tint: look.action, playing: playing, reduced: NookDesign.Motion.isReduced).frame(height: pictureHeight)
    }

    /// The window itself changes over.
    private func choose(top: Bool) {
        guard wanted == nil, top != AlborTabLayout.isTop else { return }
        wanted = top
        Task {
            await AlborTabLayout.move(top: top, in: windowState)
            wanted = nil
        }
    }
}

// MARK: - 2. Look

private struct AlborWelcomeSpace: View {
    /// SpaceThemePanel's own wide width.
    static let pickerWidth: CGFloat = 600

    let width: CGFloat
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @State private var name = ""
    /// The space the field was filled from, so a late write never lands on another.
    @State private var spaceID: UUID?
    @State private var writing: Task<Void, Never>?
    @FocusState private var naming: Bool

    private var tabs: TabsController { browserManager.tabs }
    private var space: SpaceRecord? { windowState.spaceID.flatMap { tabs.space($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AlborWelcomeHeading(title: "Make it yours.",
                                line: "This is your first space: a set of tabs with its own colour. Add another for work any time.",
                                size: 34, titleGap: 4, gap: 16, measure: .infinity)
            if let space {
                Group {
                    if width >= Self.pickerWidth {
                        picker(space)
                    } else {
                        ScrollView(.horizontal) { picker(space) }
                    }
                }
                .padding(.bottom, 16)
                .alborArrives(1)
            }
            HStack(spacing: 8) {
                TextField("Personal", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .focused($naming)
                    .onSubmit(commit)
                    .padding(.horizontal, 14)
                    .frame(width: 220, height: 46)
                    .background(Color.primary.opacity(naming ? 0.09 : 0.05), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                    .accessibilityLabel("Space name")
                    .alborArrives(2)
                AlborWelcomeButtons()
            }
        }
        .onAppear(perform: load)
        .onChange(of: windowState.spaceID) { commit(); load() }
        .onChange(of: name) {
            writing?.cancel()   // one write (and one undo step) per pause, not per letter
            writing = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { commit() }
            }
        }
        .onDisappear(perform: commit)
    }

    private func picker(_ space: SpaceRecord) -> some View {
        SpaceThemePanel(theme: Binding {
            let now = tabs.space(space.id) ?? space
            return now.theme ?? SpaceTheme(accentHex: now.accentHex)
        } set: { tabs.setTheme($0, forSpace: space.id) }, wide: true)
        .id(space.id)
        .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.xl))
    }

    private func load() {
        spaceID = space?.id
        name = space?.name ?? ""
    }

    private func commit() {
        writing?.cancel()
        guard let spaceID, let space = tabs.space(spaceID) else { return }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = typed.isEmpty ? "Personal" : typed
        if new != space.name { tabs.updateSpace(spaceID, name: new, icon: nil, accentHex: nil) }
    }
}

// MARK: - 6. Links

private struct AlborWelcomeLinks: View {
    @Environment(\.alborWelcomeLook) private var look
    @EnvironmentObject private var browserManager: BrowserManager

    private var isDefault: Bool {
        guard let url = URL(string: "https://example.com"),
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return false }
        return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AlborWelcomeHeading(title: "Open links in Albor.",
                                line: "A link in Mail or Messages opens here, beside your other tabs. macOS asks you to confirm.")
            AlborMovingPicture(story: .link, tint: look.action, reduced: NookDesign.Motion.isReduced)
                .frame(height: 150)
                .frame(maxWidth: 440)
                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xl))
                .padding(.bottom, 26)
                .alborArrives(1)
            HStack(spacing: 8) {
                Button("Make Albor my default") {
                    browserManager.setAsDefaultBrowser()
                    AlborWelcome.shared.next()
                }
                .buttonStyle(AlborWelcomeGoStyle())
                Button("Not now") { AlborWelcome.shared.next() }.buttonStyle(AlborWelcomeQuietStyle())
                Button("Back") { AlborWelcome.shared.back() }.buttonStyle(AlborWelcomeQuietStyle())
            }
            .alborArrives(2)
        }
        .onAppear { if isDefault { AlborWelcome.shared.finish() } }
    }
}

// MARK: - Debug

extension View {
    /// `scripts/albor/cmd welcome-step:<tabs|look|switches|choices|links>` and `welcome-off`.
    /// On the page's frame, so it hears them while no welcome is showing.
    func alborWelcomeCommands() -> some View {
        #if DEBUG
        onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            guard let word = note.object as? String else { return }
            if word == "welcome-off" { AlborWelcome.shared.finish() }
            guard word.hasPrefix("welcome-step:"),
                  let step = AlborWelcome.Step(rawValue: String(word.dropFirst("welcome-step:".count))) else { return }
            AlborWelcome.shared.begin()
            while let now = AlborWelcome.shared.step, now != step { AlborWelcome.shared.next() }
        }
        #else
        self
        #endif
    }
}
