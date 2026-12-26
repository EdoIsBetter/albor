// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPage.swift
//  Albor
//
//  A page as an AI drives it: a map of what can be acted on with a short ref for each, actions by ref or by
//  a point of the last screenshot, real mouse events, a look at what covers the target, and what changed
//  afterwards. The design is Yab's (Apache-2.0: AgentPage.swift for the map, refs, frames, cover check and
//  diff; AgentBenchPage.swift for the order of an action). Albor asks the person its own questions, on the
//  control that would really be pressed, and looks again right before pressing.
//  AppKit and WebKit only, with AlborTyping, so it can be checked on its own.
//

import AppKit
import WebKit

/// What would be pressed, read from the page: BrowserToolExecutor's click target, and what the tools need.
struct AlborPageTarget: Equatable {
    var label = "", same = "", text = "", amount = "", language = "", sample = "", name = ""
    var cardForm = false, sendsForm = false, link = false
    /// A control by what it is or how it behaves; false for a bare patch of page or a canvas.
    var control = false
    var canvas = false, file = false, secret = false, disabled = false, select = false, draggable = false

    init() {}
    init(_ d: [String: Any]) {
        func s(_ key: String) -> String { d[key] as? String ?? "" }
        func b(_ key: String) -> Bool { (d[key] as? NSNumber)?.boolValue ?? false }
        label = s("label"); same = s("same"); text = s("text"); amount = s("amount"); language = s("language")
        sample = s("sample"); name = s("name"); cardForm = b("cardForm"); sendsForm = b("sendsForm"); link = b("link")
        control = b("control"); canvas = b("canvas"); file = b("file"); secret = b("secret"); disabled = b("disabled")
        select = b("select"); draggable = b("draggable")
    }
}

/// Where an action goes.
enum AlborAim: Equatable {
    case ref(String)
    /// A CSS selector, a control's visible words, a field's label: the ways in from before the map.
    case selector(String), text(String), field(String)
    /// A point of the last screenshot, in its pixels.
    case pixel(Double, Double)
    /// A point of the page's viewport.
    case css(CGPoint)
}

/// The answer to "may this be pressed": nil refusal is yes. `undo` takes back what was counted as paid.
struct AlborVerdict {
    var refusal: String?
    var undo: @MainActor () -> Void = {}
}

/// What the app around the page decides.
struct AlborPageEnv {
    /// BrowserToolExecutor's script that reads what a button would pay.
    var payment: String
    /// The page is an online editor's document (AlborEditors).
    var knownEditor = false
    /// A tab Look It Up opened to act on: nothing is pressed without going through `approve`, and nothing dragged.
    var guarded = false
    /// Words ending the action: Stop was pressed, or the person moved to another tab.
    var stop: @MainActor () -> String? = { nil }
    /// The AI's cursor, to a point of the viewport.
    var cursor: @MainActor (CGPoint) async -> Void = { _ in }
    /// Albor's question about pressing this control.
    var approve: @MainActor (AlborPageTarget) async -> AlborVerdict = { _ in AlborVerdict() }
    /// A plain yes or no from the person.
    var ask: @MainActor (_ action: String, _ lines: [String]) async -> Bool = { _, _ in false }
    /// A reason not to fill this field (a tab Look It Up is guarding).
    var mayFill: @MainActor (String) -> String? = { _ in nil }
    /// Words from the page, marked as data.
    var fence: @MainActor (String) -> String = { $0 }
}

struct AlborActResult {
    var words: String
    var error = false
}

@MainActor
final class AlborPage {
    private weak var webView: WKWebView?
    private static let world = WKContentWorld.world(name: "albor-hands")
    private static let pages = NSMapTable<WKWebView, AlborPage>.weakToStrongObjects()

    static func of(_ webView: WKWebView) -> AlborPage {
        if let page = pages.object(forKey: webView) { return page }
        let page = AlborPage(webView)
        pages.setObject(page, forKey: webView)
        return page
    }

    private init(_ webView: WKWebView) { self.webView = webView }

    private static weak var pressing: AlborPage?
    private var watch: AlborPersonWatch?
    /// An action is running on this page and the person hasn't touched it.
    static func isPressing(_ webView: WKWebView) -> Bool {
        guard let page = pressing, page.webView === webView, let watch = page.watch else { return false }
        return !watch.acted
    }

    /// What each ref was called in the latest map, for the step the person reads.
    private(set) static var names: [String: String] = [:]

    /// Refs never repeat in a tab, across pages too: an old page's e5 is not the next one's.
    private var nextRef = 0
    private var tokens = 0
    private struct Frame { var info: WKFrameInfo; var parent: Int; var key: Int }
    private var frames: [Int: Frame] = [:]
    private var frameIDs: [String: Int] = [:]
    private var shot: AlborPageRules.Shot?

    // MARK: - One action at a time

    private var running: Task<Void, Never>?

    /// Calls sent together take their turn: two presses must not interleave.
    private func serially<T: Sendable>(_ work: @escaping @MainActor () async -> T) async -> T {
        let before = running
        let task = Task { @MainActor () -> T in
            await before?.value
            return await work()
        }
        running = Task { _ = await task.value }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    // MARK: - Running script

    @MainActor private final class Once<T> {
        private var continuation: CheckedContinuation<T?, Never>?
        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }
        func resume(_ value: T?) { continuation?.resume(returning: value); continuation = nil }
    }

