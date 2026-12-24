// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageScripts.swift
//  Albor
//
//  Small page scripts behind Albor's settings (Search benchmark quick wins). Added to each new
//  tab's controller, so a change applies to pages opened (or reloaded) after it.
//

import WebKit
import NookSettings

enum AlborPageScripts {
    static func scripts() -> [WKUserScript] {
        var out: [WKUserScript] = []
        #if os(macOS)
        out.append(WKUserScript(source: pickerRecovery, injectionTime: .atDocumentEnd,
                                forMainFrameOnly: false, in: .defaultClient))
        #endif
        if AlborPrefs.backspaceGoesBack {
            out.append(WKUserScript(source: backspace, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if AlborPrefs.videoKeys {
            out.append(WKUserScript(source: videoKeys, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if UserDefaults.standard.bool(forKey: AlborPrefs.Key.fadeScrollBars) {
            out.append(WKUserScript(source: fadeScrollBars, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        return out
    }

    #if os(macOS)
    private static let pickerRecovery = """
    // Nook (Albor) Google Drive picker and file preview storage access
    (() => {
      // Any embedded Docs or Drive frame: previews show the same interstitial as the picker.
      // The selectors below only match that interstitial.
      if (window === window.top ||
          !['https://docs.google.com', 'https://drive.google.com'].includes(location.origin)) return;

      // Google's cookie interstitial is already in the document at document end.
      const root = document.querySelector('.document-root');
      const errorHelp = root?.querySelector('.error a[href="https://support.google.com/drive?p=enable_storage_access"]');
      const allow = root?.querySelector('.request-storage-access .accept-button');
      if (!errorHelp || !allow) return;

      // The frame is transparent, so give the message its own light background.
      root.style.backgroundColor = '#fff';
      root.style.color = '#202124';
      root.style.colorScheme = 'only light';

      // WebKit can reject Google's permission preflight before Google shows its button.
      // Keep the real button and click handler: WebKit decides the request on a user gesture,
      // and Google handles the grant, including its POST-based picker reload.
      const originalParent = allow.parentNode;
      function placeButton() {
        const parent = root.classList.contains('show-error') ? errorHelp.parentNode : originalParent;
        if (allow.parentNode !== parent) parent.appendChild(allow);
      }
      if (typeof document.requestStorageAccess === 'function') {
        placeButton();
        new MutationObserver(placeButton).observe(root, {attributes:true, attributeFilter:['class']});
      }
    })();
    """
    #endif

    /// Settings › Browsing: ⌫ goes back a page and ⇧⌫ forward, unless typing.
    private static let backspace = """
    // Nook (Albor) backspace-back: the "// Nook" prefix marks it as ours, so tabs keep it
    (function () {
      function editable(n) {
        return n && (n.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(n.tagName));
      }
      addEventListener('keydown', function (e) {
        if (e.key !== 'Backspace' || e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return;
        if (editable(e.target) || editable(document.activeElement)) return;
        e.preventDefault();
        if (e.shiftKey) history.forward(); else history.back();
      });
    })();
    """

    /// Settings › Browsing: after a click on a video (or while one is playing alone), Space plays
    /// or pauses it and ← → skip five seconds, as in Chrome. Pages with their own keys win: it
    /// steps aside when the page already handled the key.
    private static let videoKeys = """
    // Nook (Albor) video-keys
    (function () {
      var last = null;
      function editable(n) {
        return n && (n.isContentEditable || /^(INPUT|TEXTAREA|SELECT|BUTTON)$/.test(n.tagName));
      }
      addEventListener('pointerdown', function (e) {
        var v = e.target && e.target.closest ? e.target.closest('video') : null;
        last = v || null;
      }, true);
      function target() {
        if (last && last.isConnected) return last;
        var playing = Array.prototype.filter.call(document.querySelectorAll('video'), function (v) { return !v.paused; });
        return playing.length === 1 ? playing[0] : null;
      }
      addEventListener('keydown', function (e) {
        if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey) return;
        if (editable(e.target) || editable(document.activeElement)) return;
        var v = target(); if (!v) return;
        if (e.key === ' ') { e.preventDefault(); if (v.paused) v.play(); else v.pause(); }
        else if (e.key === 'ArrowRight') { e.preventDefault(); v.currentTime = Math.min(v.duration || 1e9, v.currentTime + 5); }
        else if (e.key === 'ArrowLeft') { e.preventDefault(); v.currentTime = Math.max(0, v.currentTime - 5); }
      });
    })();
    """

    /// Settings › Appearance: in dark mode, a page with no dark look of its own is inverted, its
    /// pictures and videos turned back, so it reads light on dark.
    /// Settings › Appearance › Fade scroll bars: thin bars over the page that show only while it
    /// scrolls (and under the pointer at the edge), even with a mouse.
    private static let fadeScrollBars = """
    // Nook (Albor) fade-scroll-bars
    (function () {
      var css = '::-webkit-scrollbar{width:8px;height:8px;background:transparent}' +
        '::-webkit-scrollbar-track{background:transparent}' +
        '::-webkit-scrollbar-thumb{background:transparent;border-radius:8px;border:2px solid transparent;background-clip:padding-box}' +
        'html.albor-scrolling ::-webkit-scrollbar-thumb,::-webkit-scrollbar-thumb:hover{background-color:rgba(128,128,128,.55)}' +
        '::-webkit-scrollbar-corner{background:transparent}';
      var style = document.createElement('style');
      style.id = 'albor-fade-scrollbars';
      style.textContent = css;
      (document.head || document.documentElement).appendChild(style);
      var timer;
      window.addEventListener('scroll', function () {
        document.documentElement.classList.add('albor-scrolling');
        clearTimeout(timer);
        timer = setTimeout(function () { document.documentElement.classList.remove('albor-scrolling'); }, 900);
      }, { capture: true, passive: true });
    })();
    """
}
