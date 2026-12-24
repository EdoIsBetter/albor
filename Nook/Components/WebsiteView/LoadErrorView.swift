// Licensed under GPL-3.0. See LICENSE.
//
//  LoadErrorView.swift
//  Nook
//
//  The page shown when a load fails before anything commits. Native buttons, so a page cannot
//  press them, and no way past a bad certificate.
//
//  Albor (owner, 24 Dec 2026, "Quiet", sketch error-pages.html): the new tab page with a sentence on
//  it: the same paper and faint mark, no picture. It also stands in for WebKit's "not secure" warning.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct LoadErrorView: View {
    let session: PageSession

    private static let textWidth: CGFloat = 400
    /// From the page's left edge: 56, less on a narrow page (a split, a peek).
    private static func margin(_ width: CGFloat) -> CGFloat { width < 480 ? 24 : 56 }

    var body: some View {
        if let error = session.loadError {
            let warning = session.httpWarningHost
            let copy = warning.map(Self.notEncrypted) ?? Self.copy(for: error, host: error.url.host ?? error.url.absoluteString)
            GeometryReader { geo in
                let margin = Self.margin(geo.size.width)
                VStack(alignment: .leading, spacing: 0) {
                    Text(copy.title)
                        .font(NookDesign.Font.display)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(copy.body)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: Self.textWidth, alignment: .leading)
                        .padding(.top, 8)
                    buttons(error, warns: warning != nil)
                        .padding(.top, 24)
                }
                .padding(.horizontal, margin)
                // A little above the middle, where the eye rests.
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .offset(y: -geo.size.height * 0.04)
                .background { AlborQuietGround(size: geo.size) }
                .clipped()
            }
        }
    }

    /// The safe way out is the main action wherever going on is a risk. No Return shortcut: it would take
    /// Return from the address bar.
    @ViewBuilder
    private func buttons(_ error: PageLoadError, warns: Bool) -> some View {
        HStack(spacing: 8) {
            if warns {
                Button("Continue to Site") { session.continueOverHTTP() }.buttonStyle(AlborSecondaryButtonStyle(frosted: true))
                if let leave { Button(leave) { session.leaveFailedLoad() }.buttonStyle(AlborPrimaryButtonStyle()) }
            } else if error.kind == .certificate, let leave {
                Button("Try Again") { session.retryFailedLoad() }.buttonStyle(AlborSecondaryButtonStyle(frosted: true))
                Button(leave) { session.leaveFailedLoad() }.buttonStyle(AlborPrimaryButtonStyle())
            } else {
                if let leave { Button(leave) { session.leaveFailedLoad() }.buttonStyle(AlborSecondaryButtonStyle(frosted: true)) }
                Button("Try Again") { session.retryFailedLoad() }.buttonStyle(AlborPrimaryButtonStyle())
            }
        }
        .fixedSize()
    }

    /// Nil for a restored tab that has not loaded yet: a launch while offline must not offer to close it.
    /// The warning always has a way out, as it did.
    private var leave: String? {
        if session.hasCommittedPage { return "Go Back" }
        if session.isDetached { return "Close" }
        return session.httpWarningHost != nil ? "Close Tab" : nil
    }

    private static func notEncrypted(_ host: String) -> (title: String, body: String) {
        ("\(host) isn't encrypted",
         "Others on your network could see or change what you send. Don't enter passwords or card details here.")
    }

    private static func copy(for error: PageLoadError, host: String) -> (title: String, body: String) {
        switch error.kind {
        case .offline:
            return ("You're offline", "Check your Wi-Fi, then try again.")
        case .hostNotFound:
            return ("Can't find \(host)", "Check the address for a typo.")
        case .noAnswer:
            return ("\(host) isn't answering", "The site may be down or busy. Try again in a moment.")
        case .certificate:
            return ("Can't confirm this is \(host)",
                    "Someone could be pretending to be this site, so Albor didn't open it.")
        case .other:
            return ("Can't open this page", error.message)
        }
    }
}

/// The new tab page's paper and faint big mark (AlborNewTabPage), without its choices of background.
private struct AlborQuietGround: View {
    let size: CGSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let side = AlborNewTab.watermark * AlborNewTab.boxPerGlyph
        ZStack {
            (dark ? NookDesign.Surface.raised : AlborNewTab.paperLight)
            Image("AlborPaper").resizable(resizingMode: .tile).opacity(dark ? 0.16 : 0.3)
            Image("AlborMark").resizable().renderingMode(.template)
                .foregroundStyle(dark ? Color.black.opacity(0.22) : Color(white: 0x88 / 255).opacity(0.06))
                .frame(width: side, height: side)
                .position(x: size.width + AlborNewTab.watermarkPastRight - AlborNewTab.watermark / 2,
                          y: size.height + AlborNewTab.watermarkPastBottom - AlborNewTab.watermark / 2)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
