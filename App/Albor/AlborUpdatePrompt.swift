// Licensed under GPL-3.0. See LICENSE.
//
//  AlborUpdatePrompt.swift
//  Albor
//
//  Owner, 12 Dec 2026 (after Dia): when an update is waiting, a card in the middle of the front
//  window asks to restart, once each launch, a little pressure to update. "Later" leaves the
//  toolbar chip as the reminder. The tick box is Sparkle's own "install on quit" setting
//  (SUAutomaticallyUpdate, the same switch as Settings › General).
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

/// Once per launch, in one window.
@MainActor
@Observable
final class AlborUpdatePrompt {
    static let shared = AlborUpdatePrompt()
    /// The window it shows in; nil once answered (or before an update is found).
    var windowID: UUID?
    @ObservationIgnored private var shownThisLaunch = false

    /// Claims the prompt for `window` the first time this launch an update is waiting.
    func claim(_ window: UUID) {
        guard !shownThisLaunch else { return }
        shownThisLaunch = true
        windowID = window
    }

    func dismiss() { windowID = nil }
}

/// Placed over each window; shows the card only in the window that claimed it.
struct AlborUpdatePromptOverlay: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.nookSettings) private var settings
    private var prompt: AlborUpdatePrompt { .shared }

    private var waiting: Bool {
        browserManager.updateAvailability != nil || settings.debugToggleUpdateNotification
    }
    private var isFront: Bool { windowRegistry.activeWindowId == windowState.id }

    var body: some View {
        ZStack {
            if prompt.windowID == windowState.id {
                Color.black.opacity(0.18)
                    .ignoresSafeArea()
                    .onTapGesture {}   // the card asks first; a click outside does nothing
                    .transition(.opacity)
                AlborUpdatePromptCard(version: browserManager.updateAvailability?.shortVersion)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .animation(NookDesign.Motion.spring, value: prompt.windowID == windowState.id)
        .onAppear(perform: claimIfNeeded)
        .onChange(of: waiting) { _, _ in claimIfNeeded() }
        .onChange(of: isFront) { _, _ in claimIfNeeded() }
        .onChange(of: settings.didFinishOnboarding) { _, _ in claimIfNeeded() }
    }

    private func claimIfNeeded() {
        // Never over the first-run intro, onboarding or the welcome, and only in the window in front.
        guard waiting, isFront, settings.didFinishOnboarding, !windowState.isIncognito,
              !AlborWelcome.shared.isActive else { return }
        prompt.claim(windowState.id)
    }
}

struct AlborUpdatePromptCard: View {
    let version: String?
    @EnvironmentObject private var browserManager: BrowserManager
    /// Sparkle's own key: on, updates download quietly and install when Albor quits.
    @AppStorage("SUAutomaticallyUpdate") private var installOnQuit = true

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            VStack(spacing: 4) {
                Text(version.map { "Albor \($0) is ready" } ?? "A new Albor is ready")
                    .font(.system(size: 15, weight: .semibold))
                Text("Restart to get the latest fixes and features. Your tabs come back as they are.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                Button("Restart to update") {
                    AlborUpdatePrompt.shared.dismiss()
                    browserManager.installPendingUpdateIfAvailable()
                }
                .buttonStyle(AlborPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                Button("Later") { AlborUpdatePrompt.shared.dismiss() }
                    .buttonStyle(AlborSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            Toggle("Update automatically when I quit Albor", isOn: $installOnQuit)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 320)
        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.page))
        .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
    }
}
