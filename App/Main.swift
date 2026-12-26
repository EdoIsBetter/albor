// Licensed under GPL-3.0. See LICENSE.
//
//  Main.swift
//  Nook
//
//  The process entry. The bundle-id migration must finish before NookApp's stored properties are
//  built, since those already read UserDefaults and Application Support.
//

import Foundation

@main
enum Main {
    static func main() {
        // Albor: the AI panel keeps its things in a store of its own (AlborOriginalPanelMount.isPreview), apart from
        // the Yab app's; without this it doesn't open. The forced defaults are Debug only, so the installed Albor
        // keeps its own sync and update settings.
        #if DEBUG
        setenv("YAB_PROBE", "albor-panel-probe", 1)
        var forced: [String: Any] = [
            "settings.didFinishOnboarding": true,
            "settings.showAIAssistant": true,
            "settings.developerModeEnabled": false,
            "albor.sync.enabled": false,
            "SUEnableAutomaticChecks": false,
            "SUAutomaticallyUpdate": false
        ]
        // Testing the first run: ALBOR_FIRST_RUN=1 with a home folder of its own (CFFIXED_USER_HOME).
        if ProcessInfo.processInfo.environment["ALBOR_FIRST_RUN"] == "1" {
            forced["settings.didFinishOnboarding"] = nil
            forced["settings.showAIAssistant"] = nil
        }
        UserDefaults.standard.setVolatileDomain(forced, forName: UserDefaults.argumentDomain)
        #else
        setenv("YAB_PROBE", "albor-panel", 1)
        #endif
        LegacyDataMigration.migrateIfNeeded()
        // Albor: before any web view, Chrome extensions move to chrome-extension://<id>/ with their data.
        AlborExtensionOrigin.prepare()
        // Albor: its Reduce animations setting and Low Power Mode calm everything the Mac's Reduce Motion does.
        MainActor.assumeIsolated { AlborCalm.install() }
        NookApp.main()
    }
}
