import AlborYabPanel
import AppKit
import Darwin
import SwiftUI

struct AlborOriginalYabPanel: NSViewRepresentable {
    private typealias MakePanel = @convention(c) (UnsafeRawPointer?, Int, Double, Int) -> UnsafeMutableRawPointer?

    /// 0 for a window's first AI panel, 1 for the second beside it; each mount is its own Yab `Browser`.
    var panel = 0

    /// The light or dark of the chrome around the panel (the space's forced mode, else Albor's appearance setting,
    /// else the Mac's). The panel inherits it from its container.
    @Environment(\.colorScheme) private var scheme
    @Environment(\.yabGround) private var ground

    private var look: NSAppearance? { NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) }

    func makeNSView(context: Context) -> NSView {
        let container = PreviewProbeView(panel: panel)
        container.appearance = look
        do {
            let panel = try mount()
            panel.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(panel)
            setFlush(on: container)
            NSLayoutConstraint.activate([
                panel.topAnchor.constraint(equalTo: container.topAnchor),
                panel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                panel.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                panel.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            report("Mounted the original ChatColumn inside Albor")
        } catch {
            report(error.localizedDescription)
            let label = NSTextField(labelWithString: "Albor couldn’t load the AI panel.")
            label.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
            ])
        }
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if nsView.appearance?.name != look?.name { nsView.appearance = look }
        setFlush(on: nsView)
    }

    /// No box round the panel, whatever the layout (owner, 24 Dec 2026): it stands on the card all the panels share.
    private func setFlush(on container: NSView) {
        let set = NSSelectorFromString("alborSetFlush:")
        guard let panel = container.subviews.first, panel.responds(to: set) else { return }
        panel.perform(set, with: NSNumber(value: true))
        let tint = NSSelectorFromString("alborSetGround:")
        if let ground, panel.responds(to: tint) { panel.perform(tint, with: ground) }
    }

    private func mount() throws -> NSView {
        guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libYabOriginalPanel.dylib"),
              let fixture = Bundle.main.url(forResource: "albor-panel-demo", withExtension: "json") else {
            throw PreviewError(reason: "Preview resources are missing")
        }
        let data = try Data(contentsOf: fixture)
        guard let handle = dlopen(library.path, RTLD_NOW | RTLD_LOCAL) else {
            throw PreviewError(reason: dlerror().map { String(cString: $0) } ?? "Could not load preview library")
        }
        guard let symbol = dlsym(handle, "albor_yab_original_make_panel") else {
            throw PreviewError(reason: "Preview library entry point is missing")
        }

        let makePanel = unsafeBitCast(symbol, to: MakePanel.self)
        guard let view = data.withUnsafeBytes({ makePanel($0.baseAddress, $0.count, 380, panel) }) else {
            throw PreviewError(reason: "Original ChatColumn did not return a view")
        }
        return Unmanaged<NSView>.fromOpaque(view).takeRetainedValue()
    }

    private func report(_ message: String) {
        NSLog("%@", message)
        guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
        let path = URL(fileURLWithPath: directory).appendingPathComponent(panel == 0 ? "original-panel.txt" : "original-panel\(panel + 1).txt")
        try? message.write(to: path, atomically: true, encoding: .utf8)
    }

    private final class PreviewProbeView: NSView {
        let panel: Int
        init(panel: Int) {
            self.panel = panel
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        /// Test clicks: `preview-click` for the first panel, `preview2-click` for the second.
        private var prefix: String { panel == 0 ? "preview-" : "preview\(panel + 1)-" }

        /// The panel going with the keyboard in it (the toolbar button, a shortcut): the page gets it back.
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil, let window, let responder = window.firstResponder as? NSView {
                let view = (responder as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? responder
                if view.isDescendant(of: self) {
                    NotificationCenter.default.post(name: Notification.Name("AlborPanel.returnKeys"), object: window,
                                                    userInfo: ["view": self])
                }
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            #if DEBUG
            NotificationCenter.default.removeObserver(self, name: .alborDebugCommand, object: nil)
            guard window != nil else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(testClick(_:)), name: .alborDebugCommand, object: nil)
            #endif
        }

        @objc private func testClick(_ note: Notification) {
            guard let command = note.object as? String, let window else { return }
            if command == prefix + "return" {
                for type: NSEvent.EventType in [.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                                    isARepeat: false, keyCode: 36) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
                return
            }
            guard command.hasPrefix(prefix + "click ") else { return }
            let parts = command.split(separator: " ")
            guard parts.count == 3, let x = Double(parts[1]), let y = Double(parts[2]) else { return }
            let location = convert(NSPoint(x: x < 0 ? bounds.width + x : x, y: bounds.height - y), to: nil)
            window.makeKeyAndOrderFront(nil)
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        }
    }

    private struct PreviewError: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }
}
