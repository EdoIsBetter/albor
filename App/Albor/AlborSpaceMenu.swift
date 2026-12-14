// Licensed under GPL-3.0. See LICENSE.
import AppKit
import NookWeb

/// AppKit supports a subtitle on the same checkable menu item.
@MainActor
final class AlborSpaceMenu: NSObject {
    private var actions: [() -> Void] = []
    private let menu = NSMenu()

    init(space: UUID, canDelete: Bool, open: @escaping () -> Void, rename: @escaping () -> Void,
         theme: @escaping () -> Void, icon: @escaping () -> Void, delete: @escaping () -> Void) {
        super.init()
        menu.autoenablesItems = false
        add("Open", open)
        add("Rename…", rename)
        add("Edit Theme Colour…", theme)
        add("Change Icon…", icon)
        let strict = add("Strict protection") {
            AlborNavigationPolicy.setStrict(!AlborNavigationPolicy.strict(space), for: space)
        }
        strict.state = AlborNavigationPolicy.strict(space) ? .on : .off
        let explanation = "Turns off web features attackers often use, as Apple's Lockdown Mode does. Some sites may not work properly."
        // A standard subtitle wraps at 300 pt even when the menu is wider.
        let label = NSMutableAttributedString(string: strict.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        label.append(NSAttributedString(string: "\n" + explanation,
            attributes: [.font: NSFont.menuFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
        strict.attributedTitle = label
        strict.setAccessibilityHelp(explanation)
        menu.addItem(.separator())
        let remove = add("Delete Space…", delete)
        remove.isEnabled = canDelete
        if canDelete { remove.attributedTitle = NSAttributedString(string: remove.title, attributes: [.foregroundColor: NSColor.systemRed]) }
    }

    @discardableResult private func add(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: #selector(selected(_:)), keyEquivalent: "")
        item.target = self
        item.tag = actions.count
        actions.append(action)
        return item
    }

    @objc private func selected(_ item: NSMenuItem) { actions[item.tag]() }

    func show(at point: NSPoint) {
        withExtendedLifetime(self) { menu.popUp(positioning: nil, at: point, in: nil) }
    }
}
