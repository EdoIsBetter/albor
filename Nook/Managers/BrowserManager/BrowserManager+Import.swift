// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+Import.swift
//  Nook
//

import Foundation
import OSLog
import NookTabsCore
import NookWeb
import SwiftUI

extension BrowserManager {
    /// Albor: what only Arc has, once its spaces are placed (AlborLanding.swift): the member card, the Air Traffic
    /// Control rules and the last 30 days of archived tabs.
    func landArcExtras(_ out: inout AlborLanded) async {
        let result = await importManager.importArcSidebarData()
        if let card = importManager.arcMembershipCard() {
            try? card.write(to: TabsController.defaultDirectory.deletingLastPathComponent()
                .appendingPathComponent("ArcMembershipCard.json"), options: .atomic)
        }
        let spaces = Dictionary(uniqueKeysWithValues: out.spaces.map { (String($0.key.dropFirst("arc:".count)), $0.value) })
        let routes = arcSiteRules(result.routing, spaceIDs: spaces, existing: nookSettings?.siteRoutingRules ?? [])
        nookSettings?.siteRoutingRules += routes.rules
        out.rules = routes.rules.count
        let archived = tabs.importArchive(arcArchiveEntries(result.archive, spaceIDs: spaces, existing: tabs.archive.entries))
        out.archived = archived
        nookSettings?.didImportFromArc = true
        Self.importLog.notice("Arc import: \(routes.rules.count) routing rules added, \(routes.skipped) skipped, \(archived) archived tabs")
    }

    /// Albor: a Safari export's folder, for a Mac where Safari's own files stay locked.
    func importSafariData(from directoryURL: URL, importBookmarks: Bool, importHistory: Bool) async {
        let result = await importManager.importSafariData(from: directoryURL, importBookmarks: importBookmarks, importHistory: importHistory)
        _ = land(landingPlan([AlborSafariImport.place(from: result)], alone: true))
    }

    /// The extensions to offer after an import: the source's own when it is built like Chrome, and the Safari
    /// extensions from apps on this Mac.
    func extensionChoices(from source: AlborFirstSource?) async -> [ExtensionChoice] {
        guard let manager = extensionManager, manager.isExtensionSupportAvailable else { return [] }
        await manager.refreshSafariExtensions()
        let brought = source.map { $0.isChromium ? importManager.chromiumExtensions(in: $0.root) : [] } ?? []
        return manager.choices(from: brought + (manager.safariExtensions ?? []).map(ExtensionOffer.init))
    }

    private static let importLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "Import")

    // MARK: - Helpers

    /// A regular window: intents need one to pick the main tree. Imports never go to a private
    /// window. Onboarding imports run before any browser window registers; an unregistered window
    /// state still targets the main tree, and background opens never select in it.
    var importWindow: BrowserWindowState? {
        windowRegistry?.mostRecentRegularWindow ?? BrowserWindowState()
    }

    func importSpaceID(_ window: BrowserWindowState) -> UUID? {
        window.spaceID ?? tabs.orderedSpaces.first?.id
    }
}
