// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageScript.swift
//  Albor
//
//  What runs in the page for the page tools, in a script world of its own: the page's scripts share the
//  DOM with it but not its variables, so a page can neither read which element is e12 nor put something
//  else under that name. The map (roles, names, state, refs that stay with their elements, frames), the
//  point to press with its cover check, the mirrored hover and the quiet wait are Yab's AgentPage
//  (Apache-2.0: snapshot, act, frameBox, quiet). Added for Albor: the control really under a point and
//  its words, taken as BrowserToolExecutor takes them; a guard on the press itself; drag and drop.
//

import Foundation

enum AlborPageScript {

    // MARK: - Shared helpers

    static let lib = #"""
    const S = (globalThis.__albor ||= { n: 0, ids: new WeakMap(), refs: new Map(), fids: new WeakMap(), frames: new Map(), fk: 0,
        aims: new Map(), doc: Math.random().toString(36).slice(2) });
    const clean = (s, n) => { s = String(s || '').replace(/\s+/g, ' ').trim(); return s.length > n ? s.slice(0, n - 1) + '…' : s; };
    // Up through slots and shadow hosts.
    const up = n => n.assignedSlot || n.parentElement || (n.getRootNode && n.getRootNode().host) || null;
    const closest = (el, sel) => { for (let n = el; n; n = up(n)) if (n.matches && n.matches(sel)) return n; return null; };
    const within = (h, el) => {
        for (let n = h; n; n = up(n)) if (n === el) return true;
        // A label over its own input, the way custom checkboxes are drawn.
        const l = h && closest(h, 'label');
        return !!(l && (l.control === el || l === el));
    };
    const deepHit = (doc, x, y) => {
        let h = doc.elementFromPoint(x, y);
        while (h && h.shadowRoot) { const inner = h.shadowRoot.elementFromPoint(x, y); if (!inner || inner === h) break; h = inner; }
        return h;
    };
    const textOf = el => {
        let t = el.textContent || '';
        if (t.trim()) return t;
        for (const slot of el.querySelectorAll ? el.querySelectorAll('slot') : []) for (const n of slot.assignedNodes({ flatten: true })) t += ' ' + (n.textContent || '');
        if (!t.trim() && el.shadowRoot) t = [...el.shadowRoot.children].filter(c => c.tagName !== 'STYLE').map(c => c.textContent).join(' ');
        return t;
    };
    const ownText = el => [...el.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join(' ').replace(/\s+/g, ' ').trim();
    // Controls by what they are; a click on one of these presses it.
    const CONTROL = 'a[href], button, input, select, textarea, summary, label, [onclick], [role=button], [role=link], [role=menuitem], [role=menuitemcheckbox], [role=menuitemradio], [role=option], [role=tab], [role=checkbox], [role=radio], [role=switch], [role=treeitem], [role=combobox], [role=slider]';
    const controlOf = el => {
        const known = closest(el, CONTROL);
        if (known) return known;
        if (el.tagName === 'CANVAS') return null;
        // By how it behaves: something that asks to be pressed, and isn't a whole page's worth of box.
        for (let n = el; n && n.nodeType === 1 && n !== n.ownerDocument.body && n !== n.ownerDocument.documentElement; n = up(n)) {
            const box = n.getBoundingClientRect();
            if (box.width * box.height > innerWidth * innerHeight * 0.25) break;
            const tab = n.getAttribute('tabindex');
            if (tab !== null && +tab >= 0) return n;
            const cursor = n.ownerDocument.defaultView.getComputedStyle(n).cursor;
            if (cursor === 'pointer') return n;
        }
        return null;
    };
    // Everything the control could be called by, as BrowserToolExecutor names one for the risk question.
    const words = (owner, el) => [owner, el].flatMap(part => [part.getAttribute('aria-label'), textOf(part), part.value, part.getAttribute('title')])
        .filter(part => typeof part === 'string' && part.trim()).join(' ').replace(/\s+/g, ' ').trim().slice(0, 600);
    const shortName = el => clean(el.getAttribute('aria-label') || (el.labels && el.labels[0] && el.labels[0].innerText)
        || (el.tagName === 'INPUT' && ['button', 'submit', 'reset'].includes(el.type) ? el.value : '')
        || (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA' || el.tagName === 'SELECT' ? el.getAttribute('placeholder') || el.name : textOf(el))
        || el.getAttribute('title') || el.getAttribute('alt') || el.getAttribute('name'), 60);
    const refFor = (el, prefix) => {
        let id = S.ids.get(el);
        if (!id || S.refs.get(id) !== el) { id = prefix + 'e' + (++S.n); S.ids.set(el, id); }
        S.refs.set(id, el);
        return id;
    };
    // A number for a frame element, the same every time it is met.
    const frameKey = el => {
        let k = S.fids.get(el);
        if (!k) { k = ++S.fk; S.fids.set(el, k); }
        S.frames.set(k, el);
        return k;
    };
    // Where a frame element's own content begins.
    const inside = f => {
        const r = f.getBoundingClientRect(), s = f.ownerDocument.defaultView.getComputedStyle(f);
        return { x: r.left + f.clientLeft + (parseFloat(s.paddingLeft) || 0), y: r.top + f.clientTop + (parseFloat(s.paddingTop) || 0) };
    };
    """#

    // MARK: - The map (Yab AgentPage.snapshot)

    /// Arguments: prefix, base (refs already used). Returns lines, frames of other sites, words and names.
    static let map = lib + #"""
    S.n = Math.max(S.n, base);
    for (const [k, el] of S.refs) if (!el.isConnected) S.refs.delete(k);
    const P = prefix;
    const lines = [], names = {}, frames = [];
    let cut = false;
    const TAGS = { A: 'link', BUTTON: 'button', SELECT: 'combobox', TEXTAREA: 'textbox', H1: 'heading', H2: 'heading', H3: 'heading',
        H4: 'heading', H5: 'heading', H6: 'heading', DIALOG: 'dialog', SUMMARY: 'button', CANVAS: 'canvas' };
    const INPUTS = { checkbox: 'checkbox', radio: 'radio', button: 'button', submit: 'button', reset: 'button', image: 'button',
        range: 'slider', number: 'spinbutton', search: 'searchbox', file: 'button' };
    const ACTING = new Set(['button', 'link', 'checkbox', 'radio', 'tab', 'menuitem', 'menuitemcheckbox', 'menuitemradio', 'option',
        'switch', 'combobox', 'textbox', 'searchbox', 'slider', 'spinbutton', 'treeitem']);
    // What opens on hover: the element a pointer has to rest on, from the style sheets' :hover rules.
    const HOVER = new Set();
    try {
        const sels = [];
        const take = rules => { for (const r of rules) { if (sels.length > 300) return; if (r.cssRules && !r.selectorText) take(r.cssRules); else if (r.selectorText && r.selectorText.includes(':hover')) sels.push(r.selectorText); } };
        for (const sh of document.styleSheets) { try { take(sh.cssRules); } catch (e) {} }
        for (const sel of sels) for (const part of sel.split(',')) {
            const at = part.indexOf(':hover');
            if (at < 0) continue;
            const rest = part.slice(at + 6).trim();
            if (!rest || /^[:\[]/.test(rest)) continue;
            const before = part.slice(0, at).trim();
            if (before) try { for (const el of document.querySelectorAll(before)) HOVER.add(el); } catch (e) {}
        }
    } catch (e) {}
    const role = el => {
        const given = el.getAttribute('role');
        if (given) return given.split(' ')[0];
        if (el.tagName === 'INPUT') return INPUTS[(el.type || 'text').toLowerCase()] || 'textbox';
        if (el.tagName === 'A') return el.hasAttribute('href') ? 'link' : null;
        if (el.isContentEditable && (el.parentElement ? !el.parentElement.isContentEditable : true)) return 'textbox';
        return TAGS[el.tagName] || null;
    };
    const name = (el, r, acting) => {
        const label = el.getAttribute('aria-label');
        if (label) return clean(label, 80);
        const by = el.getAttribute('aria-labelledby');
        if (by) {
            const t = by.split(' ').map(id => el.ownerDocument.getElementById(id)).filter(Boolean).map(e => e.innerText || e.textContent).join(' ');
            if (t.trim()) return clean(t, 80);
        }
        if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA' || el.tagName === 'SELECT') {
            if (el.labels && el.labels[0]) return clean(el.labels[0].innerText, 80);
            if (['button', 'submit', 'reset'].includes(el.type)) return clean(el.value, 80);
            return clean(el.placeholder || el.title || el.name, 80);
        }
        // A box that holds other things to act on is named by its own words, not theirs.
        if (!ACTING.has(r) && el.querySelector('a[href],button,[role=button],[role=menuitem],input')) {
            return clean(ownText(el) || el.getAttribute('title'), 80);
        }
        const t = clean(el.innerText || textOf(el), 80);
        if (t) return t;
        const img = el.querySelector('img[alt]:not([alt=""]),[aria-label],svg title');
        if (img) return clean(img.getAttribute('alt') || img.getAttribute('aria-label') || img.textContent, 80);
        return clean(el.getAttribute('title') || el.getAttribute('alt'), 80);
    };
    const shown = el => {
        if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return false;
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0;
    };
    const scrolls = el => {
        if (el === el.ownerDocument.body || el === el.ownerDocument.documentElement) return false;
        if (el.scrollHeight <= el.clientHeight + 20 || el.clientHeight < 40) return false;
        return /(auto|scroll)/.test(getComputedStyle(el).overflowY);
    };
    const acts = (el, r) => {
        if (r && ACTING.has(r)) return true;
        if (r === 'canvas') return true;
        if (el.tagName === 'SUMMARY' || el.hasAttribute('onclick') || el.getAttribute('draggable') === 'true' || HOVER.has(el)) return true;
        const tab = el.getAttribute('tabindex');
        if (tab !== null && +tab >= 0 && el.childElementCount < 6) return true;
        if (['DIV', 'SPAN', 'LI', 'TD', 'IMG', 'SVG'].includes(el.tagName.toUpperCase())) {
            const c = getComputedStyle(el).cursor;
            if ((c === 'pointer' || c === 'grab' || c === 'move') && (!el.parentElement || getComputedStyle(el.parentElement).cursor !== c)) return true;
        }
        return false;
    };
    const secretBox = el => {
        const said = [el.getAttribute('autocomplete'), el.name, el.id, el.getAttribute('placeholder'), el.getAttribute('aria-label'),
            el.labels ? [...el.labels].map(l => l.innerText || '').join(' ') : ''].join(' ').toLowerCase();
        return el.type === 'password' || /password|one-time-code|\bcc-|card.?(num|no\b)|cardnumber|\bcvv\b|\bcvc\b|\bcsc\b|security.?code|one.?time|verification.?code|\botp\b|passcode|\biban\b/.test(said);
    };
    const state = (el, r) => {
        const out = [];
        if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') {
            if (el.type === 'checkbox' || el.type === 'radio') { if (el.checked) out.push('checked'); }
            else if (secretBox(el)) out.push('secret', el.value ? 'filled' : 'empty');
            else if (el.type === 'file') out.push('file (uploading is the person\'s)');
            else if (!['button', 'submit', 'reset', 'image'].includes(el.type)) out.push('value="' + clean(el.value, 60) + '"');
        }
        if (el.tagName === 'SELECT') out.push('value="' + clean(el.selectedOptions[0] ? el.selectedOptions[0].text : '', 50) + '"',
            'options="' + clean([...el.options].map(o => o.text.trim()).join(' | '), 160) + '"');
        if (el.isContentEditable && r === 'textbox') out.push('value="' + clean(el.innerText, 60) + '"');
        for (const a of ['aria-checked', 'aria-selected', 'aria-expanded', 'aria-pressed']) if (el.getAttribute(a) === 'true') out.push(a.slice(5));
        if (el.getAttribute('aria-invalid') === 'true') out.push('invalid');
        if (el.disabled || el.getAttribute('aria-disabled') === 'true') out.push('disabled');
        if (el === el.ownerDocument.activeElement) out.push('focused');
        if (r === 'canvas') out.push('drawn (' + Math.round(el.getBoundingClientRect().width) + '×' + Math.round(el.getBoundingClientRect().height) + '; use screenshot and x,y)');
        if (HOVER.has(el)) out.push('opens-on-hover');
        if (el.getAttribute('draggable') === 'true' || (r !== 'canvas' && getComputedStyle(el).cursor === 'grab')) out.push('draggable');
        return out;
    };
    const onScreen = el => {
        const r = el.getBoundingClientRect(), w = el.ownerDocument.defaultView;
        if (!(r.bottom > 0 && r.right > 0 && r.top < w.innerHeight && r.left < w.innerWidth)) return false;
        return w.frameElement ? onScreen(w.frameElement) : true;
    };
    const emit = (depth, text, el) => {
        if (lines.length >= 6000) { cut = true; return; }
        lines.push({ t: '  '.repeat(Math.min(depth, 6)) + text, v: onScreen(el) });
    };
    const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'PATH', 'META', 'LINK', 'HEAD']);
    const walk = (node, depth) => {
        if (cut || node.nodeType !== 1 || SKIP.has(node.tagName.toUpperCase())) return;
        const el = node;
        if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })
            && el.tagName !== 'DETAILS' && getComputedStyle(el).display !== 'contents') return;
        const sized = shown(el);
        const r = role(el);
        const acting = sized && acts(el, r);
        const scroller = sized && !acting && scrolls(el);
        const status = r === 'alert' || r === 'status' || (el.hasAttribute('aria-live') && el.getAttribute('aria-live') !== 'off');
        let next = depth;
        if (sized && (acting || r === 'heading' || scroller || r === 'dialog' || r === 'alertdialog')) {
            let line = '';
            const ref = acting || scroller ? refFor(el, P) : '';
            if (ref) line = ref + ' ';
            line += r || (scroller ? 'scrollable' : 'clickable');
            const n = scroller ? clean(el.getAttribute('aria-label') || el.getAttribute('title'), 60) : name(el, r, acting);
            if (n) line += ' "' + n.replace(/"/g, "'") + '"';
            if (ref) names[ref] = n;
            const st = state(el, r); if (scroller) st.push('scrolls'); if (st.length) line += ' ' + st.join(' ');
            emit(depth, line, el);
            next = depth + 1;
            // Buttons and links are named by their text: don't say what is inside them twice.
            if (acting && r !== 'combobox' && el.tagName !== 'SELECT' && !el.querySelector('input,textarea,select,button,a[href],[role=button],[contenteditable],iframe')) return;
        } else if (status && sized) {
            // What a page says back ("Saved", "Card declined") is what an action is checked by.
            const t = clean(el.innerText, 160);
            if (t) emit(depth, (r || 'status') + ' "' + t.replace(/"/g, "'") + '"', el);
            return;
        }
        if (el.tagName === 'SELECT') return;
        if (el.tagName === 'IFRAME' || el.tagName === 'FRAME') {
            let doc = null; try { doc = el.contentDocument; } catch (e) {}
            if (doc && doc.body) walk(doc.body, next);
            else if (sized) {
                frames.push({ k: frameKey(el), src: el.src || '', w: el.clientWidth, h: el.clientHeight, at: lines.length, depth: Math.min(next, 6), v: onScreen(el) });
            }
            return;
        }
        if (el.shadowRoot) for (const c of el.shadowRoot.children) walk(c, next);
        for (const c of el.children) walk(c, next);
    };
    if (document.body) walk(document.body, 0);
    const said = [];
    const seen = new Set();
    for (const l of ((document.body && document.body.innerText) || '').split('\n')) {
        const t = clean(l, 160);
        if (t && !seen.has(t)) { seen.add(t); said.push(t); if (said.length >= 800) break; }
    }
    return { lines, frames, names, said, cut, n: S.n, doc: S.doc, url: location.href, title: document.title };
    """#

    // MARK: - Finding what to press

    /// Arguments: mode ('ref', 'selector', 'text', 'field', 'point'), key, x, y, scroll, token, base, prefix.
    /// `payment` is BrowserToolExecutor's script that reads what a button would pay.
    static func locate(payment: String) -> String { lib + payment + "\n" + #"""
    S.n = Math.max(S.n, base);
    let el = null;
    const seen = e => e.getClientRects().length > 0 || e.style.display === 'contents';
    if (mode === 'ref') {
        el = S.refs.get(key);
        if (!el || !el.isConnected) return { error: 'stale ref ' + key + ': the page has changed. Take page_elements again.' };
    } else if (mode === 'selector') {
        try { el = document.querySelector(key); } catch (e) { return { error: 'That is not a CSS selector: ' + key }; }
        if (!el) return { error: 'Element not found: ' + key };
    } else if (mode === 'text') {
        const query = key.toLowerCase();
        let best = Infinity;
        for (const c of document.querySelectorAll('a, button, input[type="submit"], input[type="button"], [role="button"], [onclick], [tabindex]')) {
            if (!seen(c)) continue;
            const label = (c.textContent || c.value || c.getAttribute('aria-label') || c.getAttribute('title') || '').trim();
            const lower = label.toLowerCase();
            if (lower === query) { el = c; break; }
            if (lower.includes(query) && label.length < best) { el = c; best = label.length; }
        }
        if (!el) return { error: 'No clickable element found matching: ' + key };
    } else if (mode === 'field') {
        const query = key.toLowerCase();
        let best = Infinity;
        const areas = editor ? '' : ', [contenteditable=""], [contenteditable="true"], [contenteditable="plaintext-only"]';
        for (const f of document.querySelectorAll('input, textarea, select' + areas)) {
            if (['hidden', 'submit', 'button', 'reset', 'image', 'checkbox', 'radio', 'file'].includes(f.type)) continue;
            if (f.disabled || f.readOnly || f.getClientRects().length === 0) continue;
            const n = [f.getAttribute('aria-label'), f.labels && f.labels[0] && f.labels[0].innerText, f.getAttribute('placeholder'), f.getAttribute('name'),
                ...(f.isContentEditable ? [f.getAttribute('aria-placeholder'), f.getAttribute('data-placeholder'),
                    (document.getElementById(f.getAttribute('aria-labelledby') || '') || {}).textContent] : [])]
                .filter(p => typeof p === 'string' && p.trim()).join(' ').replace(/\s+/g, ' ').trim().slice(0, 300);
            if (n.toLowerCase().includes(query) && n.length < best) { el = f; best = n.length; }
        }
        if (!el) return { error: 'No field found matching: ' + key };
    }

    let doc = document, hit = null, px = x, py = y, ox = 0, oy = 0;
    const describeCover = h => {
        // What is in the way: the dialog or banner it belongs to, with its buttons, or the thing itself.
        let over = null;
        for (let n = h; n && n !== h.ownerDocument.body; n = up(n)) {
            if (el && n.contains(el)) break;
            const r = n.getAttribute && n.getAttribute('role');
            const pos = n.ownerDocument.defaultView.getComputedStyle(n).position;
            if (n.tagName === 'DIALOG' || r === 'dialog' || r === 'alertdialog' || (n.getAttribute && n.getAttribute('aria-modal') === 'true') || pos === 'fixed' || pos === 'sticky') { over = n; break; }
        }
        const what = over || h;
        const title = clean(what.getAttribute('aria-label') || (what.querySelector('h1,h2,h3,[role=heading]') || what).innerText || what.tagName.toLowerCase(), 70);
        const buttons = over ? [...over.querySelectorAll('button,[role=button],a[href],input[type=submit],input[type=button]')].filter(b => b.getBoundingClientRect().width > 0).slice(0, 6) : [];
        return { covered: title, buttons: buttons.map(b => refFor(b, prefix) + ' "' + clean(b.getAttribute('aria-label') || b.innerText || b.value, 40) + '"'), n: S.n };
    };

    if (mode === 'point') {
        // Down through this site's frames to what is under the point.
        for (let hop = 0; hop < 8; hop++) {
            hit = deepHit(doc, px, py);
            if (!hit) return { error: 'There is nothing at that point of the page.' };
            if (hit.tagName !== 'IFRAME' && hit.tagName !== 'FRAME') break;
            const at = inside(hit);
            let inner = null; try { inner = hit.contentDocument; } catch (e) {}
            if (!inner) {
                return { child: { k: frameKey(hit), src: hit.src || '', w: hit.clientWidth, h: hit.clientHeight, x: px - at.x, y: py - at.y, ox: ox + at.x, oy: oy + at.y } };
            }
            doc = inner; px -= at.x; py -= at.y; ox += at.x; oy += at.y;
        }
        el = controlOf(hit) || hit;
    } else {
        if (scroll) el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
        doc = el.ownerDocument;
        const view = doc.defaultView;
        const mid = r => ({ x: r.left + r.width / 2, y: r.top + r.height / 2 });
        const box = el.getBoundingClientRect();
        let p = mid(box);
        hit = deepHit(doc, p.x, p.y);
        // A link over two lines has nothing of itself at its box's middle: the middle of a line of it, then.
        if (!(hit && within(hit, el))) for (const q of [...el.getClientRects()].slice(0, 4)) {
            const c = mid(q), h = deepHit(doc, c.x, c.y);
            if (h && within(h, el)) { p = c; hit = h; break; }
        }
        if (box.width < 1 || box.height < 1) { hit = el; S.aims.set(token, { el, hit, x: 0, y: 0 }); return Object.assign({ unclickable: 'it has no size on the page' }, target(el, el)); }
        if (p.x < 0 || p.y < 0 || p.x >= view.innerWidth || p.y >= view.innerHeight) {
            S.aims.set(token, { el, hit: el, x: 0, y: 0 });
            return Object.assign({ unclickable: 'it is off the screen' }, target(el, el));
        }
        if (!hit) return { error: 'There is nothing where that element should be.' };
        if (!within(hit, el)) {
            if (getComputedStyle(el).pointerEvents === 'none') return { error: 'That takes no clicks (pointer-events: none).' };
            return describeCover(hit);
        }
        px = p.x; py = p.y;
        // Up through this site's frames: something over the frame covers what is in it.
        for (let w = view; w.frameElement; w = w.parent) {
            const at = inside(w.frameElement);
            ox += at.x; oy += at.y;
            const outer = deepHit(w.parent.document, px + ox, py + oy);
            if (outer !== w.frameElement) return outer ? describeCover(outer) : { error: 'That is off the screen.' };
        }
    }
    function target(el, hit) {
        const canvas = hit.tagName === 'CANVAS';
        const control = controlOf(hit);
        let owner = control || closest(hit, 'a, button, input, select, label, [role="button"], [role="link"], [onclick]') || hit;
        // The same control as the one asked for is named as asked; another one under the point, by itself.
        const asked = closest(el, 'a, button, input, select, label, [role="button"], [role="link"], [onclick]') || el;
        const part = mode === 'point' ? owner : (asked === owner || within(el, owner) ? el : hit);
        let label;
        // A canvas or a bare patch of page is called only by its own words, not everything inside it.
        if (!control && (canvas || mode === 'point')) label = clean(hit.getAttribute('aria-label') || ownText(hit) || hit.getAttribute('title'), 600);
        else label = words(owner, part);
        const pay = control || mode !== 'point' ? payment(owner) : { text: label, amount: '', cardForm: false, sendsForm: false };
        const field = closest(hit, 'input, label');
        const input = field && (field.tagName === 'LABEL' ? field.control : field);
        return {
            label, same: label + '\n' + pay.amount, text: pay.text, amount: pay.amount, cardForm: pay.cardForm, sendsForm: pay.sendsForm,
            link: owner.matches('a[href]:not([role=button]):not([onclick])') && /^https?:$/.test(owner.protocol) && owner.getAttribute('href').trim()[0] !== '#',
            language: (closest(owner, '[lang]') || document.documentElement).getAttribute('lang') || '',
            sample: (document.body.innerText || '').slice(0, 1500),
            control: !!control, canvas, name: shortName(owner), tag: owner.tagName,
            file: !!(input && input.type === 'file'), secret: !!(input && input.type === 'password'),
            disabled: !!(owner.disabled || owner.getAttribute('aria-disabled') === 'true'),
            select: el.tagName === 'SELECT', draggable: !!closest(hit, '[draggable=true]'),
            doc: S.doc, n: S.n,
        };
    }
    const owner = controlOf(hit) || hit;
    S.aims.set(token, { el, hit, owner, x: px, y: py, mode });
    return Object.assign({ x: px + ox, y: py + oy, lx: px, ly: py }, target(el, hit));
    """# }

    // MARK: - The press itself

    /// Looks again right before the press: the same element, the same words, still under the point. With `arm`,
    /// a guard is left on the page that stops a trusted press that lands anywhere else or on other words.
    /// Arguments: token, same, arm ('press', 'drag'), end (the drag's other token).
    static func verify(payment: String) -> String { lib + payment + "\n" + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.hit.isConnected) return { changed: true };
    const { el, hit, x, y, mode } = aim;
    const nameNow = h => {
        const control = controlOf(h);
        const owner = control || closest(h, 'a, button, input, select, label, [role="button"], [role="link"], [onclick]') || h;
        const asked = closest(el, 'a, button, input, select, label, [role="button"], [role="link"], [onclick]') || el;
        const part = mode === 'point' ? owner : (asked === owner || within(el, owner) ? el : h);
        const label = !control && (h.tagName === 'CANVAS' || mode === 'point')
            ? clean(h.getAttribute('aria-label') || ownText(h) || h.getAttribute('title'), 600) : words(owner, part);
        return label + '\n' + (control || mode !== 'point' ? payment(owner).amount : '');
    };
    const under = deepHit(hit.ownerDocument, x, y);
    const owner = controlOf(hit) || hit;
    if (!under || (under !== hit && !(controlOf(hit) && controlOf(under) === owner))) return { changed: true };
    if (nameNow(under) !== same) return { changed: true };
    if (!arm) return { ok: true };
    const other = end ? S.aims.get(end) : null;
    const state = S.guard = { seen: false, blocked: false, dragged: false, file: false };
    const windows = [];
    for (let w = hit.ownerDocument.defaultView; w; w = w.frameElement ? w.parent : null) windows.push(w);
    // A label's click is handed on to its own control.
    const labelled = closest(owner, 'label');
    const onTarget = path => path.includes(owner) || path[0] === hit || !!(labelled && labelled.control && path.includes(labelled.control));
    const pressable = t => t.nodeType === 1 && !!closest(t, 'button, a[href], input, select, label, [role=button], [role=link], [role=menuitem], [role=option]');
    const listen = e => {
        const path = e.composedPath(), t = path[0];
        if (e.type === 'click' && t && t.tagName === 'INPUT' && t.type === 'file') { state.file = true; e.preventDefault(); e.stopImmediatePropagation(); return; }
        if (!e.isTrusted) return;
        // A system drag would follow the person's own pointer: none ever starts.
        if (e.type === 'dragstart') {
            const from = t.nodeType === 1 ? t : t.parentElement;
            if (from && closest(from, '[draggable=true]')) state.dragged = true;
            e.preventDefault();
            return;
        }
        state.seen = true;
        // Once the press went down somewhere else, nothing of it goes through.
        let stop = state.blocked;
        if (e.type === 'pointerdown' || e.type === 'mousedown') {
            if (!onTarget(path) || (e.type === 'pointerdown' && nameNow(t.nodeType === 1 ? t : t.parentElement) !== same)) stop = state.blocked = true;
        } else if (!onTarget(path) && !(other && (path.includes(other.owner) || path[0] === other.hit))) {
            // Down where it was meant, up or clicked somewhere else (a menu that opened under the pointer): a
            // different button or link there is not pressed.
            stop = stop || pressable(t);
        }
        if (stop) { e.preventDefault(); e.stopImmediatePropagation(); }
    };
    const types = ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click', 'dblclick', 'auxclick', 'dragstart'];
    for (const w of windows) for (const t of types) w.addEventListener(t, listen, true);
    state.off = () => { for (const w of windows) for (const t of types) w.removeEventListener(t, listen, true); };
    // A page that stops answering must not keep the guard: the person's own clicks would meet it.
    state.timer = setTimeout(state.off, 4000);
    return { ok: true };
    """# }

    /// Takes the guard off and says what it saw.
    static let disarm = lib + #"""
    const g = S.guard;
    if (!g) return { gone: true };
    clearTimeout(g.timer); g.off(); S.guard = null;
    return { seen: g.seen, blocked: g.blocked, dragged: g.dragged, file: g.file };
    """#

    /// A click made in script, for what real events can't reach. Argument: token.
    static let scriptClick = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.hit.isConnected) return { changed: true };
    const el = aim.owner || aim.el, view = el.ownerDocument.defaultView;
    if (el.tagName === 'INPUT' && el.type === 'file') return { file: true };
    for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup']) {
        el.dispatchEvent(new (t.startsWith('pointer') ? view.PointerEvent : view.MouseEvent)(t, { bubbles: true, cancelable: true, composed: true, view }));
    }
    if (el.focus) el.focus();
    el.click();
    return { ok: true };
    """#

    // MARK: - Frames

    /// Where a frame element's content begins here, and what covers the point of it. Arguments: k, x, y, scroll, base, prefix.
    static let frameAt = lib + #"""
    const f = S.frames.get(k);
    if (!f || !f.isConnected) return { error: 'that frame is gone. Take page_elements again.' };
    const at = inside(f);
    let px = at.x + x, py = at.y + y;
    const hit = deepHit(f.ownerDocument, px, py);
    if (hit !== f) {
        if (!hit) return { offscreen: true };
        return { covered: clean(hit.getAttribute('aria-label') || hit.innerText || hit.tagName.toLowerCase(), 70), buttons: [] };
    }
    for (let w = f.ownerDocument.defaultView; w.frameElement; w = w.parent) {
        const o = inside(w.frameElement); px += o.x; py += o.y;
        const outer = deepHit(w.parent.document, px, py);
        if (outer !== w.frameElement) return outer ? { covered: clean(outer.getAttribute('aria-label') || outer.innerText || outer.tagName.toLowerCase(), 70), buttons: [] } : { offscreen: true };
    }
    return { x: px, y: py, ax: at.x, ay: at.y };
    """#

    // MARK: - Hover (Yab AgentPage.act 'hover')

    /// Whether the pointer's move reached the element.
    static let hovered = lib + #"""
    const aim = S.aims.get(token);
    return { ok: !!(aim && aim.hit.matches(':hover')) };
    """#

    /// A page behind, or in a window that isn't in front, gets no pointer moves from WebKit: every :hover rule
    /// mirrored on an attribute put on the element and the ones around it, and the events a resting pointer sends.
    static let scriptHover = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.hit.isConnected) return { changed: true };
    const el = aim.hit, doc = el.ownerDocument, view = doc.defaultView;
    if (!doc.getElementById('__albor_hover')) {
        const out = [];
        const take = rules => { for (const r of rules) { if (r.cssRules && !r.selectorText) { if (r.media) { const inner = []; const keep = out.length; take(r.cssRules); const got = out.splice(keep); if (got.length) out.push('@media ' + r.media.mediaText + '{' + got.join('') + '}'); } else take(r.cssRules); } else if (r.selectorText && r.selectorText.includes(':hover')) out.push(r.selectorText.replace(/:hover/g, '[data-albor-hover]') + '{' + r.style.cssText + '}'); } };
        for (const sh of doc.styleSheets) { try { take(sh.cssRules); } catch (e) {} }
        const st = doc.createElement('style'); st.id = '__albor_hover'; st.textContent = out.join('\n');
        (doc.head || doc.documentElement).appendChild(st);
    }
    const chain = []; for (let n = el; n && n.nodeType === 1; n = up(n)) chain.push(n);
    const before = S.hovered || [];
    const send = (node, type, bubbles, at) => node.dispatchEvent(new (type.startsWith('pointer') ? view.PointerEvent : view.MouseEvent)(type, { bubbles, composed: true, view, ...at }));
    const leaving = before.filter(n => !chain.includes(n));
    for (const n of leaving) n.removeAttribute('data-albor-hover');
    if (before[0] && before[0] !== el && before[0].isConnected) for (const t of ['pointerout', 'mouseout']) send(before[0], t, true);
    for (const n of leaving) for (const t of ['pointerleave', 'mouseleave']) send(n, t, false);
    for (const n of chain) n.setAttribute('data-albor-hover', '');
    const at = { clientX: aim.x, clientY: aim.y };
    for (const t of ['pointerover', 'mouseover']) send(el, t, true, at);
    for (const n of chain.filter(n => !before.includes(n)).reverse()) for (const t of ['pointerenter', 'mouseenter']) send(n, t, false, at);
    for (const t of ['pointermove', 'mousemove']) send(el, t, true, at);
    S.hovered = chain;
    return { ok: true };
    """#

    // MARK: - Scroll, drag and drop, choose

    /// Scrolls the box around the aim (or the page), else turns the wheel there in script. Arguments: token, dy, dx.
    static let scroll = lib + #"""
    const aim = token ? S.aims.get(token) : null;
    const start = aim && aim.hit.isConnected ? aim.hit : document.elementFromPoint(innerWidth / 2, innerHeight / 2) || document.body;
    const doc = start.ownerDocument, view = doc.defaultView;
    const can = n => {
        const s = view.getComputedStyle(n);
        return (dy && /(auto|scroll)/.test(s.overflowY) && n.scrollHeight > n.clientHeight + 1)
            || (dx && /(auto|scroll)/.test(s.overflowX) && n.scrollWidth > n.clientWidth + 1);
    };
    let box = start;
    while (box && box !== doc.documentElement && box !== doc.body && !can(box)) box = up(box);
    const inner = box && box !== doc.documentElement && box !== doc.body;
    const at = () => inner ? [box.scrollLeft, box.scrollTop] : [view.scrollX, view.scrollY];
    const before = at();
    (inner ? box : view).scrollBy({ left: dx, top: dy, behavior: 'instant' });
    let after = at();
    if (before[0] === after[0] && before[1] === after[1]) {
        const r = start.getBoundingClientRect();
        const wheel = new view.WheelEvent('wheel', { deltaX: dx, deltaY: dy, bubbles: true, cancelable: true, composed: true, view,
            clientX: aim ? aim.x : r.left + r.width / 2, clientY: aim ? aim.y : r.top + r.height / 2 });
        const taken = !start.dispatchEvent(wheel);
        return { moved: false, wheel: true, taken };
    }
    const end = inner ? box.scrollTop + box.clientHeight >= box.scrollHeight - 1 : view.scrollY + view.innerHeight >= doc.documentElement.scrollHeight - 1;
    return { moved: true, box: inner, end: dy > 0 && end, start: dy < 0 && after[1] <= 0 };
    """#

    /// HTML5 drag and drop made in script: a system drag session would take the person's pointer. Arguments: token, end.
    static let dragAndDrop = lib + #"""
    const a = S.aims.get(token), b = S.aims.get(end);
    if (!a || !b || !a.hit.isConnected || !b.hit.isConnected) return { changed: true };
    const source = closest(a.hit, '[draggable=true]') || a.hit, target = b.hit, view = source.ownerDocument.defaultView;
    const data = new view.DataTransfer();
    const send = (node, type, at) => node.dispatchEvent(new view.DragEvent(type, { bubbles: true, cancelable: true, composed: true, view, dataTransfer: data, clientX: at.x, clientY: at.y }));
    if (!send(source, 'dragstart', a)) return { refused: true };
    send(source, 'drag', a);
    send(target, 'dragenter', b);
    const over = !send(target, 'dragover', b);
    if (over) send(target, 'drop', b); else send(target, 'dragleave', b);
    send(source, 'dragend', b);
    return { dropped: over };
    """#

    /// A <select>'s option by its value or words. Arguments: token, value, set.
    static let choose = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.el.isConnected) return { changed: true };
    const el = aim.el;
    if (el.tagName !== 'SELECT') return { notSelect: true };
    if (el.disabled) return { error: 'That list is disabled.' };
    const wanted = value.trim().toLowerCase();
    const options = [...el.options];
    const opt = options.find(o => o.value === value || o.text.trim().toLowerCase() === wanted) || options.find(o => wanted && o.text.toLowerCase().includes(wanted));
    if (!opt) return { error: 'No option “' + value + '”. There are: ' + options.map(o => o.text.trim()).slice(0, 30).join(', ') };
    if (opt.disabled) return { error: 'That option is disabled.' };
    if (set) {
        el.value = opt.value;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
    }
    return { option: opt.text.trim() };
    """#

    /// An option of an opened list or menu, by its words, given a ref. Arguments: value, base, prefix.
    static let findOption = lib + #"""
    S.n = Math.max(S.n, base);
    const wanted = value.trim().toLowerCase();
    let best = null, score = Infinity;
    const visit = root => {
        for (const el of root.querySelectorAll('*')) {
            if (el.shadowRoot) visit(el.shadowRoot);
            if (el.tagName === 'IFRAME') { try { if (el.contentDocument) visit(el.contentDocument); } catch (e) {} }
            if (!el.matches('[role=option], [role=menuitem], [role=menuitemradio], [role=menuitemcheckbox], [role=treeitem], li, button, a[href]')) continue;
            const r = el.getBoundingClientRect();
            if (!r.width || !r.height || (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true }))) continue;
            const t = clean(el.getAttribute('aria-label') || el.innerText, 200).toLowerCase();
            if (!t.includes(wanted)) continue;
            const rank = (t === wanted ? 0 : 1000 + t.length) + (el.matches('[role=option], [role^=menuitem]') ? 0 : 500);
            if (rank < score) { best = el; score = rank; }
        }
    };
    visit(document);
    return best ? { ref: refFor(best, prefix), n: S.n } : {};
    """#

    // MARK: - Typing

    /// Focuses the field, ready for words. Argument: token.
    static let focus = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.el.isConnected) return { changed: true };
    let el = aim.el;
    const kinds = /^(text|search|email|url|tel|password|number|date|time|datetime-local|month|week)$/;
    const fieldOf = e => (e.tagName === 'INPUT' && kinds.test(e.type || 'text')) || e.tagName === 'TEXTAREA';
    if (!fieldOf(el) && !el.isContentEditable && el.tagName !== 'SELECT') {
        const inner = el.querySelector('input,textarea,[contenteditable=""],[contenteditable="true"]');
        if (inner && (fieldOf(inner) || inner.isContentEditable)) el = aim.el = inner;
        else return { error: 'That takes no text: it is a ' + (el.getAttribute('role') || el.tagName.toLowerCase()) + '.' };
    }
    if (el.disabled || el.readOnly) return { error: 'That field is ' + (el.disabled ? 'disabled' : 'read-only') + '.' };
    el.focus();
    return { ok: true, editable: !!el.isContentEditable, tag: el.tagName, name: shortName(el) };
    """#

    /// The words put in, as BrowserToolExecutor's fillField puts them. Arguments: token, text.
    static let fill = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.el.isConnected) return { changed: true };
    const el = aim.el, name = shortName(el);
    if (el.tagName === 'SELECT') {
        const wanted = text.trim().toLowerCase();
        const option = [...el.options].find(o => o.text.trim().toLowerCase() === wanted || o.value.toLowerCase() === wanted);
        if (!option) return { error: 'No option matching: ' + text };
        el.value = option.value;
    } else if (el.isContentEditable) {
        el.focus();
        const was = el.innerText;
        el.ownerDocument.getSelection().selectAllChildren(el);
        el.ownerDocument.execCommand(text ? 'insertText' : 'delete', false, text);
        if (el.innerText === was && was.trim() !== text.trim()) return { error: 'The text did not go into: ' + name };
        return { name };
    } else {
        el.focus();
        // A framework watches the element's own setter, so the prototype's is called.
        const view = el.ownerDocument.defaultView;
        const proto = el.tagName === 'TEXTAREA' ? view.HTMLTextAreaElement.prototype : view.HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, text);
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return { name };
    """#

    /// What pressing Return in the field would press: the form's button (given a ref), nothing that
    /// commits (a search box), or something that may send. Arguments: token, base, prefix.
    static let returnPresses = lib + #"""
    const aim = S.aims.get(token);
    if (!aim || !aim.el.isConnected) return { changed: true };
    S.n = Math.max(S.n, base);
    const el = aim.el;
    if (el.tagName !== 'INPUT') return { may: true };
    const form = el.form;
    const button = form && [...form.elements, ...form.ownerDocument.querySelectorAll('input[type=image]')]
        .find(b => b.form === form && (b.matches('button:not([type]), button[type=submit], input[type=submit], input[type=image]')));
    if (button) return { ref: refFor(button, prefix), n: S.n };
    const said = [el.type, el.getAttribute('role'), el.name, el.id, el.getAttribute('aria-label'), el.placeholder].join(' ').toLowerCase();
    const search = el.type === 'search' || /search|\bq\b|query|cerca|buscar|recherch|such|zoek/.test(said);
    return search && (!form || form.method !== 'post') ? { nothing: true } : { may: true };
    """#

    // MARK: - Waiting (Yab AgentPage.quiet)

    /// Until nothing was added, removed or changed for 150 ms, at most 1.7 s.
    static let quiet = #"""
    return await new Promise(done => {
        let last = performance.now();
        const seen = new MutationObserver(() => { last = performance.now(); });
        seen.observe(document, { subtree: true, childList: true, attributes: true, characterData: true });
        const start = performance.now();
        (function tick() {
            const now = performance.now();
            if (now - last >= 150 || now - start > 1700) { seen.disconnect(); done(now - start); return; }
            setTimeout(tick, 30);
        })();
    });
    """#

    static let has = #"""
    const t = ((document.body && document.body.innerText) || '').toLowerCase();
    return { found: t.includes(needle.toLowerCase()) };
    """#

    static let scrollAt = "return { x: scrollX, y: scrollY, w: innerWidth, h: innerHeight };"
}
