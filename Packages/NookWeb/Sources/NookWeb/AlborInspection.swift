// Licensed under GPL-3.0. See LICENSE.

import WebKit

/// Extension popups, hidden documents and detached tabs may outlive their opener.
/// Keep only weak references so changing Developer Mode also reaches those views.
@MainActor
public enum AlborInspection {
    private static let views = NSHashTable<WKWebView>.weakObjects()
    private static var enabled = false
    #if os(macOS)
    private static let contexts = NSHashTable<WKWebExtensionContext>.weakObjects()

    public static func register(_ context: WKWebExtensionContext) {
        contexts.add(context)
        context.isInspectable = enabled
    }
    #endif

    public static func register(_ view: WKWebView) {
        views.add(view)
        apply(to: view)
    }

    static func setEnabled(_ on: Bool) {
        enabled = on
        for view in views.allObjects { apply(to: view) }
        #if os(macOS)
        for context in contexts.allObjects { context.isInspectable = on }
        #endif
    }

    private static func apply(to view: WKWebView) {
        view.isInspectable = enabled
        #if os(macOS)
        // Inspect Element is a separate, local inspector entry point.
        let preferences = view.configuration.preferences
        if preferences.responds(to: NSSelectorFromString("_setDeveloperExtrasEnabled:")) {
            preferences.setValue(enabled, forKey: "developerExtrasEnabled")
        }
        #endif
    }
}
