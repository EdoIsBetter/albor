// Licensed under GPL-3.0. See LICENSE.
//
//  Developer.swift
//  Nook
//
//  Developer Mode and Browser Control.
//

import NookSettings
import SwiftUI
import NookDesign
import NookUI

/// Settings › Advanced › For developers.
struct AlborDeveloperSections: View {
    @Environment(\.nookSettings) var nookSettings
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        @Bindable var settings = nookSettings
        Section {
            AlborPrefToggle("Developer Mode", detail: "Shows developer tools", isOn: $settings.developerModeEnabled)
                .onChange(of: settings.developerModeEnabled) { _, on in
                    browserManager.tabs.setDeveloperMode(on)
                    DevMCPServer.shared.applyEnabledSetting(on && settings.browserControlServerEnabled)
                }
            AlborPrefToggle("Let outside agents control Albor",
                            detail: AlborBrowserControlStatus.shared.failed
                                ? "It couldn\u{2019}t start. Another app may be using the port. Turn it off and on to try again."
                                : "Needs Developer Mode. Serves MCP on 127.0.0.1:47823",
                            isOn: $settings.browserControlServerEnabled)
                .disabled(!settings.developerModeEnabled)
                // The setting lives in NookSettings, which cannot reach the server; start and
                // stop it from here so the toggle still takes effect without a relaunch.
                .onChange(of: settings.browserControlServerEnabled) {
                    DevMCPServer.shared.applyEnabledSetting($1 && settings.developerModeEnabled)
                }
            AlborPrefPaneButton("Other AI services and tools", detail: "Providers, models, browser tools and MCP servers", pane: .aiServices)
        } header: {
            Text("For developers")
        } footer: {
            Text("An agent must send the token from Application Support/org.alborbrowser.albor/dev-mcp-token. Any program on this Mac can read that file, and with it run JavaScript in your tabs and read pages you are signed in to. Leave this off unless you are driving Albor from an agent.")
        }
    }
}
