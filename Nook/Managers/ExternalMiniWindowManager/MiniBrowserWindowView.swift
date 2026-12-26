// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import AppKit
import NookWeb
import NookDesign
import NookUI

struct MiniBrowserWindowView: View {
    let page: PageSession
    /// Whether the bar is dark, for the title and buttons on it.
    let barIsDark: (Bool?) -> Void
    @EnvironmentObject private var gradientColorManager: GradientColorManager
    @State private var showCopyToast = false

    /// Albor: the page's colour, as the main toolbar takes it (TopBarView); nil until the page has one.
    private var barColor: NSColor? { page.topBarBackgroundColor ?? page.pageBackgroundColor }

    var body: some View {
        // Albor: the page starts below the bar and never scrolls behind the title (owner, 25 Dec 2026).
        ZStack(alignment: .top) {
            DetachedPageHost(page: page)
            LoadErrorView(session: page)
            BlockedPageView(session: page)
            TranslationTaskHost(session: page)
            if let webView = page.webView {
                PageLoadBar(webView: webView, tint: gradientColorManager.accentColor)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: NookDesign.Surface.alborWin), ignoresSafeAreaEdges: [])
        .background(Color(nsColor: barColor ?? NookDesign.Surface.alborWin))   // up under the title and buttons
        .animation(NookDesign.Motion.standard, value: barColor)
        .onChange(of: barColor, initial: true) { _, color in barIsDark(color?.isPerceivedDark) }
        .overlay(alignment: .bottom) {
            if showCopyToast {
                CopyURLToast()
                    .padding(.bottom, NookDesign.Spacing.xxxl)
            }
        }
        .animation(NookDesign.Motion.standard, value: showCopyToast)
        .onReceive(NotificationCenter.default.publisher(for: .miniWindowCopiedURL, object: page)) { _ in
            showCopyToast = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                showCopyToast = false
            }
        }
    }
}

extension Notification.Name {
    /// Posted with the page as object when Copy URL ran on a mini window.
    static let miniWindowCopiedURL = Notification.Name("nook.miniWindowCopiedURL")
}