    /// A function body in the page's frame; nil when it didn't answer in time (a dialog is up) or failed.
    private func run(_ body: String, _ arguments: [String: Any] = [:], frame: Int = 0, seconds: Double = 5) async -> [String: Any]? {
        guard let webView else { return nil }
        var info: WKFrameInfo?
        if frame != 0 { guard let found = frames[frame]?.info else { return nil }; info = found }
        return await run(body, arguments, in: info, webView, seconds: seconds)
    }

    private func run(_ body: String, _ arguments: [String: Any], in info: WKFrameInfo?, _ webView: WKWebView, seconds: Double = 5) async -> [String: Any]? {
        await withCheckedContinuation { (done: CheckedContinuation<[String: Any]?, Never>) in
            let once = Once(done)
            webView.callAsyncJavaScript(body, arguments: arguments, in: info, in: Self.world) { result in
                MainActor.assumeIsolated {
                    if case .success(let value) = result { once.resume(value as? [String: Any]) } else { once.resume(nil) }
                }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                once.resume(nil)
            }
        }
    }

    // MARK: - Frames

    private struct Node { var info: WKFrameInfo?; var children: [Node] = [] }

    private func frameTree() async -> Node {
        guard let webView else { return Node() }
        let flat = await AlborTyping.frames(webView)
        var at = 0
        func build(_ depth: Int) -> Node {
            var node = Node(info: flat[at].info)
            at += 1
            while at < flat.count, flat[at].depth > depth { node.children.append(build(flat[at].depth)) }
            return node
        }
        return flat.isEmpty ? Node() : build(flat[0].depth)
    }

    /// The frame under `node` an iframe element holds: by its address, the `nth` of those that share it, else by size.
    private func match(_ src: String, _ w: Double, _ h: Double, nth: Int, under node: Node) async -> Node? {
        var all: [Node] = []
        func collect(_ n: Node) { for child in n.children { all.append(child); collect(child) } }
        collect(node)
        func bare(_ s: String) -> String { s.components(separatedBy: "#")[0] }
        var same = all.filter { $0.info?.request.url?.absoluteString == src }
        if same.isEmpty { same = all.filter { bare($0.info?.request.url?.absoluteString ?? "") == bare(src) && !src.isEmpty } }
        if same.count > nth { return same[nth] }
        guard let webView else { return nil }
        for candidate in all {
            guard let info = candidate.info,
                  let size = await run("return { w: innerWidth, h: innerHeight };", [:], in: info, webView),
                  abs((size["w"] as? Double ?? -99) - w) < 3, abs((size["h"] as? Double ?? -99) - h) < 3 else { continue }
            return candidate
        }
        return all.count == 1 ? all.first : nil
    }

    /// The number a frame goes by in refs: the same for the same iframe element while its page lasts.
    private func frameID(parent: Int, key: Int, info: WKFrameInfo) -> Int {
        let name = "\(parent)/\(key)"
        let id = frameIDs[name] ?? frameIDs.count + 1
        frameIDs[name] = id
        frames[id] = Frame(info: info, parent: parent, key: key)
        return id
    }

    // MARK: - The map

    /// The page as it is now; nil when it doesn't answer.
    func look() async -> AlborSnapshot? {
        let tree = await frameTree()
        var names: [String: String] = [:]
        var looked = 0
        func walk(_ node: Node, _ id: Int) async -> AlborSnapshot? {
            guard let found = await run(AlborPageScript.map, ["prefix": id == 0 ? "" : "f\(id)", "base": nextRef], frame: id) else { return nil }
            nextRef = max(nextRef, found["n"] as? Int ?? 0)
            var out = AlborSnapshot(url: found["url"] as? String ?? "", doc: found["doc"] as? String ?? "",
                                    title: found["title"] as? String ?? "", said: found["said"] as? [String] ?? [])
            let own = (found["lines"] as? [[String: Any]] ?? []).map {
                AlborLine(text: $0["t"] as? String ?? "", inView: ($0["v"] as? NSNumber)?.boolValue ?? true)
            }
            names.merge(found["names"] as? [String: String] ?? [:]) { _, new in new }
            var inner: [Int: [AlborLine]] = [:]
            var seen: [String: Int] = [:]
            for marker in found["frames"] as? [[String: Any]] ?? [] {
                guard let key = marker["k"] as? Int, let at = marker["at"] as? Int else { continue }
                let src = marker["src"] as? String ?? "", depth = marker["depth"] as? Int ?? 0
                let visible = (marker["v"] as? NSNumber)?.boolValue ?? true
                let pad = String(repeating: "  ", count: depth)
                let host = URL(string: src)?.host ?? "another site"
                let nth = seen[src, default: 0]
                seen[src] = nth + 1
                looked += 1
                var block: [AlborLine] = []
                if looked <= 20, let child = await match(src, marker["w"] as? Double ?? 0, marker["h"] as? Double ?? 0, nth: nth, under: node),
                   let info = child.info {
                    let frame = frameID(parent: id, key: key, info: info)
                    if let got = await walk(child, frame), !got.lines.isEmpty {
                        block = [AlborLine(text: pad + "frame f\(frame) (\(host))", inView: visible)]
                            + got.lines.map { AlborLine(text: pad + "  " + $0.text, inView: visible && $0.inView) }
                        out.said += got.said
                    }
                } else {
                    block = [AlborLine(text: pad + "(a frame from \(host) that couldn't be read)", inView: visible)]
                }
                inner[at, default: []] += block
            }
            for index in 0...own.count {
                if let block = inner[index] { out.lines += block }
                if index < own.count { out.lines.append(own[index]) }
            }
            return out
        }
        let result = await walk(tree, 0)
        if result != nil { Self.names = names }
        return result
    }

