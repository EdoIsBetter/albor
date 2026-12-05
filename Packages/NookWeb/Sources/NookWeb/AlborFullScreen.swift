// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFullScreen.swift
//  Albor
//
//  A page's full screen stays in Albor's window, as in Chrome and Dia (owner, 5 Dec 2026).
//  WebKit's element full screen always opens a window of its own in a new Space, and has no
//  in-window mode. So it is turned off (BrowserConfig) and this script answers the Fullscreen API
//  instead: the element is pinned over the whole page, the page gets its fullscreenchange events,
//  and the app fills the window with the web view and takes the window full screen.
//
//  The page-world script owns the API and the styling, in every frame; an iframe asks its parent
//  to fill the iframe element. A relay in Albor's own world tells the app, and lets an "enter"
//  through only with a user gesture, so a page can't take the screen on its own.
//

import WebKit

public final class AlborFullScreenBridge: NSObject, WKScriptMessageHandler {
    public static let shared = AlborFullScreenBridge()
    public static let world = WKContentWorld.world(name: "AlborFullScreen")
    static let handlerName = "alborFullScreen"

    /// A page asked to enter (true) or leave (false) full screen. Set by the app. On enter, `rect`
    /// is where the element sits in the page's viewport (CSS px) and its corner radius, so the
    /// app can grow it from there.
    @MainActor public var onRequest: ((WKWebView, Bool, FullScreenSpot?) -> Void)?

    public struct FullScreenSpot: Sendable {
        public let rect: CGRect
        public let cornerRadius: CGFloat
    }

    /// Run in the page's main frame to make it leave full screen (Esc, another tab, the window's
    /// own full screen ending).
    public static let exitScript = "window.__alborFS && window.__alborFS.exitAll()"
    /// Run in the page's main frame once the app is ready: the page fills the screen only then,
    /// so its relayout happens out of sight.
    public static let goScript = "window.__alborFS && window.__alborFS.go()"
    /// Where the element that last left full screen sits now: "x,y,w,h,radius" in CSS px, or "".
    public static let spotScript = "window.__alborFS ? window.__alborFS.spot() : ''"

