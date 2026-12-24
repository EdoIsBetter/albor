// Licensed under GPL-3.0. See LICENSE.
//
//  DevPanelColumn.swift
//  Nook
//
//  The right column. The AI chat alone while Developer Mode is off; with it on, tabs for the chat,
//  the Console and the Network log of the window's selected page.
//

import AlborYabPanel
import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct DevPanelColumn: View {
    var stackAIPanels = false
    @Environment(\.alborPanelLineInset) private var lineInset
    @Environment(\.alborFlushPanels) private var flush
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var nookSettings

    private var tabs: [DevPanelTab] {
        nookSettings.showAIAssistant ? DevPanelTab.allCases : DevPanelTab.allCases.filter { $0 != .agent }
    }

    private var selectedTab: DevPanelTab {
        tabs.contains(windowState.devPanelTab) ? windowState.devPanelTab : tabs[0]
    }

    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focusOnOpen = true

    var body: some View {
        content
            // Closing the AI column (button, Esc or shortcut) gives the keyboard back to the page.
            .onDisappear { if focusOnOpen { returnFocusToPage() } }
    }

    /// Same as the "web-focus" debug command in WindowView: the selected page's web view becomes first responder.
    private func returnFocusToPage() {
        guard !windowState.isSidebarAIChatVisible else { return }   // only when the column really closed
        DispatchQueue.main.async {
            guard !windowState.isSidebarAIChatVisible,
                  let session = browserManager.tabs.selectedSession(in: windowState),
                  let web = browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id) else { return }
            web.window?.makeFirstResponder(web)
        }
    }

    @ViewBuilder private var content: some View {
        if !nookSettings.developerModeEnabled {
            panels
        } else {
            // The chat keeps its own margins inside the shared card; the tools get the same here.
            let side: CGFloat = flush ? 0 : 4, foot: CGFloat = flush ? 0 : NookDesign.Chrome.pageInset
            VStack(spacing: 0) {
                // The chat's scroll view runs up under the title band and would take the tab bar's clicks.
                tabBar.padding(.horizontal, side).padding(.top, foot).zIndex(1)
                Group { switch selectedTab {
                case .agent:
                    panels
                case .console:
                    DevConsoleView(capture: session?.devCapture, session: session)
                case .network:
                    DevNetworkView(capture: session?.devCapture, session: session)
                case .blocker:
                    DevBlockerView(capture: session?.devCapture, session: session)
                case .perf:
                    DevPerfView(capture: session?.devCapture, session: session)
                } }
                .padding(.horizontal, selectedTab == .agent ? 0 : side)
                .padding(.bottom, selectedTab == .agent ? 0 : foot)
            }
        }
    }

    /// Keep each panel's identity as the split changes orientation.
    private var panels: some View {
        let layout = AlborPanelLayout.of(windowState.id)
        let split = stackAIPanels ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return split {
            // By panel, not by place: the one that stays when the other closes is the same view.
            ForEach(layout.panels, id: \.self) { panel in
                let isSecond = layout.panels.first != panel
                if isSecond {
                    if stackAIPanels {
                        AlborPanelLine(axis: .horizontal, inset: lineInset)
                    } else {
                        AlborPanelDivider(width: Binding(get: { layout.secondWidth }, set: { layout.secondWidth = $0 }))
                            .zIndex(1)   // its grip reaches over both panels
                    }
                }
                SidebarAIChat(panel: panel)
                    .simultaneousGesture(TapGesture().onEnded { layout.activePanel = panel })
                    .frame(width: isSecond && !stackAIPanels ? layout.secondWidth : nil)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(isSecond ? "Second AI panel" : "AI panel")
                    .transition(isSecond ? .move(edge: stackAIPanels ? .bottom : .trailing).combined(with: .opacity) : .opacity)
            }
        }
    }

    private var session: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    private var tabBar: some View {
        HStack(spacing: NookDesign.Spacing.xxs) {
            ForEach(tabs, id: \.self) { tab in
                Button {
                    windowState.devPanelTab = tab
                } label: {
                    Text(tab.title)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(tab == selectedTab ? .primary : .secondary)
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .frame(height: NookDesign.Size.iconButton)
                        .nookRowSelection(tab == selectedTab)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button("Close", systemImage: "xmark") {
                withAnimation(YabPanelMotion.panel(open: false)) {
                    windowState.isSidebarAIChatVisible = false
                }
            }
            .nookIconButtons()
        }
        .padding(.horizontal, NookDesign.Spacing.md)
        .padding(.top, NookDesign.Spacing.md)
    }
}

private extension DevPanelTab {
    var title: String {
        switch self {
        case .agent: return "AI"
        case .console: return "Console"
        case .network: return "Network"
        case .blocker: return "Blocker"
        case .perf: return "Perf"
        }
    }
}

/// Shown in place of a tab's content when the page has no capture yet.
struct DevPanelEmpty: View {
    var body: some View {
        Text("Reload the page to capture it.")
            .font(NookDesign.Font.bodyRegular)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The line between two AI panels; dragging it moves width between them.
struct AlborPanelDivider: View {
    @Environment(\.alborPanelLineInset) private var lineInset
    @Binding var width: CGFloat

    var body: some View {
        AlborPanelLine(inset: lineInset)
            .frame(maxHeight: .infinity)
            // The sidebar's width line (owner, 23 Dec 2026), over the divider: the grip reaches 4 to each side.
            .overlay {
                AlborWidthLine(grip: 9, lineX: 4.75, width: $width, widths: AlborPanelLayout.widths, growsLeft: true)
            }
            .accessibilityHidden(true)
    }
}