    /// The map as the tool says it.
    func map(filter: String = "", limit: Int = .max, env: AlborPageEnv) async -> AlborActResult {
        await serially { [self] in
            guard let now = await look() else { return AlborActResult(words: Self.silent, error: true) }
            return AlborActResult(words: "“\(AlborPageRules.clip(now.title, 80))” \(AlborPageRules.clip(now.url, 200))\n"
                                  + AlborPageRules.render(now.lines, filter: filter, limit: limit))
        }
    }

    private static let silent = "The page didn't answer. It may be showing a dialog the person has to answer, or still loading."

    // MARK: - Finding the target

    private struct Located {
        var token = ""
        var frame = 0
        /// In the page's own viewport (CSS pixels).
        var point = CGPoint.zero
        var target = AlborPageTarget()
        /// Why real events can't go there.
        var unclickable: String?
        /// Resolved from a point, not from a named element.
        var byPoint = false
    }

    private enum Found { case one(Located), no(String) }

    private func arguments(_ extra: [String: Any], frame: Int) -> [String: Any] {
        var out: [String: Any] = ["mode": "point", "key": "", "x": 0, "y": 0, "scroll": true, "token": "", "base": nextRef,
                                  "prefix": frame == 0 ? "" : "f\(frame)", "editor": false]
        out.merge(extra) { _, new in new }
        return out
    }

    private static func covered(_ found: [String: Any], _ fence: (String) -> String) -> String? {
        guard let over = found["covered"] as? String else { return nil }
        let buttons = found["buttons"] as? [String] ?? []
        return "Not done: something covers it.\n"
            + fence("Covered by “\(over)”" + (buttons.isEmpty ? ": close it first (page_elements shows what is there)." : ": deal with it first (\(buttons.joined(separator: ", "))).") )
    }

    private func locate(_ aim: AlborAim, scroll: Bool, env: AlborPageEnv) async -> Found {
        guard let webView else { return .no("No active tab") }
        tokens += 1
        let token = "t\(tokens)"
        var mode = "ref", key = "", frame = 0
        var point = CGPoint.zero
        switch aim {
        case .ref(let ref):
            guard AlborPageRules.isRef(ref) else { return .no("“\(ref.prefix(20))” isn't a ref. Refs look like e12 or f1e3; page_elements lists them.") }
            key = ref
            frame = AlborPageRules.frame(of: ref)
            if frame != 0, frames[frame] == nil { return .no("That frame isn't known any more. Take page_elements again.") }
        case .selector(let s): mode = "selector"; key = s
        case .text(let s): mode = "text"; key = s
        case .field(let s): mode = "field"; key = s
        case .css(let p): mode = "point"; point = p
        case .pixel(let x, let y):
            mode = "point"
            guard let shot else { return .no("Take a screenshot first: x and y are points of the latest one.") }
            guard let at = AlborPageRules.point(x: x, y: y, in: shot) else {
                return .no("That point is outside the screenshot (\(Int(shot.width)) × \(Int(shot.height)) pixels).")
            }
            let now = await run(AlborPageScript.scrollAt)
            guard shot.url == webView.url?.absoluteString, abs(Double(webView.bounds.width) - shot.viewWidth) < 1,
                  abs(Double(AlborPageMouse.scale(webView)) - shot.scale) < 0.001,
                  abs((now?["x"] as? Double ?? -1) - shot.scrollX) < 2, abs((now?["y"] as? Double ?? -1) - shot.scrollY) < 2 else {
                return .no("The page has moved since that screenshot (scrolled, resized or gone elsewhere). Take a new one.")
            }
            guard at.x < (now?["w"] as? Double ?? 0), at.y < (now?["h"] as? Double ?? 0) else { return .no("That point is outside the page.") }
            point = at
        }
        let script = AlborPageScript.locate(payment: env.payment)
        var offset = CGPoint.zero
        var found: [String: Any] = [:]
        for _ in 0..<6 {
            guard let answer = await run(script, arguments(["mode": mode, "key": key, "x": point.x, "y": point.y, "scroll": scroll,
                                                            "token": token, "editor": env.knownEditor], frame: frame), frame: frame) else {
                return .no(Self.silent)
            }
            nextRef = max(nextRef, answer["n"] as? Int ?? 0)
            // A frame of another site under the point: on into it.
            guard let child = answer["child"] as? [String: Any], let key = child["k"] as? Int else { found = answer; break }
            let tree = await frameTree()
            func node(_ n: Node, _ info: WKFrameInfo?) -> Node? {
                if n.info?.request.url == info?.request.url, info != nil { return n }
                return n.children.lazy.compactMap { node($0, info) }.first
            }
            let here = frame == 0 ? tree : node(tree, frames[frame]?.info) ?? tree
            guard let next = await match(child["src"] as? String ?? "", child["w"] as? Double ?? 0, child["h"] as? Double ?? 0, nth: 0, under: here),
                  let info = next.info else {
                return .no("That point is in a frame Albor can't look into, so nothing was pressed.")
            }
            offset.x += child["ox"] as? Double ?? 0
            offset.y += child["oy"] as? Double ?? 0
            point = CGPoint(x: child["x"] as? Double ?? 0, y: child["y"] as? Double ?? 0)
            frame = frameID(parent: frame, key: key, info: info)
        }
        if let error = found["error"] as? String { return .no(error) }
        if let cover = Self.covered(found, env.fence) { return .no(cover) }
        guard found["same"] != nil else { return .no(Self.silent) }
        var located = Located(token: token, frame: frame, target: AlborPageTarget(found),
                              unclickable: found["unclickable"] as? String, byPoint: mode == "point")
        var local = CGPoint(x: found["x"] as? Double ?? 0, y: found["y"] as? Double ?? 0)
        if mode == "point" {
            located.point = CGPoint(x: local.x + offset.x, y: local.y + offset.y)
        } else {
            // Out through other sites' frames to the page's own viewport, looking for what covers each.
            var at = frame
            while at != 0, let f = frames[at], located.unclickable == nil {
                guard let out = await run(AlborPageScript.frameAt, arguments(["k": f.key, "x": local.x, "y": local.y], frame: f.parent), frame: f.parent) else {
                    return .no(Self.silent)
                }
                if let error = out["error"] as? String { return .no(error) }
                if let cover = Self.covered(out, env.fence) { return .no(cover) }
                if out["offscreen"] != nil { located.unclickable = "it is off the screen"; break }
                local = CGPoint(x: out["x"] as? Double ?? 0, y: out["y"] as? Double ?? 0)
                at = f.parent
            }
            located.point = local
        }
        return .one(located)
    }

