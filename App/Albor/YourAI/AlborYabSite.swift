// Licensed under GPL-3.0. See LICENSE.
//
//  AlborYabSite.swift
//  Albor
//
//  A website picked in the Yab panel's model picker (Websites group, 21 Dec 2026). Yab says which one
//  (AlborPanel.site), AlborYabBridge keeps it here per window and panel, and the panel shows
//  AlborWebPanelView (Albor's website mode: its web view per window, panel and site, on the window's space
//  data store, or a private window's own) in place of the Yab chat, under a small header of its own: the
//  site's name opens Yab's picker again (pick a model there to come back to the chat) and the cross hides
//  the panel. The Yab chat stays mounted underneath, so its draft and chat are as they were.
//

import AppKit
import NookDesign
import NookSettings
import NookWeb
import Observation
import SwiftUI
import YabDesign

/// Which website a panel shows instead of its chat, if any.
@MainActor @Observable
final class AlborPanelSite {
    private static var all: [String: AlborPanelSite] = [:]
    static func of(_ window: UUID, panel: Int) -> AlborPanelSite {
        let key = "\(window.uuidString)/\(panel)"
        if let site = all[key] { return site }
        let site = AlborPanelSite()
        all[key] = site
        return site
    }

    var site: AlborWebSite?
}

struct AlborYabSiteLayer: View {
    let site: AlborWebSite
    let panel: Int
    let showClose: Bool
    let close: () -> Void

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.alborFlushPanels) private var flush
    @State private var address = ""
    @State private var saved = 0

    var body: some View {
        VStack(spacing: 6) {
            header
            if site == .custom, AlborWebSite.custom.home == nil {
                customPrompt.frame(maxHeight: .infinity, alignment: .top)
            } else {
                AlborWebPanelView(site: site, window: windowState.id, panel: panel)
                    .clipShape(NookDesign.Radius.shape(flush ? 0 : NookDesign.Radius.lg))
                    // Edge to edge it reaches the column's edges, past the panel's own 4 and 6.
                    .padding(.horizontal, flush ? -4 : 8)
                    .padding(.bottom, flush ? -14 : 0)
            }
        }
        .padding(.bottom, 8)
        .id(saved)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                guard let window = windowState.window else { return }
                NotificationCenter.default.post(name: Notification.Name("AlborPanel.openPicker"), object: window,
                                                userInfo: ["panel": panel])
            } label: {
                HStack(spacing: 6) {
                    YabDesign.Symbol("globe", size: 11)
                    Text(site == .custom ? "Other website" : site.name).lineLimit(1)
                    YabDesign.Symbol("chevron.up.chevron.down", size: 8)
                }
                .font(.system(size: 12.5, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(.quaternary, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Choose the AI for this panel")
            .accessibilityLabel("AI for this panel")
            .accessibilityValue(site.name)
            Spacer(minLength: 0)
            if showClose {
                Button(action: close) { YabDesign.Symbol("xmark", size: 13) }
                    .accessibilityLabel("Hide Chat")
                    .buttonStyle(AlborAIHeadButton())
                    .help("Hide Chat")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
    }

    /// "Other website": the address to use, asked once (as Your AI's own panel asks it).
    private var customPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Which website?").font(.system(size: 13, weight: .semibold))
            Text("The address of the AI chat site you use, such as chat.mistral.ai.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Address", text: $address)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .onSubmit(save)
                .accessibilityLabel("Website address")
            Button("Open", action: save).disabled(address.isEmpty)
        }
        .padding(16)
        .background(NookDesign.Surface.fill.opacity(0.5), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(.horizontal, 12)
    }

    private func save() {
        UserDefaults.standard.set(address.trimmingCharacters(in: .whitespacesAndNewlines), forKey: AlborWebSite.customURLKey)
        address = ""
        saved += 1
    }
}
