// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRowProbe.swift
//
//  Debug only: sample folders and a split pair in the top row, and drags through the row's own drop
//  zone without a mouse or the floating card. Everything it makes has "?row-" in its address or is
//  one of its two folders, and `row-clean` takes it away.
//

#if DEBUG
import AppKit
import NookDesign
import NookTabsCore
import NookWeb

@MainActor
enum AlborRowProbe {
    private static var made: [UUID] = []
    private static var log: [String] = []

    static func run(_ word: String, _ browser: BrowserManager, _ window: BrowserWindowState) {
        let tabs = browser.tabs
        guard let space = window.spaceID else { return }
        let parts = word.split(separator: ":").map(String.init)

        func items(_ parent: Parent) -> [Item] {
            tabs.children(of: parent).flatMap { [$0] + items(.folder(itemID: $0.id)) }
        }
        let all = [Parent.favorites(spaceID: space), .pinned(spaceID: space), .tabs(spaceID: space)].flatMap(items)
        // After a restart: its folders are the two names holding nothing but its own tabs.
        if made.isEmpty {
            made = all.filter { item in
                let inside = tabs.children(of: .folder(itemID: item.id))
                return item.isFolder && ["School", "Work"].contains(item.displayTitle) && !inside.isEmpty
                    && inside.allSatisfy { $0.url?.query?.hasPrefix("row-") == true }
            }.map(\.id)
        }
        func find(_ name: String) -> Item? {
            all.first { $0.isFolder ? made.contains($0.id) && $0.displayTitle == name : $0.url?.absoluteString.hasSuffix("?" + name) == true }
        }

        switch parts[0] {
        case "row-make":
            func add(_ n: Int, _ parent: Parent, after: UUID?) -> UUID? {
                let id = tabs.open(url: URL(string: "https://example.com/?row-\(n)")!, in: window, placement: .background)
                if let id { tabs.move(id, to: parent, after: after) }
                return id
            }
            let section = Parent.tabs(spaceID: space)
            guard made.isEmpty, let school = tabs.createFolder(title: "School", in: section, after: nil),
                  let work = tabs.createFolder(title: "Work", in: .pinned(spaceID: space), after: nil) else { return }
            made = [school, work]
            var last: UUID?
            for n in 1...3 { last = add(n, .folder(itemID: school), after: last) }
            _ = add(4, .folder(itemID: work), after: nil)
            let five = add(5, section, after: school)
            _ = add(6, section, after: five)
            tabs.openFolder(school)
            if tabs.isOpen(folder: work) { tabs.toggleFolder(work) }
        case "row-fold": if let folder = find(parts[1]) { tabs.toggleFolder(folder.id) }
        case "row-select": if let item = find(parts[1]) { tabs.select(item.id, in: window) }
        case "row-split":
            guard let left = find("row-5"), let right = find("row-6") else { return }
            tabs.select(left.id, in: window)
            browser.splitManager.enterSplit(with: right.id, in: window)
        case "row-unsplit": browser.splitManager.separate(in: window)
        case "row-add": NotificationCenter.default.post(name: AlborSplitHeader.probe, object: parts.count > 1 ? parts[1] : nil)
        case "row-name": browser.splitManager.edit(window) { $0.name = parts[1]; $0.color = parts.count > 2 ? parts[2] : nil; $0.icon = parts.count > 3 ? parts[3] : nil }
        case "row-pane":        // row-pane:<name>, one more pane; row-pane:<name>:min, :back or :<place>
            guard let item = find(parts[1]) else { return }
            switch parts.count > 2 ? parts[2] : "" {
            case "": browser.splitManager.enterSplit(with: item.id, in: window)
            case "min": browser.splitManager.minimize(item.id, in: window)
            case "back": browser.splitManager.restore(item.id, in: window)
            default: browser.splitManager.move(item.id, to: Int(parts[2]) ?? 0, in: window)
            }
        case "row-over", "row-let":     // row-over:<name>:<0…1 across the page>, a tab held there; row-let drops it
            guard let item = find(parts[1]), let area = subview(SplitDropCaptureView.self, in: window), let part = Double(parts[2]) else { log = ["no tab or no page"]; return write() }
            let x = area.bounds.width * part, splits = browser.splitManager
            let joins = splits.canJoin(item.id, in: window.id)
            log = ["area \(area.convert(area.bounds, to: nil)) joins \(joins)"]
            if joins, parts[0] == "row-over" { splits.keepRoom(for: item.id, at: x, of: area.bounds.width, inset: area.inset, in: window.id) }
            if joins, parts[0] == "row-let" {
                let at = area.convert(NSPoint(x: x, y: area.bounds.midY), to: nil)
                splits.fillRoom(with: item.id, at: x, of: area.bounds.width, from: CGPoint(x: at.x, y: (window.window?.contentView?.bounds.height ?? 0) - at.y), in: window.id)
            }
            write()
        case "row-away": browser.splitManager.closeRoom(in: window.id)
        case "row-drag":        // row-drag:<name>:<from x>:<to x>, in the row
            guard let item = find(parts[1]), let zone = zone(in: window), let coordinator = zone.coordinator,
                  let from = Double(parts[2]), let to = Double(parts[3]) else { return }
            let manager = coordinator.manager
            let width = item.isFolder ? manager.acrossFolderWidths[item.id] ?? 80 : manager.acrossTabWidth ?? 100
            manager.sourceRowFrame = CGRect(x: 0, y: 0, width: width, height: 36)
            manager.grabOffset = CGPoint(x: width / 2, y: 0)
            manager.draggedItem = NookDragItem(tabId: item.id, title: item.displayTitle, urlString: "")
            log = []
            Task { @MainActor in
                let steps = max(1, Int(abs(to - from) / 6))
                for step in 0...steps {
                    try? await Task.sleep(for: .milliseconds(12))
                    let x = from + (to - from) * Double(step) / Double(steps)
                    let position = manager.position(in: coordinator.zoneID, layout: coordinator.layout, point: CGPoint(x: x, y: 18), width: zone.bounds.width)
                    if position != manager.dropPosition {
                        manager.activeZone = position.zone
                        manager.dropPosition = position
                        let group = if case .favorites = position.zone { "favourites" } else { "open" }
                        log.append("\(Int(x)): \(group) \(position.index)\(position.folder.flatMap { tabs.item($0)?.displayTitle }.map { " into " + $0 } ?? "")")
                    }
                }
                write()
            }
        case "row-drop", "row-cancel":
            guard let coordinator = zone(in: window)?.coordinator, let id = coordinator.manager.draggedItem?.tabId else { return }
            let position = coordinator.manager.dropPosition
            coordinator.manager.clearDrag()
            if parts[0] == "row-drop", let position { coordinator.onDrop(id, position) }
        case "row-hide": browser.toggleSidebar(for: window)     // as ⌘S
        case "row-swipe", "row-swipe-end":  // row-swipe:<distance>, row-swipe-end:<distance>:<velocity>
            let distance = CGFloat(Double(parts[1]) ?? 0)
            guard let surface = subview(LibrarySwipeSurfaceView.self, in: window) else { log = ["no swipe view"]; return write() }
            if parts[0] == "row-swipe" { surface.onChange(distance) } else { surface.onEnd(distance, CGFloat(Double(parts[2]) ?? 0)) }
            log = ["space \(window.spaceID.flatMap { tabs.space($0) }?.name ?? "-") surface \(surface.convert(surface.bounds, to: nil))"]
            write()
        case "row-menu":        // row-menu:<x>, what a right-click there would open; from the row's left
            guard let surface = subview(LibrarySwipeSurfaceView.self, in: window), let host = window.window else { return }
            let point = surface.convert(NSPoint(x: Double(parts[1]) ?? 0, y: surface.bounds.midY), to: nil)
            log = ["nothing"]
            if let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                var view = host.contentView?.superview?.hitTest(point)
                log = ["hit \(view.map { String(describing: type(of: $0)).prefix(60) } ?? "nil")"]
                while let here = view {
                    if let menu = here.menu(for: event), !menu.items.isEmpty {
                        menu.delegate?.menuNeedsUpdate?(menu)
                        log += menu.items.map { ($0.isSeparatorItem ? "--" : $0.title) + ($0.isEnabled ? "" : " (off)") + ($0.submenu.map { " > \($0.items.map(\.title))" } ?? "") }
                        break
                    }
                    view = here.superview
                }
            }
            write()
        case "row-dump":
            func line(_ item: Item, _ depth: Int) -> [String] {
                let name = item.isFolder ? "[\(made.contains(item.id) ? item.displayTitle : "folder")\(tabs.isOpen(folder: item.id) ? " open" : "")]"
                    : item.url?.query?.hasPrefix("row-") == true ? item.url!.query! : "·"
                return [String(repeating: "  ", count: depth) + name]
                    + tabs.children(of: .folder(itemID: item.id)).flatMap { line($0, depth + 1) }
            }
            log = ["favourites"] + tabs.favorites(of: space).flatMap { line($0, 1) }
                + ["pinned"] + tabs.children(of: .pinned(spaceID: space)).flatMap { line($0, 1) }
                + ["tabs"] + tabs.children(of: .tabs(spaceID: space)).flatMap { line($0, 1) }
            write()
        case "row-clean":
            if window.split != nil { browser.splitManager.separate(in: window) }
            for item in all where item.url?.query?.hasPrefix("row-") == true { tabs.remove(item.id) }
            // Only once they hold nothing else.
            for id in made where tabs.children(of: .folder(itemID: id)).isEmpty { tabs.remove(id) }
            made = []
        default: break
        }
    }

    private static func write() {
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        try? log.joined(separator: "\n").write(toFile: dir + "/row.txt", atomically: true, encoding: .utf8)
    }

    private static func subview<V: NSView>(_ type: V.Type, in window: BrowserWindowState) -> V? {
        func search(_ view: NSView) -> V? { view as? V ?? view.subviews.lazy.compactMap(search).first }
        return window.window?.contentView.flatMap(search)
    }

    /// The row's drop zone: the only one laid out across.
    private static func zone(in window: BrowserWindowState) -> NookDropZoneNSView? {
        func search(_ view: NSView) -> NookDropZoneNSView? {
            if let zone = view as? NookDropZoneNSView, case .across? = zone.coordinator?.layout { return zone }
            return view.subviews.lazy.compactMap(search).first
        }
        return window.window?.contentView.flatMap(search)
    }
}
#endif