    /// Adds the scripts and the handler to a tab's controller. Both begin with "// Nook", so a
    /// controller rebuilt from its own scripts keeps them (WKUserScript+NookOwned).
    @MainActor public static func install(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: handlerName, contentWorld: world)
        controller.add(shared, contentWorld: world, name: handlerName)
        controller.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        controller.addUserScript(WKUserScript(source: relayScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
    }

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let webView = message.webView else { return }
            let body = message.body as? [String: Any]
            switch (message.body as? String) ?? (body?["kind"] as? String) {
            case "enter":
                var spot: FullScreenSpot?
                if let r = body?["rect"] as? [Double], r.count == 5, r[2] > 1, r[3] > 1 {
                    spot = FullScreenSpot(rect: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]), cornerRadius: max(0, min(r[4], 60)))
                }
                onRequest?(webView, true, spot)
            case "exit": onRequest?(webView, false, nil)
            default: break
            }
        }
    }

    /// Albor's world: passes the page's requests on. An enter needs the user's gesture.
    static let relayScript = """
    // Nook (Albor) full screen relay: passes the page's requests to the app
    (function () {
      function post(kind) { try { webkit.messageHandlers.alborFullScreen.postMessage(kind); } catch (e) {} }
      document.addEventListener('albor-fullscreen-enter', function () {
        var root = document.documentElement, spot = root.getAttribute('data-albor-fs-spot');
        root.removeAttribute('data-albor-fs-spot');
        if (navigator.userActivation && !navigator.userActivation.isActive) return;
        var rect = (spot || '').split(',').map(Number);
        post(rect.length === 5 && rect.every(isFinite) ? { kind: 'enter', rect: rect } : 'enter');
      }, true);
      document.addEventListener('albor-fullscreen-exit', function () { post('exit'); }, true);
    })();
    """

    /// The page's world: the Fullscreen API, answered inside the window.
    static let pageScript = """
    // Nook (Albor) full screen in the window: the Fullscreen API, answered inside Albor
    (function () {
      if (window.__alborFS) return;
      var isTop = window === window.top;
      var current = null;     // this frame's full-screen element (or the iframe filled for a child)
      var last = null;        // the element that last left full screen, for the app to find again
      var childFrame = null;  // that iframe, when a child frame asked
      var saved = [];         // [node, its style attribute before]
      var pending = null;     // timer while the top frame waits for the app before filling the screen
      var leaving = null;     // timer while the top frame waits for the app before leaving
      var WAIT = 1500;        // ms to wait for the app before going ahead without it
      var FILL = [['position','fixed'],['inset','0'],['top','0'],['left','0'],['right','0'],['bottom','0'],
        ['width','100vw'],['height','100vh'],['max-width','none'],['max-height','none'],['min-width','0'],
        ['min-height','0'],['margin','0'],['padding','0'],['border','0'],['border-radius','0'],
        ['z-index','2147483647'],['transform','none'],['translate','none'],['scale','none'],['rotate','none'],
        ['box-sizing','border-box'],['background-color','#000']];
      // Ancestors must not trap a fixed child (transform, filter, contain) or sink it (z-index).
      var LIFT = [['transform','none'],['translate','none'],['scale','none'],['rotate','none'],['filter','none'],
        ['backdrop-filter','none'],['-webkit-backdrop-filter','none'],['perspective','none'],['contain','none'],
        ['will-change','auto'],['clip-path','none'],['z-index','2147483647']];

      function keep(node, props) {
        saved.push([node, node.getAttribute('style')]);
        props.forEach(function (p) { node.style.setProperty(p[0], p[1], 'important'); });
      }
      function up(node) {
        if (node.parentElement) return node.parentElement;
        var root = node.getRootNode && node.getRootNode();
        return root && root.host ? root.host : null;
      }
      function apply(target) {
        keep(target, FILL);
        if (target.tagName === 'VIDEO') keep(target, [['object-fit','contain']]);
        for (var n = up(target); n && n !== document.documentElement; n = up(n)) keep(n, LIFT);
        keep(document.documentElement, [['overflow','hidden']]);
        if (document.body) keep(document.body, [['overflow','hidden']]);
      }
      function restore() {
        for (var i = saved.length - 1; i >= 0; i--) {
          if (saved[i][1] === null) saved[i][0].removeAttribute('style');
          else saved[i][0].setAttribute('style', saved[i][1]);
        }
        saved = [];
      }
      function fire(node) {
        ['fullscreenchange', 'webkitfullscreenchange'].forEach(function (type) {
          var e = new Event(type, { bubbles: true, composed: true });
          if (node && node.isConnected) node.dispatchEvent(e); else document.dispatchEvent(e);
        });
      }
      function tell(kind) { document.dispatchEvent(new Event('albor-fullscreen-' + kind)); }

      // The top frame tells the app where the element sits, then fills the screen when the app
      // says go (or after WAIT). A child frame fills its own viewport when its parent says go.
      function enter(target, iframe) {
        if (current === target) return;
        var wasOn = !!current;
        if (current) leave(false, true);
        current = target;
        childFrame = iframe ? target : null;
        if (!isTop) { parent.postMessage({ __alborFS: 'enter' }, '*'); return; }
        if (wasOn) { go(); return; }
        var s = spotOf(target);
        document.documentElement.setAttribute('data-albor-fs-spot', [s.r.left, s.r.top, s.r.width, s.r.height, s.radius].join(','));
        tell('enter');
        pending = setTimeout(go, WAIT);
      }
      // What the person sees grow: the element, or, when it is the whole page or has no size
      // (YouTube asks for <html>), the largest visible video in it. The corners come from the
      // nearest rounded box around it.
      function spotOf(target) {
        var vw = innerWidth, vh = innerHeight, r = target.getBoundingClientRect(), el = target;
        if (r.width * r.height < 64 || r.width * r.height > 0.9 * vw * vh || target === document.documentElement || target === document.body) {
          var best = null, area = 0, videos = target.querySelectorAll('video');
          for (var i = 0; i < videos.length; i++) {
            var vr = videos[i].getBoundingClientRect();
            var w = Math.min(vr.right, vw) - Math.max(vr.left, 0), h = Math.min(vr.bottom, vh) - Math.max(vr.top, 0);
            if (w > 0 && h > 0 && w * h > area) { area = w * h; best = videos[i]; r = vr; }
          }
          if (best) el = best;
        }
        var radius = 0;
        for (var n = el, k = 0; n && n.nodeType === 1 && k < 8 && !radius; n = n.parentElement, k++)
          radius = parseFloat(getComputedStyle(n).borderTopLeftRadius) || 0;
        return { r: r, radius: radius };
      }
      // Where the element that left full screen sits now: "x,y,w,h,radius" in CSS px, or "".
      function spot() {
        if (!last || !last.isConnected) return '';
        var s = spotOf(last);
        return s.r.width > 0 && s.r.height > 0 ? [s.r.left, s.r.top, s.r.width, s.r.height, s.radius].join(',') : '';
      }
      function go() {
        if (pending) { clearTimeout(pending); pending = null; }
        if (!current || saved.length) return;
        apply(current);
        if (childFrame) { try { childFrame.contentWindow.postMessage({ __alborFS: 'go' }, '*'); } catch (e) {} }
        fire(current);
      }
      // A person's exit (Esc, the page's exit button) in the top frame: the app takes its picture
      // first and then calls exitAll. Without an answer the page leaves on its own after WAIT.
      function askToLeave() {
        if (!current) return;
        if (!isTop) { leave(true, false); return; }
        if (leaving) return;
        tell('exit');
        leaving = setTimeout(function () { leaving = null; leave(false, false); }, WAIT);
      }
      // telling: this frame started the exit, so the app hears it; switching: another element follows.
      function leave(telling, switching) {
        if (!current) return;
        var was = current, child = childFrame;
        current = null; childFrame = null;
        if (!switching) last = was;
        if (pending) { clearTimeout(pending); pending = null; }
        if (leaving) { clearTimeout(leaving); leaving = null; }
        restore();
        if (child) { try { child.contentWindow.postMessage({ __alborFS: 'exit' }, '*'); } catch (e) {} }
        if (!switching) {
          if (!isTop) parent.postMessage({ __alborFS: 'exit' }, '*');
          if (telling) tell('exit');
        }
        fire(was);
      }

      function request() {
        var target = this;
        return new Promise(function (resolve, reject) {
          if (!(target instanceof Element) || !target.isConnected) return reject(new TypeError('The element is not connected.'));
          if (!current && navigator.userActivation && !navigator.userActivation.isActive)
            return reject(new TypeError('Full screen needs a user gesture.'));
          enter(target, false);
          resolve();
        });
      }
      function exit() {
        var had = !!current;
        askToLeave();
        return had ? Promise.resolve() : Promise.reject(new TypeError('Not in full screen.'));
      }
      function quietly(fn) { return function () { var r = fn.call(this); if (r && r.catch) r.catch(function () {}); }; }

      window.addEventListener('message', function (e) {
        var d = e.data;
        if (!d || typeof d !== 'object' || !d.__alborFS || !e.source) return;
        if (d.__alborFS === 'enter') {
          var frames = document.querySelectorAll('iframe, frame');
          for (var i = 0; i < frames.length; i++) {
            var f = frames[i];
            if (f.contentWindow !== e.source) continue;
            var allowed = f.allowFullscreen || f.hasAttribute('allowfullscreen') || f.hasAttribute('webkitallowfullscreen')
              || /(^|[;\\s])fullscreen\\b/.test(f.getAttribute('allow') || '');
            if (allowed) enter(f, true);
            return;
          }
        } else if (d.__alborFS === 'go') {
          if (e.source === window.parent && !isTop) go();
        } else if (d.__alborFS === 'exit') {
          if (e.source === window.parent && !isTop) leave(false, false);
          else if (childFrame && childFrame.contentWindow === e.source) leave(false, false);
        }
      });
      // Esc leaves full screen, before the page's own handlers see it, as in every browser.
      window.addEventListener('keydown', function (e) {
        if (current && e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); askToLeave(); }
      }, true);

      function def(proto, name, desc) {
        try { desc.configurable = true; Object.defineProperty(proto, name, desc); } catch (e) {}
      }
      var D = Document.prototype, E = Element.prototype;
      var element = { get: function () { return this === document ? current : null; } };
      ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement'].forEach(function (n) { def(D, n, element); });
      ['fullscreen', 'webkitIsFullScreen'].forEach(function (n) { def(D, n, { get: function () { return !!current; } }); });
      ['fullscreenEnabled', 'webkitFullscreenEnabled'].forEach(function (n) { def(D, n, { get: function () { return true; } }); });
      def(D, 'exitFullscreen', { value: exit, writable: true });
      ['webkitExitFullscreen', 'webkitCancelFullScreen'].forEach(function (n) { def(D, n, { value: quietly(exit), writable: true }); });
      def(E, 'requestFullscreen', { value: request, writable: true });
      ['webkitRequestFullscreen', 'webkitRequestFullScreen'].forEach(function (n) { def(E, n, { value: quietly(request), writable: true }); });
      if (window.HTMLVideoElement) {
        var V = HTMLVideoElement.prototype;
        ['webkitEnterFullscreen', 'webkitEnterFullScreen'].forEach(function (n) { def(V, n, { value: quietly(request), writable: true }); });
        ['webkitExitFullscreen', 'webkitExitFullScreen'].forEach(function (n) { def(V, n, { value: quietly(exit), writable: true }); });
        def(V, 'webkitSupportsFullscreen', { get: function () { return true; } });
        def(V, 'webkitDisplayingFullscreen', { get: function () { return current === this; } });
      }
      // onfullscreenchange handlers, where WebKit doesn't expose them with its own full screen off.
      ['fullscreenchange', 'webkitfullscreenchange'].forEach(function (type) {
        var key = 'on' + type, handlers = new WeakMap();
        [D, E].forEach(function (proto) {
          if (key in proto) return;
          def(proto, key, {
            get: function () { return handlers.get(this) || null; },
            set: function (fn) {
              var old = handlers.get(this);
              if (old) this.removeEventListener(type, old);
              if (typeof fn === 'function') { handlers.set(this, fn); this.addEventListener(type, fn); }
              else handlers.delete(this);
            }
          });
        });
      });
      Object.defineProperty(window, '__alborFS', { value: Object.freeze({ exitAll: function () { leave(false, false); }, go: function () { go(); }, spot: spot }) });
    })();
    """
}
