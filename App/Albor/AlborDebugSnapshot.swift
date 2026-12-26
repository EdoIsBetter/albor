// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDebugSnapshot.swift
//  Albor
//
//  Debug builds only. Lets the spacing checks measure the real window without
//  Screen Recording permission: the app draws its own windows into PNGs.
//
//  Launch with ALBOR_SNAPSHOT_DIR=/some/dir (e.g. `open --env ALBOR_SNAPSHOT_DIR=… Albor.app`).
//  Touching <dir>/request writes, for every visible window:
//    window-<n>.png   the whole window at backing scale (2× on Retina)
//    frames.json      window size, scale and the traffic-light frames, in points, top-left origin
//  then <dir>/done. scripts/albor/snap does the touch-and-wait.
//  Writing a word to <dir>/command posts it to every window (WindowView acts on it):
//    sidebar-show, sidebar-hide, overlay-show, fullscreen (toggles), and more (see WindowView).
//  With no window open, scripts/albor/cmd new-window reopens the app, as a Dock click does. scripts/albor/cmd writes it.
//

#if DEBUG && os(macOS)
import AppKit

@MainActor
enum AlborDebugSnapshot {
    private static var timer: Timer?

    static func start() {
        guard timer == nil,
              let path = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"], !path.isEmpty
        else { return }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            MainActor.assumeIsolated { poll(dir) }
        }
    }

    private static func poll(_ dir: URL) {
        let commandFile = dir.appendingPathComponent("command")
        if let word = try? String(contentsOf: commandFile, encoding: .utf8) {
            try? FileManager.default.removeItem(at: commandFile)
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            AlborDebugFilm.handle(word)
            NotificationCenter.default.post(name: .alborDebugCommand, object: word)
        }
        let request = dir.appendingPathComponent("request")
        guard FileManager.default.fileExists(atPath: request.path) else { return }
        try? FileManager.default.removeItem(at: request)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("done"))

        var report: [[String: Any]] = []
        let windows = NSApp.windows.filter { $0.isVisible && $0.frame.width > 200 && $0.frame.height > 200 }
        // Small floating panels (the AlborHelp tooltip) go to panel-N.png, so window-N keeps its meaning.
        for (index, panel) in NSApp.windows.filter({ $0 is NSPanel && $0.isVisible && $0.frame.width <= 400 }).enumerated() {
            guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("panel-\(index).png"))
        }
        for (index, window) in windows.enumerated() {
            // The theme frame holds the content and the window buttons.
            guard let frameView = window.contentView?.superview ?? window.contentView else { continue }
            let bounds = frameView.bounds
            guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
            frameView.cacheDisplay(in: bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("window-\(index).png"))
            }

            var buttons: [String: [CGFloat]] = [:]
            let kinds: [(String, NSWindow.ButtonType)] = [("close", .closeButton), ("minimize", .miniaturizeButton), ("zoom", .zoomButton)]
            for (name, kind) in kinds {
                guard let button = window.standardWindowButton(kind) else { continue }
                let r = button.convert(button.bounds, to: frameView)
                let top = frameView.isFlipped ? r.minY : bounds.height - r.maxY
                // x, y, w, h, alpha, hidden (1/0), superview hidden (1/0)
                buttons[name] = [r.minX, top, r.width, r.height, button.alphaValue,
                                 button.isHidden ? 1 : 0, (button.superview?.isHidden ?? true) ? 1 : 0]
            }
            report.append([
                "index": index,
                "title": window.title,
                "size": [bounds.width, bounds.height],
                "scale": window.backingScaleFactor,
                "buttons": buttons,
            ])
        }
        if let json = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? json.write(to: dir.appendingPathComponent("frames.json"))
        }
        FileManager.default.createFile(atPath: dir.appendingPathComponent("done").path, contents: nil)
    }
}
extension Notification.Name {
    static let alborDebugCommand = Notification.Name("AlborDebugCommand")
}
#endif
