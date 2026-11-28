// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCommandKey.swift
//  Albor
//
//  Whether ⌘ is held on its own, for tab numbers in the sidebar (Settings › Tabs, the Search
//  benchmark's "Show tab numbers while ⌘ is held"). A short hold first, so ⌘C and the like
//  don't flash numbers.
//

#if os(macOS)
import AppKit
import Observation

@MainActor @Observable
public final class AlborCommandKey {
    public static let shared = AlborCommandKey()
    public private(set) var held = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pending: DispatchWorkItem?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            MainActor.assumeIsolated { AlborCommandKey.shared.handle(event) }
            return event
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AlborCommandKey.shared.set(false) }
        }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // Any other key, or ⌘ with other modifiers, is a shortcut, not a look at the numbers.
        guard event.type == .flagsChanged, flags == .command else { set(false); return }
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { AlborCommandKey.shared.held = true } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func set(_ value: Bool) {
        pending?.cancel()
        pending = nil
        if held != value { held = value }
    }
}
#endif
