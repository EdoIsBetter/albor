// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCalm.swift
//  Albor
//
//  Reduce animations and Low Power Mode calm every motion, not only those that ask NookDesign.Motion
//  (owner, 25 Dec 2026). The AI panel, notes, the call card and most views ask the Mac's own Reduce Motion:
//  SwiftUI's \.accessibilityReduceMotion or NSWorkspace. Both come down to one NSWorkspace property, so inside
//  Albor it also says yes while Albor's own setting does. The Mac's setting isn't touched, and pages run in
//  processes of their own, so a site still sees the Mac's.
//

import AppKit
import NookDesign

@MainActor enum AlborCalm {
    private static let getter = #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceMotion)
    private static var watching: [NSObjectProtocol] = []
    private static var last = false

    /// Before the first view is built. If the property ever has another shape, it is left alone. (B on Apple silicon, c on Intel.)
    static func install() {
        guard watching.isEmpty, let method = class_getInstanceMethod(NSWorkspace.self, getter),
              let encoding = method_getTypeEncoding(method),
              ["B16@0:8", "c16@0:8"].contains(String(cString: encoding)) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        let mac = unsafeBitCast(method_getImplementation(method), to: Getter.self), getter = getter
        let answer: @convention(block) (AnyObject) -> Bool = { workspace in
            #if DEBUG
            // Tests: as if the Mac's own setting were on, without touching it.
            if UserDefaults.standard.bool(forKey: "albor.debug.macStill") { return true }
            #endif
            return mac(workspace, getter) || NookDesign.Motion.isReducedHere
        }
        method_setImplementation(method, imp_implementationWithBlock(answer))
        last = NookDesign.Motion.isReducedHere
        // Views already open hear of a change the way they hear of the Mac's.
        for name in [UserDefaults.didChangeNotification, .NSProcessInfoPowerStateDidChange] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { tell() }
            })
        }
    }

    private static func tell() {
        let now = NookDesign.Motion.isReducedHere
        guard now != last else { return }
        last = now
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: NSWorkspace.shared)
    }
}
