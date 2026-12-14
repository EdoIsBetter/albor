// Licensed under GPL-3.0. See LICENSE.
// Test entry points only. Refuse to use the developer's normal Debug profile.
import Foundation
import ObjectiveC

// Only linked into the test executable. The macOS preferences daemon can ignore
// a temporary HOME. Give standard defaults a fresh Debug suite for this process.
private final class DebugDefaults: UserDefaults {
    static let suite = "org.alborbrowser.albor.debug.test." + ProcessInfo.processInfo.environment["ALBOR_TEST_NONCE"]!
    static let isolated = DebugDefaults(suiteName: suite)!

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        // Folder sync reads the persistent application domain explicitly.
        guard domainName == Bundle.main.bundleIdentifier || domainName == Self.suite else { return nil }
        return super.persistentDomain(forName: Self.suite)
    }
}

func requireDebugProfile() {
    let debug = "org.alborbrowser.albor.debug"
    let environment = ProcessInfo.processInfo.environment
    guard Bundle.main.bundleIdentifier == debug,
          let path = environment["CFFIXED_USER_HOME"], path == environment["HOME"],
          let nonce = environment["ALBOR_TEST_NONCE"], UUID(uuidString: nonce) != nil else {
        fatalError("Run through the isolated Albor Debug test runner")
    }
    let home = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    precondition(home.lastPathComponent == nonce, "Debug profile mismatch: home")
    precondition(home.pathComponents.dropLast().last?.hasPrefix("nook-window-check-") == true, "Debug profile mismatch: parent")
    precondition(Bundle.main.bundleURL.deletingLastPathComponent().resolvingSymlinksInPath().path == home.deletingLastPathComponent().path, "Debug profile mismatch: app")
    precondition(URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path == home.path, "Debug profile mismatch: NSHomeDirectory")
    precondition(support?.resolvingSymlinksInPath().path == home.appendingPathComponent("Library/Application Support").path, "Debug profile mismatch: Application Support")
    let defaults = DebugDefaults.isolated
    guard let method = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard)) else {
        fatalError("Cannot isolate Debug preferences")
    }
    let getter: @convention(block) (AnyObject) -> UserDefaults = { _ in defaults }
    method_setImplementation(method, imp_implementationWithBlock(getter))
    precondition(UserDefaults.standard === defaults)
    atexit { DebugDefaults.isolated.removePersistentDomain(forName: DebugDefaults.suite) }
    defaults.set(nonce, forKey: "AlborTestNonce")
    defaults.set(false, forKey: "SUEnableAutomaticChecks")
    defaults.set(false, forKey: "SUAutomaticallyUpdate")
    defaults.set(true, forKey: "albor.intro.seen")
    let argument = defaults.volatileDomain(forName: UserDefaults.argumentDomain)["NookStateDir"] as? String
    precondition(argument.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == home.appendingPathComponent("state").path,
                 "Debug profile mismatch: tabs \(String(describing: argument)) vs \(home.path)")
    precondition(defaults.persistentDomain(forName: debug)?["AlborTestNonce"] as? String == nonce, "Debug profile mismatch: defaults")
    print("Checked test profile", debug, DebugDefaults.suite, home.path)
}
