// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPlacesCheck.swift
//  Albor
//
//  Makes pretend browsers on disk and reads them as an import does. Compiles the shipped source directly:
//
//    swiftc Nook/Managers/ImportManager/{AlborPlaces,AlborSignIns,Arc}.swift \
//           Packages/NookSettings/Sources/NookSettings/SiteRoutingRule.swift Packages/NookTabsCore/Sources/NookTabsCore/*.swift \
//           scripts/tests/AlborPlacesCheck.swift -o /tmp/albor-places-check && /tmp/albor-places-check [home folder]
//
//  With a folder it leaves the pretend browsers in its Library/Application Support, for a test copy of Albor to import.
//

import CommonCrypto
import Compression
import CryptoKit
import Foundation
import SQLite3

@main
struct AlborPlacesCheck {
    static let fm = FileManager.default
    static let now = Date()
    static let since = now.addingTimeInterval(-100 * 86_400)

    static func main() throws {
        let kept = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
        let home = kept ?? fm.temporaryDirectory.appendingPathComponent("albor-places-\(UUID().uuidString)")
        defer { if kept == nil { try? fm.removeItem(at: home) } }
        let support = home.appendingPathComponent("Library/Application Support")
        try chrome(support.appendingPathComponent("Google/Chrome"))
        try firefox(support.appendingPathComponent("Firefox"))
        try zen(support.appendingPathComponent("zen"))
        try arc()
        print("PASS")
    }

    // MARK: Chrome

