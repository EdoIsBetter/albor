// Licensed under GPL-3.0. See LICENSE.
// Local-only prototype linked to Albor Debug by check-browser-windows.py --sandbox.
import AppKit
import WebKit
import NookSettings
@testable import NookWeb
@testable import Nook

@main @MainActor
struct SandboxCheck {
    static func main() async throws {
        precondition(Bundle.main.bundleIdentifier?.hasPrefix("com.nook.window-check.") == true)
        AlborKeychainGate.isHeld = true
        _ = NSApplication.shared
        let home = URL(fileURLWithPath: NSHomeDirectory())
        precondition(home.pathComponents.contains(Bundle.main.bundleIdentifier!))
        let outside = URL(fileURLWithPath: CommandLine.arguments[1])
        do {
            _ = try Data(contentsOf: outside)
            fatalError("Unexpected access to the external fixture")
        } catch {
            precondition((error as NSError).code == CocoaError.fileReadNoPermission.rawValue)
        }
        let inside = FileManager.default.temporaryDirectory.appendingPathComponent("albor-sample.html")
        defer { try? FileManager.default.removeItem(at: inside) }
        try Data("<title>Albor fixture</title><p>Local test</p>".utf8).write(to: inside)
        let config = BrowserConfiguration.shared.webViewConfiguration(for: .createEphemeral())
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
        PageSession.loadPage(inside, in: view)
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds: 100_000_000)
            if view.title == "Albor fixture" { break }
        }
        precondition(view.title == "Albor fixture" && !view.configuration.websiteDataStore.isPersistent)
        print("PASS sandboxed Albor Debug WebKit, local file, private store and external file denial")
    }
}
