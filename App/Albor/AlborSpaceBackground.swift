// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSpaceBackground.swift
//  Albor
//
//  The window (and auto-hide card) fill, following a space swipe under the fingers, as Arc does.
//
//  The space pager tracks a swipe in its own event loop, and SwiftUI does not redraw until that
//  loop ends, so a SwiftUI blend only appeared after the swipe. Core Animation does commit during
//  it (that is how the pages move), so the neighbouring spaces' fills are prepared at rest as
//  layers and the pager sets their opacity directly (`AlborSwipeCenter.update`).
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct AlborSpaceBackground: View {
    @Environment(BrowserWindowState.self) private var windowState
    let tabs: TabsController
    let isActive: Bool
    /// The auto-open sidebar: its glass frosts the page under it (SpaceChromeBackground).
    var overPage = false
    /// The hidden row of tabs' card, over the toolbar: its glass frosts the desktop.
    var overBar = false

    var body: some View {
        let current = windowState.spaceID
        let (previous, next) = neighbours(of: current)
        ZStack {
            fill(for: current)
            AlborSwipeBlend(
                windowID: windowState.id,
                current: current, previous: previous, next: next,
                previousFill: AnyView(fill(for: previous).environment(windowState)),
                nextFill: AnyView(fill(for: next).environment(windowState)))
        }
    }

    /// The spaces either side of this one, in the pager's order.
    private func neighbours(of id: UUID?) -> (UUID?, UUID?) {
        guard !windowState.isIncognito, let id else { return (nil, nil) }
        let ids = tabs.orderedSpaces.map(\.id).filter { $0 != tabs.agentSpaceID }
        guard let index = ids.firstIndex(of: id) else { return (nil, nil) }
        return (index > 0 ? ids[index - 1] : nil, index + 1 < ids.count ? ids[index + 1] : nil)
    }

    @ViewBuilder
    private func fill(for spaceID: UUID?) -> some View {
        let theme = theme(for: spaceID)
        // Solid in full screen: there is no desktop behind the window to show through.
        SpaceChromeBackground(theme: theme, accent: accent(for: spaceID), isActive: isActive,
                              blursBehind: overPage || !AlborWindowUI.of(windowState.id).fullScreen, overPage: overPage,
                              overBar: overBar && !AlborWindowUI.of(windowState.id).fullScreen)
            .spaceThemeAppearance(theme)
    }

    /// The space's theme. Private windows and the Agent space never take one; a theme being
    /// edited previews in place of the window's own.
    private func theme(for spaceID: UUID?) -> SpaceTheme? {
        guard !windowState.isIncognito else { return nil }
        if spaceID == windowState.spaceID, let draft = windowState.spaceDraftTheme { return draft }
        guard let spaceID, spaceID != tabs.agentSpaceID else { return nil }
        return tabs.space(spaceID)?.theme
    }

    private func accent(for spaceID: UUID?) -> Color { Self.accent(of: spaceID, tabs: tabs, incognito: windowState.isIncognito) }

    static func accent(of spaceID: UUID?, tabs: TabsController, incognito: Bool) -> Color {
        if incognito { return SpaceGradient.incognito.primaryColor }
        guard let spaceID, let hex = tabs.space(spaceID)?.accentHex else { return SpaceGradient.default.primaryColor }
        return SpaceGradient.accent(hex: hex).primaryColor
    }
}

// MARK: - Live blend

/// Where the pager hands each swipe position to the window's blend layers.
@MainActor
enum AlborSwipeCenter {
    private static var views: [UUID: NSHashTable<AlborSwipeBlendView>] = [:]

    static func register(_ view: AlborSwipeBlendView, window: UUID) {
        // A class value: the table has to be stored, `default:` alone would drop it.
        let table = views[window] ?? .weakObjects()
        table.add(view)
        views[window] = table
    }


    /// Called from the pager on every step of a swipe, and with nil when it lets go.
    static func update(window: UUID, swipe: SpaceSwipe?) {
        views[window]?.allObjects.forEach { $0.apply(swipe) }
    }
}

struct AlborSwipeBlend: NSViewRepresentable {
    let windowID: UUID
    let current: UUID?
    let previous: UUID?
    let next: UUID?
    let previousFill: AnyView
    let nextFill: AnyView

    func makeNSView(context: Context) -> AlborSwipeBlendView { AlborSwipeBlendView() }

    func updateNSView(_ view: AlborSwipeBlendView, context: Context) {
        view.current = current
        view.previous = previous
        view.next = next
        view.previousHost.rootView = previousFill
        view.nextHost.rootView = nextFill
        AlborSwipeCenter.register(view, window: windowID)
    }
}

final class AlborSwipeBlendView: NSView {
    var current: UUID?
    var previous: UUID?
    var next: UUID?
    let previousHost = NSHostingView(rootView: AnyView(EmptyView()))
    let nextHost = NSHostingView(rootView: AnyView(EmptyView()))
    private var fadeToken = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for host in [previousHost, nextHost] {
            host.safeAreaRegions = []
            host.autoresizingMask = [.width, .height]
            host.frame = bounds
            host.wantsLayer = true
            host.alphaValue = 0
            addSubview(host)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Pure paint: clicks go to the window background beneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ swipe: SpaceSwipe?) {
        fadeToken &+= 1
        guard let swipe else {
            // Let go: the window switches space in the same moment, and SwiftUI crossfades the
            // base fill; these fade under it. A short hold so the base gets there first.
            let token = fadeToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, self.fadeToken == token else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.3
                    context.allowsImplicitAnimation = true
                    self.previousHost.animator().alphaValue = 0
                    self.nextHost.animator().alphaValue = 0
                }
            }
            return
        }
        var toPrevious: CGFloat = 0, toNext: CGFloat = 0
        let progress = CGFloat(min(max(swipe.progress, 0), 1))
        if swipe.from == current, swipe.to == next { toNext = progress }
        else if swipe.to == current, swipe.from == previous { toPrevious = 1 - progress }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previousHost.alphaValue = toPrevious
        nextHost.alphaValue = toNext
        CATransaction.commit()
    }
}