    static func chrome(_ root: URL) throws {
        try write(["profile": ["info_cache": [
            "Default": ["name": "Person 1", "is_using_default_name": true, "gaia_given_name": "Ada", "avatar_icon": "chrome://theme/IDR_PROFILE_AVATAR_26",
                        "is_using_default_avatar": true, "profile_highlight_color": -2_890_755],
            "Profile 1": ["name": "Work", "avatar_icon": "chrome://theme/IDR_PROFILE_AVATAR_31", "profile_color_seed": -14_575_885],
            "Profile 9": ["name": "Gone"],
        ], "profiles_order": ["Profile 1", "Default"]]], root.appendingPathComponent("Local State"))
        for (folder, tag) in [("Default", "home"), ("Profile 1", "work")] {
            let dir = root.appendingPathComponent(folder)
            func page(_ i: Int) -> [String: Any] { ["type": "url", "name": "Mark \(i)", "url": "https://\(tag).example/mark/\(i)"] }
            try write(["roots": ["bookmark_bar": ["type": "folder", "children": [page(1), ["type": "folder", "name": "Deep", "children": [page(2)]],
                                                                                 ["type": "url", "name": "js", "url": "javascript:void(0)"]]],
                                 "other": ["type": "folder", "children": [page(3)]]]], dir.appendingPathComponent("Bookmarks"))
            let micros = { (days: Double) in Int64((now.timeIntervalSince1970 - days * 86_400 + 11_644_473_600) * 1_000_000) }
            try database(dir.appendingPathComponent("History"), ["CREATE TABLE urls(url TEXT, title TEXT, last_visit_time INTEGER, hidden INTEGER)",
                "INSERT INTO urls VALUES('https://\(tag).example/seen','Seen',\(micros(1)),0),('https://\(tag).example/old','Old',\(micros(200)),0),('chrome://settings','S',\(micros(1)),0)"])
        }
        // Work: a pinned tab, two tabs in a green group, a loose one that went back a page, and one closed.
        var file = Snss()
        for (tab, index) in [(1, 0), (2, 1), (3, 2), (4, 3), (5, 4)] { file.tab(Int32(tab), window: 9, index: Int32(index)) }
        file.page(1, 0, "https://work.example/pinned", "Pinned é"); file.pin(1)
        file.page(2, 0, "https://work.example/a", "A"); file.group(2)
        file.page(3, 0, "https://work.example/b", "B"); file.group(3)
        file.name("Launch", color: 4)
        file.page(4, 0, "https://work.example/first", "First"); file.page(4, 1, "https://work.example/second", "Second"); file.select(4, 0)
        file.page(5, 0, "https://work.example/closed", "Closed"); file.close(5)
        try put(file.data, root.appendingPathComponent("Profile 1/Sessions/Session_1"))
        var other = Snss()
        other.tab(7, window: 3, index: 0); other.page(7, 0, "https://home.example/open", "Open")
        try put(other.data, root.appendingPathComponent("Default/Sessions/Session_1"))

        let places = AlborChromium.places(root, id: "chrome", chromePictures: true, since: since)
        same(places.map(\.name), ["Work", "Ada"], "the browser's own order; a filler name gives way to the person's; a deleted profile is skipped")
        same(places.map(\.icon), ["🦊", nil], "a chosen picture is an icon, the standing one is not")
        same(places.map(\.look.colors), [["#2196F3"], []], "a picked colour comes, the highlight every profile has does not")
        same(places[0].favorites, [.tab(url: "https://work.example/pinned", title: "Pinned é", name: nil)], "pinned")
        same(places[0].open, [
            .folder(title: "Launch", color: "#188038", children: [.tab(url: "https://work.example/a", title: "A", name: nil),
                                                                 .tab(url: "https://work.example/b", title: "B", name: nil)]),
            .tab(url: "https://work.example/first", title: "First", name: nil),
        ], "a group is a folder with its name and colour; the page showing, not the last; closed tabs stay closed")
        same(places[1].open, [.tab(url: "https://home.example/open", title: "Open", name: nil)], "each profile has its own tabs")
        same(places[0].bookmarks.map(\.folder), [nil, "Deep", "Other bookmarks"], "bookmark folders kept, scripts left out")
        same(places[0].history.map(\.url), ["https://work.example/seen"], "only what Albor would keep")

        // Its passwords and sign-ins, locked as Chrome locks them.
        let key = AlborSignIns.stretch("pretend"), dir = root.appendingPathComponent("Profile 1")
        let soon = Int64((now.timeIntervalSince1970 + 86_400 + 11_644_473_600) * 1_000_000)
        func sealed(_ text: String, _ host: String? = nil) -> String {
            let plain = (host.map { Data(SHA256.hash(data: Data($0.utf8))) } ?? Data()) + Data(text.utf8)
            return (Data("v10".utf8) + encrypt(plain, key)).map { String(format: "%02X", $0) }.joined()
        }
        try database(dir.appendingPathComponent("Login Data"), ["CREATE TABLE logins(origin_url TEXT, username_value TEXT, password_value BLOB, blacklisted_by_user INTEGER, date_last_used INTEGER)",
            "INSERT INTO logins VALUES('https://work.example/login','ada',X'\(sealed("old"))',0,1),('https://work.example/login','ada',X'\(sealed("new ü"))',0,2),('https://never.example','',X'',1,0)"])
        try database(dir.appendingPathComponent("Network/Cookies"), ["CREATE TABLE meta(key TEXT, value TEXT)", "INSERT INTO meta VALUES('version','24')",
            "CREATE TABLE cookies(host_key TEXT, name TEXT, encrypted_value BLOB, value TEXT, path TEXT, expires_utc INTEGER, has_expires INTEGER, is_secure INTEGER, is_httponly INTEGER, samesite INTEGER, top_frame_site_key TEXT)",
            "INSERT INTO cookies VALUES('.work.example','sid',X'\(sealed("yes", ".work.example"))','','/',\(soon),1,1,1,1,''),('.work.example','moved',X'\(sealed("no", ".evil.example"))','','/',\(soon),1,1,1,1,''),('.work.example','late',X'\(sealed("no", ".work.example"))','','/',1,1,1,1,1,''),('.ads.example','inside',X'\(sealed("no", ".ads.example"))','','/',\(soon),1,1,1,1,'https://work.example')"])
        let found = try AlborSignIns.read(root: root, passphrase: "pretend", folders: ["Profile 1", "Default"])
        same(found.logins.map(\.password), ["new ü"], "the password used last; sites never to save for are left out")
        same(found.cookies["Profile 1"]?.map(\.name), ["sid"], "not a cookie of another site, an old one, or one set inside another site")
        same(found.cookies["Profile 1"]?.first.map { [$0.value, "\($0.isSecure)", "\($0.isHTTPOnly)"] }, ["yes", "true", "true"], "a cookie keeps its rules")
        same(found.cookies["Default"]?.count, 0, "one profile's sign-ins are never another's")
        do { _ = try AlborSignIns.read(root: root, passphrase: "wrong", folders: ["Profile 1"]); fatalError("a wrong key must not pass") }
        catch AlborSignIns.Trouble.unreadable {}
    }

    // MARK: Firefox