    // MARK: - Acting

    /// What one action has: the person's own use of the page ends it.
    private struct Run {
        var env: AlborPageEnv
        var watch: AlborPersonWatch
        @MainActor var stopped: String? {
            if Task.isCancelled { return "Stopped." }
            if watch.acted { return "The person is using the page, so it stopped." }
            return env.stop()
        }
    }

    private func acting(_ env: AlborPageEnv, _ work: @escaping @MainActor (Run) async -> AlborActResult) async -> AlborActResult {
        await serially { [self] in
            guard let webView else { return AlborActResult(words: "No active tab", error: true) }
            let run = Run(env: env, watch: AlborPersonWatch(webView))
            (Self.pressing, watch) = (self, run.watch)
            defer { run.watch.stop(); (Self.pressing, watch) = (nil, nil) }
            if let why = run.stopped { return AlborActResult(words: why, error: true) }
            return await work(run)
        }
    }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    /// Until what the action set going has mostly landed: at most about two seconds, more only for a new page.
    private func settle() async {
        guard let webView else { return }
        func loaded() async {
            let end = ContinuousClock.now + .seconds(10)
            while webView.isLoading, ContinuousClock.now < end, !Task.isCancelled { await pause(100) }
        }
        await pause(120)
        let navigating = webView.isLoading
        await loaded()
        if await run("return { waited: await (async () => {" + AlborPageScript.quiet + "})() };", seconds: 2) == nil || navigating {
            await loaded()
            _ = await run("return { waited: await (async () => {" + AlborPageScript.quiet + "})() };", seconds: 2)
        }
    }

    /// The words an action answers with: what it did, and what changed.
    private func answer(_ done: String, since before: AlborSnapshot?, env: AlborPageEnv) async -> AlborActResult {
        await settle()
        guard let after = await look() else {
            return AlborActResult(words: done + " The page didn't answer afterwards; it may be showing a dialog the person has to answer.")
        }
        let title = AlborPageRules.clip(after.title, 80), address = AlborPageRules.clip(after.url, 200)
        guard let before, before.doc == after.doc else {
            return AlborActResult(words: done + " A new page loaded:\n" + env.fence("“\(title)” \(address)\n" + AlborPageRules.render(after.lines, budget: 8000)))
        }
        let moved = before.url == after.url ? "" : "The address is now \(address)\n"
        if let change = AlborPageRules.diff(before, after) {
            return AlborActResult(words: done + "\n" + (change == "Nothing on the page changed." && moved.isEmpty ? change : env.fence(moved + change)))
        }
        return AlborActResult(words: done + " Most of the page changed; it is now:\n" + env.fence(moved + AlborPageRules.render(after.lines, budget: 8000)))
    }

