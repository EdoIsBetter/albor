import AppKit
import Fast
import Foundation

guard CommandLine.arguments.count == 2, ProcessInfo.processInfo.environment["YAB_PROBE"] == "albor-panel-probe" else {
    fatalError("Run only with the isolated test profile and a synthetic Albor chat fixture")
}

@MainActor final class Harness: NSObject, NSApplicationDelegate {
    private let mount = AlborOriginalPanelMount()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            let panel = try mount.makePreview(savedConversation: data)
            let window = NSWindow(contentRect: NSRect(x: 200, y: 170, width: 380, height: 680),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.title = "Original panel source check"
            window.contentView = panel
            window.makeKeyAndOrderFront(nil)
            self.window = window
            print("Mounted the original ChatColumn with a synthetic saved Albor conversation.")
            fflush(stdout)
        } catch {
            print(error)
            exit(1)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let harness = Harness()
    app.setActivationPolicy(.accessory)
    app.delegate = harness
    withExtendedLifetime(harness) { app.run() }
}