    static func firefox(_ root: URL) throws {
        try put(Data("[Install1]\nDefault=Profiles/b.default-release\n[Profile0]\nName=Side\nIsRelative=1\nPath=Profiles/a.side\n[Profile1]\nName=default-release\nIsRelative=1\nPath=Profiles/b.default-release\n[Profile2]\nName=empty\nIsRelative=1\nPath=Profiles/c.empty\n".utf8),
                root.appendingPathComponent("profiles.ini"))
        let main = root.appendingPathComponent("Profiles/b.default-release"), side = root.appendingPathComponent("Profiles/a.side")
        try places(main, tag: "fox"); try places(side, tag: "side")
        try write(["identities": [["userContextId": 1, "public": true, "icon": "fingerprint", "color": "blue", "l10nId": "user-context-personal"],
                                  ["userContextId": 2, "public": true, "icon": "briefcase", "color": "orange", "l10nId": "user-context-work"],
                                  ["userContextId": 6, "public": true, "icon": "pet", "color": "pink", "name": "Cats"],
                                  ["userContextId": 5, "public": false, "name": "userContextIdInternal.thumbnail"]]], main.appendingPathComponent("containers.json"))
        func tab(_ url: String, _ more: [String: Any] = [:]) -> [String: Any] {
            ["entries": [["url": "https://fox.example/back", "title": "Back"], ["url": url, "title": "T"]], "index": 2].merging(more) { $1 }
        }
        try pack(["windows": [["tabs": [tab("https://fox.example/pin", ["pinned": true]), tab("https://fox.example/plain"),
                                        tab("https://fox.example/g", ["groupId": "g1"]), tab("https://fox.example/work", ["userContextId": 2]),
                                        tab("https://fox.example/cat", ["userContextId": 6]), tab("about:config")],
                               "groups": [["id": "g1", "name": "Trip", "color": "cyan"]]]]], main.appendingPathComponent("sessionstore-backups/recovery.jsonlz4"))
        let found = AlborGecko.firefoxPlaces(root, id: "firefox", since: since)
        same(found.map(\.name), ["Personal", "Work", "Cats", "Side"], "the profile in use first, each used container after it, empty ones skipped")
        same(found.map(\.icon), [nil, "briefcase", "pawprint", nil], "container icons")
        same(found[1].look.colors + found[2].look.colors, ["#FF9F00", "#FF4BDA"], "container colours")
        same(Set(found.map(\.logins)).count, 4, "each container has its own logins")
        same(found[0].favorites.count, 1, "pinned"); same(found[0].open.map(\.tabCount), [1, 1], "containers' tabs and Firefox's own pages are not here")
        same(found[0].open.last, .folder(title: "Trip", color: "#007B83", children: [.tab(url: "https://fox.example/g", title: "T", name: nil)]), "tab group")
        same(found[0].bookmarks.map(\.folder), [nil, "Read › Later", "Other bookmarks"], "bookmark folders; tags are not bookmarks")
        same(found[0].history.map(\.url), ["https://fox.example/seen"], "history")
    }

    static func places(_ profile: URL, tag: String) throws {
        let micros = Int64((now.timeIntervalSince1970 - 86_400) * 1_000_000)
        try database(profile.appendingPathComponent("places.sqlite"), [
            "CREATE TABLE moz_places(id INTEGER PRIMARY KEY, url TEXT, title TEXT, hidden INTEGER, last_visit_date INTEGER)",
            "CREATE TABLE moz_bookmarks(id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, guid TEXT)",
            "INSERT INTO moz_places VALUES(1,'https://\(tag).example/seen','Seen',0,\(micros)),(2,'https://\(tag).example/x','X',0,1),(3,'https://\(tag).example/y','Y',1,\(micros))",
            """
            INSERT INTO moz_bookmarks VALUES(1,2,NULL,0,0,'','root________'),(2,2,NULL,1,0,'menu','menu________'),(3,2,NULL,1,1,'toolbar','toolbar_____'),
            (4,2,NULL,1,2,'tags','tags________'),(5,2,NULL,1,3,'unfiled','unfiled_____'),(10,1,1,3,0,'One','a'),(11,2,NULL,3,1,'Read','b'),
            (12,2,NULL,11,0,'Later','c'),(13,1,2,12,0,'Two','d'),(14,1,3,5,0,NULL,'e'),(15,2,NULL,4,0,'atag','f'),(16,1,1,15,0,NULL,'g')
            """])
    }

