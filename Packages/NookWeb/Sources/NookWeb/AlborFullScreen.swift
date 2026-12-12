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

    /// A page asked to enter (true) or leave (false) full screen. Set by the app.
    @MainActor public var onRequest: ((WKWebView, Bool) -> Void)?

    /// Run in the page's main frame to make it leave full screen (Esc, another tab, the window's
    /// own full screen ending).
    public static let exitScript = "window.__alborFS && window.__alborFS.exitAll()"

    /// Adds the scripts and the handler to a tab's controller. Both begin with "// Nook", so a
    /// controller rebuilt from its own scripts keeps them (WKUserScript+NookOwned).
    /// Albor (12 Dec 2026): installed per page view (PageSession.configure), once each.
    @MainActor public static func install(on webView: WKWebView) {
        shared.views.add(webView)
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: handlerName, contentWorld: world)
        controller.add(shared, contentWorld: world, name: handlerName)
        if !controller.userScripts.contains(where: { $0.source == pageScript }) {
            controller.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
            controller.addUserScript(WKUserScript(source: relayScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        }
    }

    /// Every configured page view, so New Tab / ⌘T can find one in full screen.
    private let views = NSHashTable<WKWebView>.weakObjects()

    /// Makes every page leave its full screen in the window (New Tab / ⌘T).
    @MainActor public static func leaveAll() {
        for webView in shared.views.allObjects { webView.evaluateJavaScript(exitScript) }
    }

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let kind = message.body as? String, let webView = message.webView else { return }
            switch kind {
            case "enter": onRequest?(webView, true)
            case "exit": onRequest?(webView, false)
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
        if (navigator.userActivation && !navigator.userActivation.isActive) return;
        post('enter');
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
      var childFrame = null;  // that iframe, when a child frame asked
      var saved = [];         // [node, its style attribute before]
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

      function enter(target, iframe) {
        if (current === target) return;
        if (current) leave(false, true);
        current = target;
        childFrame = iframe ? target : null;
        apply(target);
        if (!isTop) parent.postMessage({ __alborFS: 'enter' }, '*');
        fire(target);
      }
      // telling: this frame started the exit, so the app hears it; switching: another element follows.
      function leave(telling, switching) {
        if (!current) return;
        var was = current, child = childFrame;
        current = null; childFrame = null;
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
          var wasOn = !!current;
          enter(target, false);
          if (!wasOn) tell('enter');
          resolve();
        });
      }
      function exit() {
        var had = !!current;
        leave(true, false);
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
        } else if (d.__alborFS === 'exit') {
          if (e.source === window.parent && !isTop) leave(false, false);
          else if (childFrame && childFrame.contentWindow === e.source) leave(false, false);
        }
      });
      // Esc leaves full screen, before the page's own handlers see it, as in every browser.
      window.addEventListener('keydown', function (e) {
        if (current && e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); leave(true, false); }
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
      Object.defineProperty(window, '__alborFS', { value: Object.freeze({ exitAll: function () { leave(false, false); } }) });
    })();
    """
}
