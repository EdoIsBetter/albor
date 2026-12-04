// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAppMover.swift
//  Albor
//
//  Opened from its disk image, or from Downloads, Albor can't update itself: Sparkle refuses a
//  read-only or temporary location. So at launch a release build that isn't in an Applications
//  folder copies itself to /Applications (an older Albor there goes to the Bin), quits, ejects
//  the disk image and reopens from Applications. No question asked (owner's choice, 4 Dec 2026).
//  If the copy fails, it says how to do it by hand once the app has started.
//

import AppKit
import OSLog

enum AlborAppMover {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Albor", category: "AppMover")
    /// Why the move failed, shown once launching has finished.
    private static var failure: String?

    /// Call first thing at launch. Returns only when Albor stays where it is.
    static func moveIfNeeded() {
        #if DEBUG
        return
        #else
        let bundle = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard needsMove(bundle) else { return }
        let destination = URL(fileURLWithPath: "/Applications").appendingPathComponent(bundle.lastPathComponent)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: destination.path) {
                try fm.trashItem(at: destination, resultingItemURL: nil)
            }
            let movable = !isReadOnly(bundle) && !isTranslocated(bundle)
            if movable {
                try fm.moveItem(at: bundle, to: destination)
            } else {
                try fm.copyItem(at: bundle, to: destination)
            }
            // The person already let this copy open; the moved one shouldn't ask again.
            stripQuarantine(destination)
        } catch {
            log.error("Couldn't move to Applications: \(error.localizedDescription)")
            failure = error.localizedDescription
            return
        }
        relaunch(destination, ejecting: volume(of: bundle))
        exit(0)
        #endif
    }

    /// Tells the person how to move it by hand, if the automatic move failed.
    static func reportFailureIfAny() {
        guard let failure else { return }
        self.failure = nil
        let alert = NSAlert()
        alert.messageText = "Move Albor to Applications"
        alert.informativeText = "Albor couldn't move itself (\(failure)). Quit Albor, drag it into the Applications folder in Finder, and open it from there, so it can update itself."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Where it is

    private static func needsMove(_ bundle: URL) -> Bool {
        let path = bundle.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") { return false }
        return true
    }

    private static func isReadOnly(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) ?? false
    }

    /// Gatekeeper runs a quarantined app opened where it was downloaded from a random read-only path.
    private static func isTranslocated(_ url: URL) -> Bool {
        url.path.contains("/AppTranslocation/")
    }

    /// The disk image's mount point, when Albor runs from one.
    private static func volume(of bundle: URL) -> String? {
        let parts = bundle.pathComponents
        guard parts.count > 2, parts[1] == "Volumes", isReadOnly(bundle) else { return nil }
        return "/Volumes/" + parts[2]
    }

    // MARK: - Moving

    private static func stripQuarantine(_ url: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", url.path]
        try? process.run()
        process.waitUntilExit()
    }

    /// A small shell waits for this process to end, ejects the disk image and opens the new copy.
    private static func relaunch(_ app: URL, ejecting volume: String?) {
        let pid = ProcessInfo.processInfo.processIdentifier
        var script = "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; "
        if let volume { script += "/usr/bin/hdiutil detach -quiet \(quoted(volume)) || /usr/bin/hdiutil detach -quiet -force \(quoted(volume)); " }
        script += "/usr/bin/open \(quoted(app.path))"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try? process.run()
    }

    private static func quoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