    // MARK: Zen

    static func zen(_ root: URL) throws {
        try put(Data("[Profile0]\nName=Default (release)\nIsRelative=1\nPath=Profiles/z\nDefault=1\n".utf8), root.appendingPathComponent("profiles.ini"))
        let profile = root.appendingPathComponent("Profiles/z")
        try places(profile, tag: "zen")
        func tab(_ path: String, _ space: String?, _ more: [String: Any] = [:]) -> [String: Any] {
            var out: [String: Any] = ["entries": [["url": "https://zen.example/" + path, "title": path]], "index": 1, "userContextId": 0]
            if let space { out["zenWorkspace"] = space }
            return out.merging(more) { $1 }
        }
        try pack(["spaces": [["uuid": "A", "name": "Studio", "icon": "chrome://browser/skin/zen-icons/selectable/planet.svg", "containerTabId": 0,
                              "theme": ["gradientColors": [["c": [10, 20, 30], "isPrimary": false], ["c": [250.4, 120, 60], "isPrimary": true]], "texture": 0.5]],
                             ["uuid": "B", "name": "Bank", "icon": "🏦", "containerTabId": 3, "theme": ["gradientColors": []]],
                             ["uuid": "C", "name": "Later", "containerTabId": 0]],
                  "folders": [["id": "f1", "name": "Outer", "workspaceId": "A"], ["id": "f2", "name": "Inner", "parentId": "f1", "workspaceId": "A"]],
                  "tabs": [tab("essential", nil, ["pinned": true, "zenEssential": true]), tab("bank-essential", nil, ["pinned": true, "zenEssential": true, "userContextId": 3]),
                           tab("deep", "A", ["pinned": true, "groupId": "f2", "zenStaticLabel": "My name"]), tab("outer", "A", ["pinned": true, "groupId": "f1"]),
                           tab("pin", "A", ["pinned": true]), tab("open", "A"), tab("empty", "A", ["zenIsEmpty": true]),
                           tab("money", "B", ["userContextId": 3])]], profile.appendingPathComponent("zen-sessions.jsonlz4"))
        let found = AlborGecko.zenPlaces(root, id: "zen", since: since)
        same(found.map(\.name), ["Studio", "Bank", "Later"], "spaces in order, one with nothing in it too"); same(found.map(\.icon), ["🪐", "🏦", nil], "icons")
        same(found[0].look, AlborPlaceLook(colors: ["#FA783C", "#0A141E"], grain: 0.5, texture: nil), "both colours of the gradient, the main one first")
        same(found[0].pinned, [
            .folder(title: "Outer", color: nil, children: [
                .folder(title: "Inner", color: nil, children: [.tab(url: "https://zen.example/deep", title: "deep", name: "My name")]),
                .tab(url: "https://zen.example/outer", title: "outer", name: nil)]),
            .tab(url: "https://zen.example/pin", title: "pin", name: nil)], "folders in folders, renamed tabs")
        same(found[0].favorites.map(\.tabCount).count, 1, "an Essential in a container shows only there"); same(found[1].favorites.count, 2, "and the others everywhere")
        same(found.map { $0.open.count }, [1, 1, 0], "open tabs")
        same(found[0].logins == found[1].logins, false, "a space in a container has its own logins")
        same(found.map { $0.bookmarks.count }, [3, 0, 0], "bookmarks once, with the first space")
    }

    // MARK: Arc

