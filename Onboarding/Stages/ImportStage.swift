// Licensed under GPL-3.0. See LICENSE.
//
//  ImportStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import AppKit
import NookDesign
import SwiftUI

enum Browsers {
    case arc
    case chrome
    case safari
    case dia
    case firefox
    case zen
}

struct ImportStage: View {
    @Binding var selectedBrowser: Browsers
    @Environment(\.alborSpaceTint) private var envTint
    private var spaceTint: Color { envTint ?? .white }

    /// Albor: each browser's own icon, taken from the app on this Mac; browsers that aren't
    /// installed are left out.
    private static let sources: [(Browsers, String, String)] = [
        (.chrome, "Chrome", "com.google.Chrome"),
        (.arc, "Arc", "company.thebrowser.Browser"),
        (.safari, "Safari", "com.apple.Safari"),
        (.dia, "Dia", "company.thebrowser.dia"),
    ]

    var body: some View {
        VStack(spacing: 26) {
            VStack(spacing: 8) {
                Text("Bring your things over")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Pick the browser you're coming from. Your bookmarks, tabs and history move into your first space.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
            HStack(spacing: 18) {
                ForEach(installed, id: \.1) { source in
                    browserButton(name: source.1, bundleID: source.2, browser: source.0)
                }
            }
        }
        .onAppear {
            // Start on an installed browser.
            if appURL(Self.sources.first { $0.0 == selectedBrowser }?.2 ?? "") == nil,
               let first = Self.sources.first(where: { appURL($0.2) != nil }) {
                selectedBrowser = first.0
            }
        }
    }

    /// Only browsers on this Mac are offered.
    private var installed: [(Browsers, String, String)] { Self.sources.filter { appURL($0.2) != nil } }

    private func appURL(_ bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    @ViewBuilder
    private func browserButton(name: String, bundleID: String, browser: Browsers) -> some View {
        let url = appURL(bundleID)
        let selected = selectedBrowser == browser
        let shape = NookDesign.Radius.shape(18)
        Button {
            selectedBrowser = browser
        } label: {
            VStack(spacing: 8) {
                Group {
                    if let url {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 52, height: 52)
                    } else {
                        Image(systemName: "globe").font(.system(size: 24)).foregroundStyle(.white.opacity(0.6))
                            .frame(width: 52, height: 52)
                    }
                }
                .frame(width: 76, height: 76)
                .background(.white.opacity(selected ? 0.16 : 0.07), in: shape)
                .overlay(shape.strokeBorder(selected ? spaceTint.opacity(0.95) : Color.white.opacity(0.12), lineWidth: selected ? 2.5 : 1))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.white, spaceTint)
                            .offset(x: 6, y: -6)
                    }
                }
                Text(name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
                    .lineLimit(1)
            }
            .animation(.easeInOut(duration: 0.12), value: selected)
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
