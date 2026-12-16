// Licensed under GPL-3.0. See LICENSE.
//
//  OnboardingView.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import NookDesign
import SwiftUI
import AppKit
import NookTabsCore
import NookUI

struct OnboardingView: View {
    @Environment(\.nookSettings) var nookSettings
    @EnvironmentObject var browserManager: BrowserManager
    @ObservedObject private var extensionManager = ExtensionManager.shared

    @State private var currentStage: Int = 0
    @State private var selectedBrowser: Browsers = .arc
    @State private var isLoading: Bool = false
    @State private var showSafariImportFlow: Bool = false
    @State private var extensionChoices: [ExtensionChoice] = []
    @State private var isFindingExtensions = false
    // Albor: Chrome step, first space, arc extensions remembered for later.
    @State private var showChromeImportFlow = false
    @State private var importedFromArc = false
    @State private var spaceDraft = FirstSpaceDraft()
    @State private var pinnedSites: Set<URL> = []
    @State private var styledSpaceID: UUID?

    var body: some View {
        ZStack {
            // A fixed dark backdrop: the stages draw white text. The old blur showed glass while
            // the window was key and plain white once it was not.
            // Albor: the window is the space being made, live: its colour, glass and texture, so
            // every change on the space step shows at once. A soft shade keeps white text legible.
            SpaceChromeBackground(theme: spaceDraft.theme, accent: spaceTint, isActive: true)
                .overlay(Color.black.opacity(0.28))
                .animation(NookDesign.Motion.standard, value: spaceDraft.theme)
                .ignoresSafeArea()

            VStack {
                StageIndicator(stages: 8, activeStage: currentStage)
                Spacer()
                ZStack {
                    stageView
                        .id(currentStage)
                        .transition(.slideAndBlur)
                }
                Spacer()
                if !showsOwnButtons {
                    StageFooter(
                        currentStage: currentStage,
                        totalStages: 8,
                        isLoading: isLoading,
                        canGoBack: !isInstallingExtensions,
                        onContinue: advance,
                        onBack: goBack,
                        onSkip: skipImport
                    )
                }
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .environment(\.alborSpaceTint, spaceTint)
        .focusable()
        .focusEffectDisabled()
        // Albor: First light, the full-screen intro, plays once as onboarding opens.
        .onAppear {
            // Albor: the onboarding view stays in the window (hidden) after onboarding, so check
            // that onboarding is really showing, and that the intro has never played.
            guard AlborIntro.shouldPlay, !nookSettings.didFinishOnboarding else { return }
            AlborIntro.played = true
            AlborIntro.seen = true
            AlborIntro.isPlaying = true          // the welcome screen holds its mark for the hand-off
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }) {
                    AlborIntro.present(over: window)
                } else {
                    AlborIntro.isPlaying = false
                    NotificationCenter.default.post(name: .alborIntroHandoff, object: nil)
                }
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
            guard let word = note.object as? String else { return }
            if word == "intro-stills" { AlborIntro.renderStills([0.8, 1.6, 2.6, 3.6, 4.6, 6.5, 9.5, 12.6]) }
            if word == "intro", let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
                AlborIntro.present(over: window)
            }
            if word == "ob-chrome" { selectedBrowser = .chrome; currentStage = 1; showChromeImportFlow = true }
            if word.hasPrefix("ob-stage:"), let n = Int(word.dropFirst(9)) { showChromeImportFlow = false; currentStage = n }
        }
        #endif
        .onKeyPress(.return) {
            if !isLoading && !showsOwnButtons {
                advance()
                return .handled
            }
            return .ignored
        }
    }

    /// The space's colour, for the main button and selection rings.
    private var spaceTint: Color {
        Color(hex: SpaceTheme.accentColor(spaceDraft.theme.points[0]).hex)
    }

    private var showsOwnButtons: Bool {
        showSafariImportFlow || showChromeImportFlow || currentStage == 6
    }

    private var isInstallingExtensions: Bool {
        extensionManager.listInstallProgress.map { !$0.isDone } ?? false
    }

    @ViewBuilder
    private var stageView: some View {
        if showChromeImportFlow {
            ChromeImportFlow(
                isLoading: $isLoading,
                onBack: { withAnimation(.easeInOut(duration: 0.25)) { showChromeImportFlow = false } },
                onComplete: { goToSpace() }
            )
        } else if showSafariImportFlow {
            // Albor (owner, 12 Dec 2026): Safari read directly, a space per profile.
            SafariProfilesFlow(
                isLoading: $isLoading,
                onBack: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showSafariImportFlow = false
                    }
                },
                onComplete: { goToSpace() }
            )
        } else {
            switch currentStage {
            case 0: HelloStage()
            case 1: ImportStage(selectedBrowser: $selectedBrowser)
            // Albor: after an import that brought several spaces, style those instead.
            case 2:
                if hasSeveralSpaces { ImportedSpacesStage() } else { FirstSpaceStage(draft: $spaceDraft) }
            case 3: FirstSpaceColorStage(name: hasSeveralSpaces ? firstSpace?.name : spaceDraft.name, theme: $spaceDraft.theme)
            case 4: PinnedTabsStage(selected: $pinnedSites)
            case 5: LayoutAndSearchStage()
            case 6: ExtensionsStage(
                choices: extensionChoices,
                preview: { await extensionManager.consentPreview(of: $0) },
                onDone: finishExtensions
            )
            case 7: FinalStage(extensionManager: extensionManager)
            default: EmptyView()
            }
        }
    }

    /// Albor: more than one space already (an import brought them), so step 2 is "Your spaces".
    private var firstSpace: SpaceRecord? {
        browserManager.tabs.orderedSpaces.first { !$0.isAgent }
    }

    private var hasSeveralSpaces: Bool {
        browserManager.tabs.orderedSpaces.filter { !$0.isAgent }.count > 1
    }

    private func advance() {
        guard currentStage < 8, !isFindingExtensions else { return }
        if currentStage == 5 {
            showExtensions(includingArc: importedFromArc)
            return
        }
        if currentStage == 7 {
            if let space = firstSpace {
                if !hasSeveralSpaces {
                    let name = spaceDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    browserManager.tabs.updateSpace(space.id, name: name.isEmpty ? "Personal" : name,
                                                    icon: spaceDraft.icon, accentHex: nil)
                }
                browserManager.tabs.setTheme(spaceDraft.theme, forSpace: space.id)
                for site in PinnedTabsStage.sites where pinnedSites.contains(site.url) {
                    browserManager.tabs.addPinnedTab(url: site.url, title: site.name, to: space.id)
                }
            }
            nookSettings.didFinishOnboarding = true
            return
        }

        if currentStage == 1 && selectedBrowser == .chrome {
            withAnimation(.easeInOut(duration: 0.25)) { showChromeImportFlow = true }
        } else if currentStage == 1 && selectedBrowser == .safari {
            withAnimation(.easeInOut(duration: 0.25)) {
                showSafariImportFlow = true
            }
        } else if currentStage == 1 {
            withAnimation(.easeInOut(duration: 0.25)) {
                isLoading = true
            }
            importedFromArc = selectedBrowser == .arc
            performImport { goToSpace() }
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentStage += 1
            }
        }
    }

    private func performImport(completion: @escaping () -> Void) {
        Task {
            switch selectedBrowser {
            case .arc:
                await browserManager.importArcData()
            case .dia:
                // Albor: Dia's profiles come over as spaces (its newer data layout).
                _ = await browserManager.importDiaSpaces()
            default:
                break
            }
            await MainActor.run {
                completion()
            }
        }
    }

    private func showExtensions(includingArc: Bool) {
        isFindingExtensions = true
        Task {
            let choices = await browserManager.extensionChoices(includingArc: includingArc)
            isFindingExtensions = false
            withAnimation(.easeInOut(duration: 0.25)) {
                showSafariImportFlow = false
                showChromeImportFlow = false
                isLoading = false
                extensionChoices = choices
                currentStage = choices.isEmpty ? 7 : 6
            }
        }
    }

    private func finishExtensions(_ chosen: [ExtensionOffer]) {
        guard currentStage == 6 else { return }
        extensionManager.install(chosen)
        withAnimation(.easeInOut(duration: 0.25)) {
            currentStage = 7
        }
    }

    private func skipImport() {
        guard !isFindingExtensions else { return }
        goToSpace()
    }

    private func goBack() {
        guard currentStage > 0 else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentStage = currentStage == 7 ? 5 : currentStage - 1
        }
    }

    /// After the import (or skipping it): make the first space.
    private func goToSpace() {
        if let space = firstSpace, styledSpaceID != space.id {
            styledSpaceID = space.id
            if let theme = space.theme { spaceDraft.theme = theme }
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            showSafariImportFlow = false
            showChromeImportFlow = false
            isLoading = false
            currentStage = 2
        }
    }

}
