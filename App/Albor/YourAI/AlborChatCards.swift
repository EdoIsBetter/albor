// Licensed under GPL-3.0. See LICENSE.
//
//  AlborChatCards.swift
//  Albor
//
//  A live card handed to the Yab panel (AlborYabBridge): the real setting (AlborSettingCard) or a plan's
//  install and sign-in (AlborConnectCard), with every environment value they read. The colour scheme is left
//  alone: it is the one of the panel the card stands in.
//

import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI

struct AlborChatCard: View {
    enum Kind {
        case setting(String)
        case connect(AlborPlan)
    }
    let kind: Kind
    /// Space above the card, only when it draws something.
    var top: CGFloat = 0
    // Weak: the panel keeps its cards as long as the app runs, longer than a window.
    weak var windowState: BrowserWindowState?
    weak var tabs: TabsController?
    weak var settings: NookSettingsService?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let windowState, let tabs, let settings, !done {
            card
                .padding(.top, top)
                .environment(windowState)
                .environment(tabs)
                .environment(\.nookSettings, settings)
                .environment(\.alborSpaceTint, tint(windowState, tabs))
                .environment(\.alborSpaceAccent, accent(windowState, tabs))
                .tint(ink(windowState, tabs))
                .accentColor(ink(windowState, tabs))
        }
    }

    /// A plan that became ready needs no connecting: nothing is drawn.
    private var done: Bool {
        guard case .connect(let plan) = kind else { return false }
        return AlborYourAI.shared.readyPlans.contains(plan)
    }

    @ViewBuilder private var card: some View {
        switch kind {
        case .setting(let id): AlborSettingCard(id: id, style: .chat)
        case .connect(let plan): AlborConnectCard(plan: plan, style: .chat)
        }
    }

    // The space's colours, as WindowView sets them for the rest of the window.
    private func tint(_ window: BrowserWindowState, _ tabs: TabsController) -> Color? {
        guard !window.isIncognito, let id = window.spaceID, let space = tabs.space(id) else { return nil }
        if let theme = window.spaceDraftTheme ?? space.theme,
           let first = theme.resolve(systemDark: scheme == .dark, dimmed: false).stops.first {
            return Color(.sRGB, red: first.r, green: first.g, blue: first.b)
        }
        return SpaceGradient.accent(hex: space.accentHex).primaryColor
    }

    private func accent(_ window: BrowserWindowState, _ tabs: TabsController) -> Color? {
        guard !window.isIncognito, let id = window.spaceID, let space = tabs.space(id) else { return nil }
        return space.alborKeyPoint(draft: window.spaceDraftTheme).map { .alborAction($0) }
    }

    private func ink(_ window: BrowserWindowState, _ tabs: TabsController) -> Color? {
        tint(window, tabs).map { NookDesign.Surface.readable($0, minimum: 3) }
    }
}
