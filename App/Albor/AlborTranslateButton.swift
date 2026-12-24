// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTranslateButton.swift
//  Albor
//
//  Owner, 16 Dec 2026: a translate button on the toolbar while the page is in a language foreign
//  to the reader. One click translates; it then stays lit, and a click shows the original. It is
//  there whether or not the offer toast was dismissed. Shaped like the Downloads button: a
//  toolbar icon that appears when it has a job.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct AlborTranslateButton: View {
    let color: Color

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    private var session: PageSession? { browserManager.tabs.controllableSession(in: windowState) }

    var body: some View {
        let session = session
        let translated = session?.isTranslated ?? false
        let shown = session != nil && session?.canTranslate == true && (translated || session?.foreignLanguage != nil)
        Group {
            if shown, let session {
                Button { session.toggleTranslation() } label: {
                    Label { Text(translated ? "Show Original" : "Translate Page") } icon: { AlborIcon(.translate) }
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(color)
                .buttonStyle(NookIconButtonStyleAlbor(on: translated, radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
                .alborHelp(translated ? "Show original" : "Translate page")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(NookDesign.Motion.spring, value: shown)
        .animation(NookDesign.Motion.quick, value: translated)
    }
}
