// Shows each sentence, records the microphone, and keeps what Wispr Flow types. The sentence is drawn, not text, and
// hidden from accessibility, so an app that reads the window for context can't see the answer.
import AppKit
import AVFoundation

let cases = try! String(contentsOfFile: Bundle.main.path(forResource: "duel", ofType: "txt")!, encoding: .utf8)
    .split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.components(separatedBy: " | ")[3] }
let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DUEL_DIR"] ?? NSHomeDirectory() + "/Documents/Ramble vs Flow")

final class Prompt: NSView {
    var text = NSAttributedString() { didSet { needsDisplay = true } }
    override func draw(_ dirty: NSRect) { text.draw(with: bounds, options: .usesLineFragmentOrigin) }
    override func isAccessibilityElement() -> Bool { false }
}

final class App: NSObject, NSApplicationDelegate, NSTextViewDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 440), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    let prompt = Prompt(), field = NSTextView(), count = NSTextField(labelWithString: ""), help = NSTextField(wrappingLabelWithString: "")
    let next = NSButton(title: "Next", target: nil, action: nil), redo = NSButton(title: "Read it again", target: nil, action: nil)
    var recorder: AVAudioRecorder?, index = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        window.title = "Voice test"; window.isReleasedWhenClosed = false
        let content = window.contentView!
        count.frame = NSRect(x: 32, y: 392, width: 616, height: 20); count.textColor = .secondaryLabelColor
        prompt.frame = NSRect(x: 32, y: 232, width: 616, height: 148)
        help.frame = NSRect(x: 32, y: 180, width: 616, height: 40); help.textColor = .secondaryLabelColor
        let scroll = NSScrollView(frame: NSRect(x: 32, y: 72, width: 616, height: 96)); scroll.borderType = .bezelBorder; scroll.hasVerticalScroller = true
        field.frame = NSRect(x: 0, y: 0, width: 612, height: 92); field.font = .systemFont(ofSize: 15); field.isRichText = false; field.autoresizingMask = [.width]
        field.isAutomaticTextReplacementEnabled = false; field.isAutomaticSpellingCorrectionEnabled = false; field.isAutomaticQuoteSubstitutionEnabled = false; field.isAutomaticDashSubstitutionEnabled = false
        field.delegate = self; scroll.documentView = field
        next.frame = NSRect(x: 548, y: 24, width: 100, height: 32); redo.frame = NSRect(x: 412, y: 24, width: 128, height: 32)
        next.bezelStyle = .rounded; redo.bezelStyle = .rounded
        next.target = self; next.action = #selector(goNext); redo.target = self; redo.action = #selector(show)
        [count, prompt, help, scroll, next, redo].forEach(content.addSubview)
        index = cases.indices.first { !FileManager.default.fileExists(atPath: folder.appendingPathComponent("\($0 + 1).flow.txt").path) } ?? cases.count
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        if let shot = ProcessInfo.processInfo.environment["DUEL_SHOT"] {
            show(); let r = content.bitmapImageRepForCachingDisplay(in: content.bounds)!; content.cacheDisplay(in: content.bounds, to: r)
            try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shot)); exit(0)
        }
        if ProcessInfo.processInfo.environment["DUEL_PASTE"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
                field.string = ""; window.makeFirstResponder(field)
                let v = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
                let handled = NSApp.mainMenu?.performKeyEquivalent(with: v) ?? false
                print("Command-V handled:", handled, "active:", NSApp.isActive, "key window:", window.isKeyWindow, "typed:", field.string.count, "characters"); exit(0)
            }
            return
        }
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async {
            if ok { self.show() } else { self.help.stringValue = "Voice test needs the microphone. Allow it in System Settings › Privacy & Security › Microphone, then open this again." }
        } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    @objc func show() {
        recorder?.stop(); recorder = nil; field.string = ""; next.isEnabled = false
        guard index < cases.count else {
            count.stringValue = "All done"; prompt.text = NSAttributedString(string: "Thank you. You can close this window.", attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor.labelColor])
            help.stringValue = ""; redo.isEnabled = false; field.isEditable = false; return
        }
        count.stringValue = "Sentence \(index + 1) of \(cases.count)"
        let text = NSMutableAttributedString(string: cases[index].replacingOccurrences(of: "[p]", with: "⏸"), attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor.labelColor])
        prompt.text = text
        help.stringValue = "Hold your Wispr Flow key, read it aloud exactly as written (also um and uh), and let go. ⏸ means pause for a second."
        window.makeFirstResponder(field)
        guard ProcessInfo.processInfo.environment["DUEL_SHOT"] == nil else { return }
        recorder = try? AVAudioRecorder(url: folder.appendingPathComponent("\(index + 1).wav"), settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
        if recorder?.record() != true { help.stringValue = "Recording didn't start. Close this window and tell Claude." }
    }
    func textDidChange(_ n: Notification) { next.isEnabled = recorder?.isRecording == true && !field.string.isEmpty }
    @objc func goNext() {
        recorder?.stop()
        try? field.string.write(to: folder.appendingPathComponent("\(index + 1).flow.txt"), atomically: true, encoding: .utf8)
        index += 1; show()
    }
}
let app = NSApplication.shared, delegate = App()
// Without an Edit menu macOS ignores Command-V, which is how Wispr Flow puts its text in.
let bar = NSMenu(), appItem = NSMenuItem(), editItem = NSMenuItem(), appMenu = NSMenu(), edit = NSMenu(title: "Edit")
appMenu.addItem(withTitle: "Quit Voice test", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
for (title, action, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                             ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
    edit.addItem(withTitle: title, action: action, keyEquivalent: key)
}
appItem.submenu = appMenu; editItem.submenu = edit; bar.addItem(appItem); bar.addItem(editItem); app.mainMenu = bar
app.setActivationPolicy(.regular); app.delegate = delegate; app.run()