    private static func called(_ target: AlborPageTarget) -> String {
        let name = target.name.isEmpty ? String(target.label.prefix(60)) : target.name
        return name.isEmpty ? (target.canvas ? "the drawing" : "that spot") : "“\(name)”"
    }

    /// A drawn page or a document, with no control under the point, is pressed without asking.
    private static func free(_ located: Located, _ env: AlborPageEnv) -> Bool {
        !env.guarded && !located.target.control && (located.target.canvas || (located.byPoint && env.knownEditor))
    }

    private static let upload = "That is for uploading a file, which is the person's to do."

    /// The press: asked about, looked at again, then made. Returns what happened, nil words meaning it didn't.
    private func press(_ located: Located, double: Bool, run context: Run) async -> (done: String?, refused: String) {
        let target = located.target, env = context.env
        if target.file { return (nil, Self.upload) }
        if target.disabled { return (nil, "\(Self.called(target)) is disabled.") }
        var verdict = AlborVerdict()
        if !Self.free(located, env) { verdict = await env.approve(target) }
        if let refusal = verdict.refusal { return (nil, refusal) }
        @MainActor func not(_ why: String) -> (String?, String) { verdict.undo(); return (nil, why) }
        if let why = context.stopped { return not(why) }
        guard let webView else { return not("No active tab") }
        let changed = "The page changed before acting. Look at it again."
        let verb = double ? "Double-clicked" : "Clicked"

        let real = located.unclickable == nil && AlborPageMouse.reaches(webView)
        await env.cursor(located.point)
        if let why = context.stopped { return not(why) }
        let script = AlborPageScript.verify(payment: env.payment)
        let arguments: [String: Any] = ["token": located.token, "same": target.same, "arm": real ? "press" : "", "end": ""]
        guard let checked = await run(script, arguments, frame: located.frame), checked["ok"] != nil else { return not(changed) }

        guard real else {
            guard let made = await run(AlborPageScript.scriptClick, ["token": located.token], frame: located.frame) else {
                return ("Clicked \(Self.called(target)) in script.", "")
            }
            if made["file"] != nil { return not(Self.upload) }
            if made["ok"] == nil { return not(changed) }
            if double { _ = await run(AlborPageScript.scriptClick, ["token": located.token], frame: located.frame) }
            let why = located.unclickable ?? "the tab isn't the one showing in its window"
            return ("\(verb) \(Self.called(target)) in script, not with a real click: \(why).", "")
        }
        await AlborPageMouse.click(located.point, in: webView, double: double)
        let after = await run(AlborPageScript.disarm, [:], frame: located.frame, seconds: 3)
        func flag(_ key: String) -> Bool? { (after?[key] as? NSNumber)?.boolValue }
        if flag("blocked") == true { return not("The page changed under the press, so nothing was pressed. Look at it again.") }
        if flag("file") == true { return ("Clicked \(Self.called(target)). It asked for a file, which is the person's to choose.", "") }
        if flag("seen") == false { return ("Sent a click to \(Self.called(target)), but the page didn't report receiving it. Look before trying again.", "") }
        return ("\(verb) \(Self.called(target)).", "")
    }

