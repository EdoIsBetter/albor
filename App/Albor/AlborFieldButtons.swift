// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFieldButtons.swift
//  Albor
//
//  The address field's page buttons (owner, 5 Dec 2026), shown while the pointer is over the
//  field, as in Dia: Copy link, Split view, and the bookmark star. Site controls, the fourth,
//  stays in its own place after the pinned extensions. TopBarView fades them.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct AlborFieldHoverButtons: View {
    let size: CGFloat
    /// The buttons follow the page's colour; the split list follows the window's.
    let windowScheme: ColorScheme
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        HStack(spacing: 0) {
            AlborFieldButton(icon: .link, size: size, help: "Copy link", action: .copyCurrentURL) {
                browserManager.copyCurrentURL()
            }
            AlborFieldButton(icon: .split, size: size, help: windowState.shownSplit == nil ? "Open split view" : "Close split view",
                             filled: windowState.shownSplit != nil, on: splitting.wrappedValue) {
                toggleSplit()
            }
            // The list the tab card's split button opens, for the tab you're on (owner, 24 Dec 2026).
            .popover(isPresented: splitting, arrowEdge: .bottom) {
                if let current = windowState.selectedItemID {
                    AlborTabList(isPresented: splitting,
                                 adding: { browserManager.splitManager.add($0, beside: current, in: windowState) },
                                 beside: current)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(\.colorScheme, windowScheme)
                }
            }
            AlborBookmarkStar(size: size)
        }
        .onDisappear { if splitting.wrappedValue { splitting.wrappedValue = false } }
    }

    /// Kept with the window, so the field's buttons stay shown under the list.
    private var splitting: Binding<Bool> {
        let ui = AlborWindowUI.of(windowState.id)
        return Binding(get: { ui.splitListOpen }, set: { ui.splitListOpen = $0 })
    }

    /// No split: the list of tabs to put beside this one. In a split: back to one page.
    private func toggleSplit() {
        if windowState.shownSplit != nil {
            browserManager.splitManager.separate(in: windowState)
        } else if windowState.selectedItemID != nil {
            splitting.wrappedValue.toggle()
        }
    }
}

/// One of the field's round buttons, drawn like the bookmark star beside it.
struct AlborFieldButton: View {
    let icon: AlborIconName
    let size: CGFloat
    let help: String
    var filled = false
    /// Its list is open.
    var on = false
    var action: ShortcutAction? = nil
    let perform: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: perform) {
            AlborIcon(icon, size: size > 26 ? 14 : 13, filled: filled)
                .foregroundStyle(Color.secondary)
                .frame(width: size, height: size)
                .background(NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius).fill(hovering || on ? NookDesign.Surface.fill : .clear))
                .contentShape(NookDesign.Radius.shape(TopBarMetrics.fieldButtonRadius))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .environment(\.alborIconHover, hovering)
        .alborHelp(help, action)
        .accessibilityLabel(help)
    }
}