    static func arc() throws {
        func color(_ r: Double, _ g: Double, _ b: Double) -> [String: Any] { ["red": r, "green": g, "blue": b, "alpha": 1] }
        let theme: [String: Any] = ["background": ["single": ["_0": ["style": ["color": ["_0": ["blendedGradient": ["_0": [
            "baseColors": [color(1, 0.5, 0), color(0, 0.5, 1)], "modifiers": ["noiseFactor": 0.3, "overlay": "grain"]]]]]]]]]]
        let look = arcTheme(theme)
        same(look.colors, ["#FF8000", "#0080FF"], "an Arc gradient keeps its colours"); same(look.grain, 0.3, "and its grain")
        same([arcIcon(["emoji_v2": "🧪"]), arcIcon(["icon": "planet"]), arcIcon(["icon": "flash"]), arcIcon(nil)], ["🧪", "🪐", "bolt", nil], "Arc icons")
        // An odd window's container first; a pinned list known only by its tab's parent; favourites known only by their kind.
        let side = try parseArcSidebarData(JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [
            ["spaces": ["x", ["id": "x", "title": "Odd"]], "items": []],
            ["spaces": ["a", ["id": "a", "title": "Home", "profile": ["default": true], "containerIDs": ["pinned", "pins"]], "b", ["id": "b", "title": "Empty"]],
             "items": [["id": "t", "parentID": "pins", "data": ["tab": ["savedURL": "https://arc.example/t", "savedTitle": "T"]]],
                       ["id": "top", "childrenIds": ["f"], "data": ["itemContainer": ["containerType": ["topApps": ["_0": ["default": true]]]]]],
                       ["id": "f", "data": ["tab": ["savedURL": "https://arc.example/f"]]]]],
        ]]]))
        same(side.spaces.map(\.title), ["Home", "Empty"], "the fullest container"); same(side.spaces[0].pinned.count, 1, "tabs known by their parent")
        same(side.favorites["default"]?.count, 1, "favourites known by their kind")
    }

    // MARK: Making files

    struct Snss {
        var data = Data("SNSS".utf8) + le(3)
        static let groupID = Data(repeating: 7, count: 16)
        mutating func add(_ id: UInt8, _ body: Data) {
            let size = UInt16(body.count + 1)
            data += Data([UInt8(size & 0xFF), UInt8(size >> 8), id]) + body
        }
        mutating func tab(_ tab: Int32, window: Int32, index: Int32) { add(0, le(window) + le(tab)); add(2, le(tab) + le(index)) }
        mutating func page(_ tab: Int32, _ index: Int32, _ url: String, _ title: String) {
            let address = Data(url.utf8), words = Array(title.utf16)
            var body = le(tab) + le(index) + le(Int32(address.count)) + address + Data(count: (4 - address.count % 4) % 4) + le(Int32(words.count))
            for unit in words { body += Data([UInt8(unit & 0xFF), UInt8(unit >> 8)]) }
            add(6, le(Int32(body.count)) + body)
        }
        mutating func pin(_ tab: Int32) { add(12, le(tab) + Data([1, 0, 0, 0])) }
        mutating func select(_ tab: Int32, _ index: Int32) { add(7, le(tab) + le(index)) }
        mutating func close(_ tab: Int32) { add(16, le(tab) + Data(count: 12)) }
        mutating func group(_ tab: Int32) { add(25, le(tab) + Data(count: 4) + Self.groupID + Data([1, 0, 0, 0])) }
        mutating func name(_ name: String, color: Int32) {
            let words = Array(name.utf16)
            var body = Self.groupID + le(Int32(words.count))
            for unit in words { body += Data([UInt8(unit & 0xFF), UInt8(unit >> 8)]) }
            body += Data(count: (4 - words.count * 2 % 4) % 4) + le(color)
            add(27, le(Int32(body.count)) + body)
        }
    }
    static func le(_ value: Int32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }

    static func put(_ data: Data, _ file: URL) throws {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }
    static func write(_ json: [String: Any], _ file: URL) throws { try put(JSONSerialization.data(withJSONObject: json), file) }
    static func pack(_ json: [String: Any], _ file: URL) throws {
        let plain = [UInt8](try JSONSerialization.data(withJSONObject: json))
        var out = [UInt8](repeating: 0, count: plain.count * 2 + 64)
        let size = compression_encode_buffer(&out, out.count, plain, plain.count, nil, COMPRESSION_LZ4_RAW)
        precondition(size > 0)
        try put(Data("mozLz40\0".utf8) + le(Int32(plain.count)) + Data(out.prefix(size)), file)
    }
    static func database(_ file: URL, _ statements: [String]) throws {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: file)
        var db: OpaquePointer?
        precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        for sql in statements { precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)) + " in " + sql) }
    }
    static func encrypt(_ plain: Data, _ key: [UInt8]) -> Data {
        let body = [UInt8](plain), start = [UInt8](repeating: 0x20, count: 16)
        var out = [UInt8](repeating: 0, count: body.count + 16), moved = 0
        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding), key, 16, start, body, body.count, &out, out.count, &moved)
        return Data(out.prefix(moved))
    }
    static func same<T: Equatable>(_ got: T, _ want: T, _ what: String) {
        guard got != want else { return }
        print("FAIL: \(what)\n  got  \(got)\n  want \(want)")
        exit(1)
    }
}