    /// `expected`: the control's name as the caller read it; a ref that is something else is not pressed.
    func click(_ aim: AlborAim, double: Bool = false, expected: String? = nil, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            let before = await look()
            let located: Located
            switch await locate(aim, scroll: true, env: context.env) {
            case .no(let why): return AlborActResult(words: why, error: true)
            case .one(let one): located = one
            }
            if let expected, !expected.isEmpty, !located.target.label.localizedCaseInsensitiveContains(expected),
               !located.target.name.localizedCaseInsensitiveContains(expected) {
                return AlborActResult(words: "That is " + context.env.fence(Self.called(located.target)) + ", not “\(expected.prefix(80))”. Look again.", error: true)
            }
            let made = await press(located, double: double, run: context)
            guard let done = made.done else { return AlborActResult(words: made.refused, error: true) }
            return await answer(done, since: before, env: context.env)
        }
    }

    func hover(_ aim: AlborAim, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            let before = await look()
            let located: Located
            switch await locate(aim, scroll: true, env: context.env) {
            case .no(let why): return AlborActResult(words: why, error: true)
            case .one(let one): located = one
            }
            guard let webView else { return AlborActResult(words: "No active tab", error: true) }
            await context.env.cursor(located.point)
            if let why = context.stopped { return AlborActResult(words: why, error: true) }
            var real = false
            if located.unclickable == nil, AlborPageMouse.reaches(webView) {
                AlborPageMouse.move(to: located.point, in: webView)
                await AlborPageMouse.landed(webView)
                await pause(60)
                real = (await run(AlborPageScript.hovered, ["token": located.token], frame: located.frame)?["ok"] as? NSNumber)?.boolValue ?? false
            }
            if !real { _ = await run(AlborPageScript.scriptHover, ["token": located.token], frame: located.frame) }
            return await answer("Pointing at \(Self.called(located.target))." + (real ? "" : " (Made in script: the window gets no real pointer moves just now.)"),
                                since: before, env: context.env)
        }
    }

    func scroll(_ aim: AlborAim?, dy: Double, dx: Double = 0, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            let before = await look()
            var token = "", frame = 0
            if let aim {
                switch await locate(aim, scroll: true, env: context.env) {
                case .no(let why): return AlborActResult(words: why, error: true)
                case .one(let one): token = one.token; frame = one.frame
                }
            }
            if let why = context.stopped { return AlborActResult(words: why, error: true) }
            guard let out = await run(AlborPageScript.scroll, ["token": token, "dy": dy, "dx": dx], frame: frame) else {
                return AlborActResult(words: Self.silent, error: true)
            }
            func flag(_ key: String) -> Bool { (out[key] as? NSNumber)?.boolValue ?? false }
            var done = "Scrolled."
            if flag("wheel") {
                done = flag("taken") ? "Turned the wheel there in script; the page took it." : "Nothing moved: that is as far as it scrolls."
            } else if flag("end") {
                done = "Scrolled to the end."
            } else if flag("start") {
                done = "Scrolled to the top."
            }
            return await answer(done, since: before, env: context.env)
        }
    }

    func drag(_ from: AlborAim, to: AlborAim?, dx: Double = 0, dy: Double = 0, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            func fail(_ words: String) -> AlborActResult { AlborActResult(words: words, error: true) }
            guard let webView else { return fail("No active tab") }
            if context.env.guarded { return fail("Nothing is dragged on a page opened by Look It Up: leave that to the person.") }
            guard AlborPageMouse.reaches(webView) else { return fail("The tab isn't the one showing in its window, so nothing can be dragged. Switch to it first.") }
            let before = await look()
            let start: Located, end: Located
            switch await locate(from, scroll: true, env: context.env) {
            case .no(let why): return fail(why)
            case .one(let one): start = one
            }
            switch await locate(to ?? .css(CGPoint(x: start.point.x + dx, y: start.point.y + dy)), scroll: false, env: context.env) {
            case .no(let why): return fail("Where to let go: " + why)
            case .one(let one): end = one
            }
            guard start.unclickable == nil, end.unclickable == nil else { return fail("Both ends of a drag have to be on screen. Scroll first.") }
            var same = false
            if start.frame == end.frame {
                let answer = await run("const a = S.aims.get(token), b = S.aims.get(end); return { same: !!(a && b && a.owner === b.owner) };",
                                       ["token": start.token, "end": end.token], body: true, frame: start.frame)
                same = (answer?["same"] as? NSNumber)?.boolValue ?? false
            }
            // Down and up on one control is a click on it. Otherwise each end that has a name is asked about.
            var ends: [Located] = same ? (Self.free(start, context.env) ? [] : [start]) : [start, end].filter { $0.target.control && !$0.target.label.isEmpty }
            if ends.contains(where: { $0.target.file }) { return fail(Self.upload) }
            var verdicts: [AlborVerdict] = []
            @MainActor func not(_ why: String) -> AlborActResult { verdicts.forEach { $0.undo() }; return fail(why) }
            while !ends.isEmpty {
                let verdict = await context.env.approve(ends.removeFirst().target)
                if let refusal = verdict.refusal { return not(refusal) }
                verdicts.append(verdict)
            }
            if let why = context.stopped { return not(why) }
            await context.env.cursor(start.point)
            if let why = context.stopped { return not(why) }
            let script = AlborPageScript.verify(payment: context.env.payment)
            let changed = "The page changed before acting. Look at it again."
            guard await run(script, ["token": end.token, "same": end.target.same, "arm": false, "end": ""], frame: end.frame)?["ok"] != nil,
                  await run(script, ["token": start.token, "same": start.target.same, "arm": start.target.draggable ? false : "drag",
                                     "end": start.frame == end.frame ? end.token : ""], frame: start.frame)?["ok"] != nil else { return not(changed) }
            var scripted = start.target.draggable
            if !scripted {
                let stopped = await AlborPageMouse.drag(from: start.point, to: end.point, in: webView, stop: { context.stopped })
                let after = await run(AlborPageScript.disarm, [:], frame: start.frame, seconds: 3)
                func flag(_ key: String) -> Bool { (after?[key] as? NSNumber)?.boolValue ?? false }
                if let stopped { return fail(stopped) }
                if flag("blocked") { return not("The page changed under the pointer, so the drag wasn't finished. Look at it again.") }
                // The page made it draggable as the button went down.
                scripted = flag("dragged")
            }
            var how = ""
            if scripted {
                guard start.frame == end.frame else { return not("That drag crosses into another site's frame, which can't be done.") }
                let out = await run(AlborPageScript.dragAndDrop, ["token": start.token, "end": end.token], frame: start.frame)
                if out?["changed"] != nil { return not(changed) }
                how = (out?["dropped"] as? NSNumber)?.boolValue == true
                    ? " (Drag and drop made in script: a real one would take your pointer.)"
                    : " (Made in script; that place didn't accept the drop.)"
            }
            await context.env.cursor(end.point)
            return await answer("Dragged \(Self.called(start.target)) to \(Self.called(end.target))." + how, since: before, env: context.env)
        }
    }

    func type(_ aim: AlborAim, text: String, submit: Bool = false, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            func fail(_ words: String) -> AlborActResult { AlborActResult(words: words, error: true) }
            guard let webView else { return fail("No active tab") }
            let before = await look()
            let located: Located
            switch await locate(aim, scroll: true, env: context.env) {
            case .no(let why): return fail(why)
            case .one(let one): located = one
            }
            if located.target.secret { return fail("Left for the person: passwords and card numbers are filled by Albor, never by an assistant.") }
            if let why = context.env.mayFill(located.target.label) { return fail(why) }
            guard let focused = await run(AlborPageScript.focus, ["token": located.token], frame: located.frame) else { return fail(Self.silent) }
            if let error = focused["error"] as? String { return fail(error) }
            if focused["changed"] != nil { return fail("The page changed before acting. Look at it again.") }
            if context.env.knownEditor, (focused["editable"] as? NSNumber)?.boolValue == true {
                return fail("That is the document itself: use write for it.")
            }
            // Refused as in write: a share dialog, a password, code or card field.
            if let why = await AlborTyping.look(webView, filling: true).refusal { return fail(why) }
            let own = AlborPageScript.lib + "globalThis.__alborAim = (S.aims.get(token) || {}).el; try { return " + AlborTyping.lookScript
                + " } finally { globalThis.__alborAim = null }"
            guard let looked = await run(own, ["token": located.token], frame: located.frame) else { return fail(Self.silent) }
            if let secret = looked["secret"] as? String, !AlborTyping.mayFill(secret) { return fail("That is \(secret): nothing is typed there.") }
            let name = focused["name"] as? String ?? ""
            if focused["tag"] as? String == "SELECT" {
                var option = located.target
                option.label = text; option.name = text; option.amount = ""
                let verdict = await context.env.approve(option)
                if let refusal = verdict.refusal { return fail(refusal) }
            }
            await context.env.cursor(located.point)
            if let why = context.stopped { return fail(why) }
            guard await run(AlborPageScript.verify(payment: context.env.payment),
                            ["token": located.token, "same": located.target.same, "arm": false, "end": ""], frame: located.frame)?["ok"] != nil || located.unclickable != nil,
                  let filled = await run(AlborPageScript.fill, ["token": located.token, "text": text], frame: located.frame) else {
                return fail("The page changed before acting. Look at it again.")
            }
            if let error = filled["error"] as? String { return fail(error) }
            if filled["changed"] != nil { return fail("The page changed before acting. Look at it again.") }
            let done = "Filled: \(name.isEmpty ? "the field" : name)."
            guard submit else { return await answer(done, since: before, env: context.env) }
            let why = await pressReturn(located, name: name, run: context)
            let result = await answer(done + " " + (why ?? "Pressed Return."), since: before, env: context.env)
            return result
        }
    }

    /// Return in the field, asked about as what it would press; nil when it was pressed.
    private func pressReturn(_ located: Located, name: String, run context: Run) async -> String? {
        guard let webView else { return "Return wasn't pressed." }
        guard AlborPageMouse.reaches(webView) else { return "Return wasn't pressed: the tab isn't the one showing in its window." }
        let arguments: [String: Any] = ["token": located.token, "base": nextRef, "prefix": located.frame == 0 ? "" : "f\(located.frame)"]
        guard let would = await run(AlborPageScript.returnPresses, arguments, frame: located.frame), would["changed"] == nil else {
            return "Return wasn't pressed: the page changed."
        }
        nextRef = max(nextRef, would["n"] as? Int ?? 0)
        if let ref = would["ref"] as? String {
            // The form's own button is what Return presses.
            guard case .one(let button) = await locate(.ref(ref), scroll: false, env: context.env) else { return "Return wasn't pressed: its form's button couldn't be read." }
            let verdict = await context.env.approve(button.target)
            if let refusal = verdict.refusal { return "Return wasn't pressed. " + refusal }
            guard case .one(let now) = await locate(.ref(ref), scroll: false, env: context.env), now.target.same == button.target.same else {
                verdict.undo()
                return "Return wasn't pressed: the form's button changed."
            }
        } else if would["may"] != nil {
            guard await context.env.ask("Press Return in “\(name.isEmpty ? "a field" : String(name.prefix(60)))”", ["Return may send this"]) else {
                return "The person didn't allow Return, so it wasn't pressed."
            }
        }
        if let why = context.stopped { return why }
        guard await run(AlborPageScript.focus, ["token": located.token], frame: located.frame)?["ok"] != nil else { return "Return wasn't pressed: the page changed." }
        let report = await AlborTyping.type([AlborTypingRules.key("Return")!], into: webView, editor: false, stop: { context.stopped })
        return report.stopped.map { "Return wasn't pressed: " + $0 }
    }

    func choose(_ aim: AlborAim, value: String, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            func fail(_ words: String) -> AlborActResult { AlborActResult(words: words, error: true) }
            let changed = "The page changed before acting. Look at it again."
            let before = await look()
            let located: Located
            switch await locate(aim, scroll: true, env: context.env) {
            case .no(let why): return fail(why)
            case .one(let one): located = one
            }
            guard let found = await run(AlborPageScript.choose, ["token": located.token, "value": value, "set": false], frame: located.frame) else { return fail(Self.silent) }
            if let error = found["error"] as? String { return fail(context.env.fence(error)) }
            if found["changed"] != nil { return fail(changed) }
            if let option = found["option"] as? String {
                // Picking an option can do what a button does ("Delete account"): asked about by its words.
                var target = located.target
                target.label = option; target.name = option; target.amount = ""
                let verdict = await context.env.approve(target)
                if let refusal = verdict.refusal { return fail(refusal) }
                await context.env.cursor(located.point)
                if let why = context.stopped { verdict.undo(); return fail(why) }
                guard await run(AlborPageScript.verify(payment: context.env.payment),
                                ["token": located.token, "same": located.target.same, "arm": false, "end": ""], frame: located.frame)?["ok"] != nil || located.unclickable != nil,
                      await run(AlborPageScript.choose, ["token": located.token, "value": option, "set": true], frame: located.frame)?["option"] != nil else {
                    verdict.undo()
                    return fail(changed)
                }
                return await answer("Chose “\(AlborPageRules.clip(option, 60))”.", since: before, env: context.env)
            }
            // A menu or list of the page's own: open it, then press the option.
            let opened = await press(located, double: false, run: context)
            guard opened.done != nil else { return fail(opened.refused) }
            await settle()
            let arguments: [String: Any] = ["value": value, "base": nextRef, "prefix": located.frame == 0 ? "" : "f\(located.frame)"]
            guard let option = await run(AlborPageScript.findOption, arguments, frame: located.frame), let ref = option["ref"] as? String else {
                let result = await answer("Opened it, but no option “\(value.prefix(60))” shows.", since: before, env: context.env)
                return fail(result.words)
            }
            nextRef = max(nextRef, option["n"] as? Int ?? 0)
            let pick: Located
            switch await locate(.ref(ref), scroll: true, env: context.env) {
            case .no(let why): return fail("Opened it. " + why)
            case .one(let one): pick = one
            }
            let made = await press(pick, double: false, run: context)
            guard made.done != nil else { return fail("Opened it. " + made.refused) }
            return await answer("Chose \(Self.called(pick.target)).", since: before, env: context.env)
        }
    }

    func wait(text: String?, gone: String?, url: String?, seconds: Double, env: AlborPageEnv) async -> AlborActResult {
        await acting(env) { [self] context in
            guard let webView else { return AlborActResult(words: "No active tab", error: true) }
            let before = await look()
            let end = ContinuousClock.now + .seconds(min(max(seconds, 0.5), 20))
            var met = false
            while !met {
                if let why = context.stopped { return AlborActResult(words: why, error: true) }
                met = true
                if let url, !url.isEmpty { met = webView.url?.absoluteString.localizedCaseInsensitiveContains(url) ?? false }
                if met, let text, !text.isEmpty { met = (await run(AlborPageScript.has, ["needle": text], seconds: 2)?["found"] as? NSNumber)?.boolValue ?? false }
                if met, let gone, !gone.isEmpty { met = (await run(AlborPageScript.has, ["needle": gone], seconds: 2)?["found"] as? NSNumber)?.boolValue == false }
                // With nothing to wait for, until it has loaded.
                if met, (text ?? "").isEmpty, (gone ?? "").isEmpty, (url ?? "").isEmpty { met = !webView.isLoading }
                if met || ContinuousClock.now >= end { break }
                await pause(250)
            }
            return await answer(met ? "Ready." : "Still waiting: not there yet.", since: before, env: context.env)
        }
    }

    // MARK: - The screenshot

    /// The part of a whole-view picture that is the page's viewport: a picture starts at the viewport's top
    /// left, so what the window's bars cover is at its far edges, where nothing can be pressed.
    static func visible(_ picture: CGImage, of webView: WKWebView) -> (picture: CGImage, viewSize: CGSize) {
        let inset = AlborPageMouse.insets(webView), bounds = webView.bounds.size
        let size = CGSize(width: max(1, bounds.width - inset.left - inset.right), height: max(1, bounds.height - inset.top - inset.bottom))
        let crop = CGRect(x: 0, y: 0, width: (CGFloat(picture.width) * size.width / bounds.width).rounded(),
                          height: (CGFloat(picture.height) * size.height / bounds.height).rounded())
        guard let cut = picture.cropping(to: crop) else { return (picture, bounds) }
        return (cut, size)
    }

    /// What the picture just sent shows, so points in it can be read. `viewSize` is the part of the web view shown.
    func noteShot(width: Int, height: Int, viewSize: CGSize) async {
        guard let webView else { return }
        let at = await run(AlborPageScript.scrollAt)
        shot = AlborPageRules.Shot(width: Double(width), height: Double(height), viewWidth: viewSize.width, viewHeight: viewSize.height,
                                   scale: AlborPageMouse.scale(webView), url: webView.url?.absoluteString ?? "",
                                   scrollX: at?["x"] as? Double ?? 0, scrollY: at?["y"] as? Double ?? 0)
    }

    private func run(_ script: String, _ arguments: [String: Any], body: Bool, frame: Int) async -> [String: Any]? {
        await run(body ? AlborPageScript.lib + script : script, arguments, frame: frame)
    }
}
