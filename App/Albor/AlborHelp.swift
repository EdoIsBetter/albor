// Licensed under GPL-3.0. See LICENSE.
//
//  AlborHelp.swift
//  Nook
//
//  Albor's tooltips are the AI panel's (owner, 24 Dec 2026): dark Liquid Glass, whatever the
//  appearance, drawn by `YabKeyTip`. A plain `.help` gets them too, here and in NookUI, so no
//  view of Nook's has to change. The system still draws the ones in menus and native toolbars.
//

import AlborYabPanel
import SwiftUI

extension View {
    /// A tooltip under this view, plus the shortcut when `action` has an enabled one.
    func alborHelp(_ text: String, _ action: ShortcutAction? = nil) -> some View {
        modifier(AlborHelp(text: text, action: action))
    }

    /// Every plain `.help` in the app.
    func help(_ text: String) -> some View { yabTip(text) }
}

private struct AlborHelp: ViewModifier {
    let text: String
    let action: ShortcutAction?
    @Environment(KeyboardShortcutManager.self) private var shortcuts: KeyboardShortcutManager?

    func body(content: Content) -> some View {
        content.yabTip(text, keys: action.flatMap { shortcuts?.shortcut(for: $0)?.keyCombination.displayString })
    }
}

#if DEBUG
extension Notification.Name {
    static let alborDebugTooltip = Notification.Name("alborDebugTooltip")
}
#endif
