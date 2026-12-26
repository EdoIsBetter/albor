// Licensed under GPL-3.0. See LICENSE.
//
//  TranslateOfferView.swift
//  Nook
//
//  The invisible host whose .translationTask gives a page a session that can download a language
//  pair. The button and card are in AlborTranslateButton.swift.
//

import SwiftUI
import Translation
import NookWeb

/// Runs a translation that needs the system's download sheet. Keyed by the page, so switching
/// tabs ends the old page's task and coming back resumes it.
struct TranslationTaskHost: View {
    let session: PageSession

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .translationTask(session.translationRequest) { translator in
                await session.runTranslation(with: translator)
            }
            .id(session.itemID)
    }
}

