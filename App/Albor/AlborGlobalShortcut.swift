// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGlobalShortcut.swift
//  Albor
//
//  Open the address field from any app (Settings › General, the Search benchmark's "From any
//  app"): a system-wide key, like Spotlight's, brings Albor forward with the address panel open.
//  Uses Carbon's hot keys, which need no Accessibility permission. Also routes webmail links.
//

import AppKit
import Carbon.HIToolbox
import NookSettings
import NookWeb
import NookUI

enum AlborGlobalShortcutChoice: String, CaseIterable {
    case optionSpace, controlSpace, optionCommandSpace

    var title: String {
        switch self {
        case .optionSpace: "⌥ Space"
        case .controlSpace: "⌃ Space"
        case .optionCommandSpace: "⌥⌘ Space"
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .optionSpace: UInt32(optionKey)
        case .controlSpace: UInt32(controlKey)
        case .optionCommandSpace: UInt32(optionKey | cmdKey)
        }
    }
}

@MainActor
final class AlborGlobalShortcut {
    static let shared = AlborGlobalShortcut()
    private weak var browserManager: BrowserManager?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var registered = ""
    private var observers: [any NSObjectProtocol] = []

    func start(_ manager: BrowserManager) {
        browserManager = manager
        AlborFolderSync.shared.start(tabs: manager.tabs)   // Albor: sync through a folder (off until chosen)
        guard handler == nil else { apply(); return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AlborGlobalShortcut.shared.fire() } }
            return noErr
        }, 1, &spec, nil, &handler)
        // Registering defaults posts a change notice of its own: do it before observing, and
        // react on the next turn, never inside the notice (that re-entered the registration).
        AlborPrefs.register()
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AlborGlobalShortcut.shared.apply() } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .alborOpenInNewTab, object: nil, queue: .main) { note in
            guard let url = note.object as? URL else { return }
            MainActor.assumeIsolated { AlborGlobalShortcut.shared.open(url) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .alborExportSpaces, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let tabs = AlborGlobalShortcut.shared.browserManager?.tabs else { return }
                AlborExportSpaces.run(tabs)
            }
        })
        apply()
    }

    /// Registers the key chosen in Settings (or none).
    func apply() {
        let wanted = AlborPrefs.globalShortcut
        guard wanted != registered else { return }
        registered = wanted
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        guard let choice = AlborGlobalShortcutChoice(rawValue: wanted) else { return }
        let id = EventHotKeyID(signature: OSType(0x414C_4252), id: 1)   // "ALBR"
        let status = RegisterEventHotKey(UInt32(kVK_Space), choice.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKey)
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] {
            try? "\(choice.rawValue) status=\(status)".write(toFile: dir + "/hotkey.txt", atomically: true, encoding: .utf8)
        }
        #endif
    }

    private func fire() {
        NSApp.activate(ignoringOtherApps: true)
        withFrontWindow { $0.commandPalette?.open() }
    }

    private func open(_ url: URL) {
        withFrontWindow { window in
            _ = self.browserManager?.tabs.open(url: url, in: window, placement: .newTab)
        }
    }

    /// The front browser window, making one first if none is open.
    private func withFrontWindow(_ body: @escaping (BrowserWindowState) -> Void) {
        guard let manager = browserManager else { return }
        if let window = manager.windowRegistry?.activeWindow ?? manager.windowRegistry?.windows.values.first {
            window.window?.makeKeyAndOrderFront(nil)
            body(window)
            return
        }
        manager.createNewWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if let window = manager.windowRegistry?.activeWindow { body(window) }
        }
    }
}
