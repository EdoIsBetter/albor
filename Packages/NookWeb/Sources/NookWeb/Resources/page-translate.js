// Nook Translate
// Runs in the NookTranslate world, main frame only, installed on first use by PageSession+Translate.
//
// The page is cut into blocks the way Firefox Translations does it (mozilla/firefox,
// toolkit/components/translations, MPL-2.0): an element whose content is all inline is one block, an
// element with block children is cut further. A block travels as HTML with its inline elements
// tagged `data-nt`, so links and bold keep their place in the translated sentence, and the
// translation is merged back into the live nodes so the page's own scripts keep working.
// Short texts (attributes, loose text between blocks) travel as plain text. Swift pulls work with
// take(), nearest to the viewport first, and hands results back with apply().
// Every node the script changes is remembered, so restore() puts the page back exactly.
(function () {
    if (window.__nookTranslate) { return; }

    const SKIP = 'script, style, noscript, template, code, pre, kbd, samp, textarea, input, svg, math, canvas, '
        + '[contenteditable]:not([contenteditable="false"]), [translate="no"], .notranslate';
    const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);
    const SAMPLE_LIMIT = 2048;
    const SAMPLE_NODES = 4000;
    const FLUSH_DELAY = 150;
    const MAX_RETRANSLATIONS = 3;
    const SORT_LIMIT = 4000;
    const LETTER = /\p{L}/u;

    // Attributes worth translating, by the elements that carry them (null: every element).
    const ATTRIBUTES = {
        'abbr': ['TH'], 'alt': ['AREA', 'IMG', 'INPUT'], 'aria-description': null, 'aria-label': null,
        'aria-placeholder': null, 'aria-roledescription': null, 'aria-valuetext': null,
        'label': ['TRACK', 'OPTGROUP', 'OPTION'], 'placeholder': ['INPUT', 'TEXTAREA'], 'title': null,
        'value': ['INPUT']
    };
    const ATTRIBUTE_FILTER = Object.keys(ATTRIBUTES);

    let html = true;                 // blocks as HTML, or one plain item per text node
    let observer = null;
    let shadowRoots = new WeakSet();
    let nextID = 0;
    let order = 0;
    let wakeTimer = null;
    let flushTimer = null;
    let pendingRoots = [];

    let queue = [];                  // jobs waiting for take()
    let inflight = new Map();        // id -> job, taken and not yet applied
    let units = new WeakMap();       // block element -> job
    let texts = new WeakMap();       // loose text node -> job
    let attrJobs = new WeakMap();    // element -> Map(name -> job)
    let written = new WeakMap();     // text node -> the text the script last wrote
    let writtenAttrs = new WeakMap(); // element -> Map(name -> value the script last wrote)

    // What restore() needs.
    let childLists = new Map();      // element -> its original child nodes
    let textData = new Map();        // text node -> its original data
    let attrData = new Map();        // element -> Map(name -> original value)

    // ---- Walking -------------------------------------------------------------------------------

    function walk(root, visit) {
        if (root.nodeType === Node.TEXT_NODE) {
            if (!root.parentElement || root.parentElement.closest(SKIP)) { return; }
            visit(root);
            return;
        }
        if (root.nodeType !== Node.ELEMENT_NODE || root.closest(SKIP)) { return; }
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
            acceptNode(node) {
                if (node.nodeType === Node.ELEMENT_NODE) {
                    return node.matches(SKIP) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP;
                }
                return NodeFilter.FILTER_ACCEPT;
            }
        });
        let node;
        while ((node = walker.nextNode())) {
            if (visit(node) === false) { return; }
        }
    }

    function excludedUp(node) {
        let current = node.nodeType === Node.ELEMENT_NODE ? node : node.parentNode;
        while (current) {
            if (current.nodeType === Node.ELEMENT_NODE && current.matches(SKIP)) { return true; }
            current = current.parentNode || current.host || null;
        }
        return false;
    }

    function hasLetters(text) { return LETTER.test(text); }

    // ---- Block detection -----------------------------------------------------------------------

    // Not inline and not hidden by display: none. SVG and MathML count as inline so an icon beside
    // a label does not split the label from its sentence.
    function isBlockLike(element, cache) {
        let value = cache.get(element);
        if (value !== undefined) { return value; }
        if (element.namespaceURI !== 'http://www.w3.org/1999/xhtml') {
            value = false;
        } else {
            const display = getComputedStyle(element).display;
            value = display !== 'inline' && display !== 'none';
        }
        cache.set(element, value);
        return value;
    }

    function needsSubdividing(element, cache) {
        for (const child of element.childNodes) {
            if (child.nodeType === Node.ELEMENT_NODE) {
                if (child.matches(SKIP)) {
                    if (isBlockLike(child, cache)) { return true; }
                    continue;
                }
                if (isBlockLike(child, cache) || needsSubdividing(child, cache)) { return true; }
            } else if (child.nodeType !== Node.TEXT_NODE && child.nodeType !== Node.COMMENT_NODE) {
                return true;
            }
        }
        return false;
    }

    function hasText(element) {
        let found = false;
        walk(element, (node) => {
            if (hasLetters(node.nodeValue)) { found = true; return false; }
        });
        return found;
    }

    // ---- Scanning ------------------------------------------------------------------------------

    function addJob(job) {
        job.id = String(nextID++);
        job.order = order++;
        queue.push(job);
        return job;
    }

    function addText(node) {
        if (texts.has(node) || written.has(node)) { return; }
        const value = node.nodeValue;
        if (!value.trim() || !hasLetters(value)) { return; }
        texts.set(node, addJob({ kind: 'text', node: node, original: value, retries: 0 }));
    }

    function addUnit(element) {
        const existing = units.get(element);
        if (existing) { return; }
        if (html) {
            units.set(element, addJob({ kind: 'html', element: element, retries: 0, queued: true }));
        } else {
            // Plain mode: one item per text node of the block.
            units.set(element, { kind: 'group' });
            walk(element, (node) => { addText(node); });
        }
    }

    function attributeApplies(element, name) {
        const tags = ATTRIBUTES[name];
        if (tags && !tags.includes(element.tagName)) { return false; }
        if (name === 'value') {
            const type = (element.getAttribute('type') || '').toLowerCase();
            return type === 'button' || type === 'reset';
        }
        return true;
    }

    function addAttributes(element) {
        for (const name of ATTRIBUTE_FILTER) {
            if (!element.hasAttribute(name) || !attributeApplies(element, name)) { continue; }
            const value = element.getAttribute(name);
            if (!value.trim() || !hasLetters(value)) { continue; }
            let byName = attrJobs.get(element);
            if (!byName) { byName = new Map(); attrJobs.set(element, byName); }
            if (byName.has(name)) { continue; }
            byName.set(name, addJob({ kind: 'attr', element: element, name: name, original: value, retries: 0 }));
        }
    }

    function scanElement(element, cache) {
        if (element.matches(SKIP)) {
            // A field's contents are its own, but its placeholder and title are for the reader.
            if ((element.tagName === 'INPUT' || element.tagName === 'TEXTAREA') && !element.closest('[translate="no"], .notranslate')) {
                addAttributes(element);
            }
            return;
        }
        addAttributes(element);
        const shadow = element.shadowRoot;
        if (shadow) {
            watchShadow(shadow);
            scanChildren(shadow, cache);
        }
        if (!needsSubdividing(element, cache)) {
            if (hasText(element)) { addUnit(element); }
            return;
        }
        scanChildren(element, cache);
    }

    function scanChildren(parent, cache) {
        for (const child of parent.childNodes) {
            if (child.nodeType === Node.TEXT_NODE) {
                addText(child);
            } else if (child.nodeType === Node.ELEMENT_NODE) {
                scanElement(child, cache);
            }
        }
    }

    function scan(root) {
        if (!root.isConnected && !root.host) { return; }
        if (excludedUp(root)) { return; }
        const cache = new Map();
        if (root.nodeType === Node.TEXT_NODE) {
            const unit = unitOf(root);
            if (unit) { requeue(unit); } else { addText(root); }
        } else if (root.nodeType === Node.ELEMENT_NODE) {
            const unit = unitOf(root);
            if (unit) { requeue(unit); } else { scanElement(root, cache); }
        } else if (root.nodeType === Node.DOCUMENT_FRAGMENT_NODE) {
            scanChildren(root, cache);
        }
    }

    // The block this node sits in, when it was sent as one.
    function unitOf(node) {
        let current = node.nodeType === Node.ELEMENT_NODE ? node : node.parentNode;
        while (current && current.nodeType === Node.ELEMENT_NODE) {
            const unit = units.get(current);
            if (unit && unit.kind === 'html') { return unit; }
            current = current.parentNode;
        }
        return null;
    }

    function requeue(job) {
        if (job.queued || inflight.has(job.id)) { return; }
        if (job.retries >= MAX_RETRANSLATIONS) { return; }
        job.retries += 1;
        job.queued = true;
        queue.push(job);
        wake();
    }

    // ---- Serializing a block -------------------------------------------------------------------

    function escapeText(text) {
        return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    }

    function remember(element) {
        if (!childLists.has(element)) { childLists.set(element, Array.from(element.childNodes)); }
    }

    function rememberText(node) {
        if (!textData.has(node)) { textData.set(node, node.data); }
    }

    // The block as HTML. Elements that are not translated (code, images, svg, line breaks) are empty
    // tags with an id: the live element goes back in place when the translation is merged.
    function serialize(job) {
        const elements = new Map();     // id -> live element
        const placeholders = new Set(); // ids of elements kept as they are
        const ids = new Map();          // live element -> id
        const spaceBefore = new Set();  // placeholders that had a space before them
        const spaceAfter = new Set();   // ... and after them
        let counter = 0;
        function visit(parent) {
            remember(parent);
            let out = '';
            for (const child of parent.childNodes) {
                if (child.nodeType === Node.TEXT_NODE) {
                    rememberText(child);
                    out += escapeText(child.data);
                } else if (child.nodeType === Node.ELEMENT_NODE) {
                    const id = String(++counter);
                    const tag = child.localName;
                    elements.set(id, child);
                    ids.set(child, id);
                    if (child.tagName === 'OPTION' && !child.hasAttribute('value')) {
                        child.setAttribute('value', child.value);
                    }
                    if (VOID.has(tag) || child.matches(SKIP) || child.shadowRoot) {
                        placeholders.add(id);
                        // The engine drops the space beside an empty tag: remember it to put back.
                        const before = child.previousSibling, after = child.nextSibling;
                        if (before && before.nodeType === Node.TEXT_NODE && /\s$/.test(before.data)) { spaceBefore.add(id); }
                        if (after && after.nodeType === Node.TEXT_NODE && /^\s/.test(after.data)) { spaceAfter.add(id); }
                        out += VOID.has(tag) ? `<${tag} data-nt="${id}">` : `<${tag} data-nt="${id}"></${tag}>`;
                    } else {
                        out += `<${tag} data-nt="${id}">${visit(child)}</${tag}>`;
                    }
                }
            }
            return out;
        }
        if (job.element.tagName === 'OPTION' && !job.element.hasAttribute('value')) {
            job.element.setAttribute('value', job.element.value);
        }
        const source = visit(job.element);
        job.elements = elements;
        job.placeholders = placeholders;
        job.ids = ids;
        job.spaceBefore = spaceBefore;
        job.spaceAfter = spaceAfter;
        return source;
    }

    // ---- Merging a translated block ------------------------------------------------------------

    function merge(live, translated, job) {
        const liveElements = new Map();
        const liveTexts = [];
        while (live.firstChild) {
            const child = live.firstChild;
            live.removeChild(child);
            if (child.nodeType === Node.ELEMENT_NODE) {
                const id = job.ids.get(child);
                if (id) { liveElements.set(id, child); }
            } else if (child.nodeType === Node.TEXT_NODE) {
                liveTexts.push(child);
            }
        }
        const nodes = Array.from(translated.childNodes);
        const idOf = (node) => (node && node.nodeType === Node.ELEMENT_NODE) ? node.getAttribute('data-nt') : null;
        for (let index = 0; index < nodes.length; index++) {
            const node = nodes[index];
            if (node.nodeType === Node.TEXT_NODE) {
                let data = node.data;
                const previous = idOf(nodes[index - 1]);
                const next = idOf(nodes[index + 1]);
                if (previous && job.spaceAfter.has(previous) && !/^\s/.test(data)) { data = ' ' + data; }
                if (next && job.spaceBefore.has(next) && !/\s$/.test(data)) { data = data + ' '; }
                let text = liveTexts.shift();
                if (text) { text.data = data; } else { text = document.createTextNode(data); }
                written.set(text, data);
                live.appendChild(text);
            } else if (node.nodeType === Node.ELEMENT_NODE) {
                const id = node.getAttribute('data-nt');
                let element = id ? liveElements.get(id) : null;
                if (element) {
                    liveElements.delete(id);
                } else if (id && job.elements.has(id)) {
                    // The translation used an element twice: the copy has no listeners.
                    element = job.elements.get(id).cloneNode(job.placeholders.has(id));
                    if (!job.placeholders.has(id)) { job.ids.set(element, id); }
                } else {
                    // A tag the translator made up: keep its words.
                    const text = document.createTextNode(node.textContent);
                    written.set(text, node.textContent);
                    live.appendChild(text);
                    continue;
                }
                live.appendChild(element);
                if (!job.placeholders.has(id)) { merge(element, node, job); }
            }
        }
    }

    function applyHTML(job, translatedHTML) {
        if (!job.element.isConnected) { return; }
        const template = document.createElement('template');
        template.innerHTML = translatedHTML;
        merge(job.element, template.content, job);
        job.queued = false;
    }

    function applyText(job, translated) {
        if (!job.node.isConnected) { return; }
        const base = job.original;
        const lead = base.match(/^\s*/)[0];
        const trail = base.match(/\s*$/)[0];
        rememberText(job.node);
        const value = lead + translated + trail;
        job.node.nodeValue = value;
        written.set(job.node, value);
    }

    function applyAttribute(job, translated) {
        const element = job.element;
        if (!element.isConnected) { return; }
        let originals = attrData.get(element);
        if (!originals) { originals = new Map(); attrData.set(element, originals); }
        if (!originals.has(job.name)) { originals.set(job.name, job.original); }
        element.setAttribute(job.name, translated);
        let mine = writtenAttrs.get(element);
        if (!mine) { mine = new Map(); writtenAttrs.set(element, mine); }
        mine.set(job.name, translated);
    }

    // ---- Watching the page ---------------------------------------------------------------------

    function wake() {
        if (wakeTimer) { return; }
        wakeTimer = setTimeout(() => {
            wakeTimer = null;
            window.webkit.messageHandlers.nookTranslate.postMessage({ wake: true });
        }, 30);
    }

    function flushRoots() {
        flushTimer = null;
        const roots = pendingRoots;
        pendingRoots = [];
        for (const root of roots) { scan(root); }
        if (queue.length) { wake(); }
    }

    function scheduleFlush() {
        if (!flushTimer) { flushTimer = setTimeout(flushRoots, FLUSH_DELAY); }
    }

    function onMutations(records) {
        for (const record of records) {
            if (record.type === 'childList') {
                for (const node of record.addedNodes) { pendingRoots.push(node); }
                // A block changed from the inside by the page itself.
                const unit = unitOf(record.target);
                if (unit && record.addedNodes.length + record.removedNodes.length) { requeue(unit); }
            } else if (record.type === 'characterData') {
                const node = record.target;
                if (written.get(node) === node.data) { continue; }
                const loose = texts.get(node);
                if (loose && loose.kind === 'text') {
                    loose.original = node.data;
                    requeue(loose);
                } else {
                    const unit = unitOf(node);
                    if (unit) { requeue(unit); } else { pendingRoots.push(node); }
                }
            } else if (record.type === 'attributes') {
                const element = record.target;
                const name = record.attributeName;
                const mine = writtenAttrs.get(element);
                if (mine && mine.get(name) === element.getAttribute(name)) { continue; }
                const job = attrJobs.get(element) && attrJobs.get(element).get(name);
                if (job) {
                    job.original = element.getAttribute(name) || '';
                    requeue(job);
                } else {
                    addAttributes(element);
                }
            }
        }
        if (pendingRoots.length) { scheduleFlush(); }
        if (queue.length) { wake(); }
    }

    function observe(target) {
        if (!observer) { observer = new MutationObserver(onMutations); }
        observer.observe(target, {
            childList: true, subtree: true, characterData: true,
            attributes: true, attributeFilter: ATTRIBUTE_FILTER
        });
    }

    function watchShadow(root) {
        if (shadowRoots.has(root)) { return; }
        shadowRoots.add(root);
        if (observer) { observe(root); }
    }

    // ---- Priority ------------------------------------------------------------------------------

    function target(job) {
        return job.element || job.node.parentElement;
    }

    // How far a job's text is from what the reader sees: 0 on screen, then by distance; hidden last.
    function distance(job) {
        const element = target(job);
        if (!element || !element.isConnected) { return Infinity; }
        const rect = element.getBoundingClientRect();
        if (rect.width === 0 && rect.height === 0) { return 1e9; }
        if (rect.bottom < 0) { return -rect.bottom; }
        if (rect.top > window.innerHeight) { return rect.top - window.innerHeight; }
        return 0;
    }

    // ---- Interface -----------------------------------------------------------------------------

    window.__nookTranslate = {
        // About 2 KB of the text the page shows and its declared language, for detection. Hidden
        // menus and language pickers are left out: they are not what the reader sees.
        sample() {
            let text = '';
            let seen = 0;
            if (document.body) {
                walk(document.body, (node) => {
                    const trimmed = node.nodeValue.trim();
                    if (!trimmed) { return true; }
                    if (node.parentElement.checkVisibility({ visibilityProperty: true })) { text += trimmed + ' '; }
                    return text.length < SAMPLE_LIMIT && ++seen < SAMPLE_NODES;
                });
            }
            return { text: text.slice(0, SAMPLE_LIMIT), lang: document.documentElement.lang || '' };
        },

        // Starts translating. asHTML: blocks as HTML for an engine that keeps markup; otherwise one
        // plain item per text node.
        start(asHTML) {
            html = asHTML !== false;
            if (document.body) {
                observe(document.body);
                scan(document.body);
            }
            return queue.length;
        },

        // The next items, nearest to the viewport first: [{ id, kind, text }].
        take(limit) {
            if (!queue.length) { return []; }
            if (queue.length <= SORT_LIMIT) {
                const keyed = queue.map((job) => ({ job: job, key: distance(job) }));
                keyed.sort((a, b) => a.key - b.key || a.job.order - b.job.order);
                queue = keyed.map((entry) => entry.job);
            }
            const items = [];
            while (items.length < limit && queue.length) {
                const job = queue.shift();
                job.queued = false;
                let text = null;
                if (job.kind === 'html') {
                    if (!job.element.isConnected || !hasText(job.element)) { continue; }
                    text = serialize(job);
                } else if (job.kind === 'text') {
                    if (!job.node.isConnected) { continue; }
                    job.original = job.node.nodeValue;
                    text = job.original.trim();
                    if (!text || !hasLetters(text)) { continue; }
                } else {
                    if (!job.element.isConnected) { continue; }
                    text = (job.element.getAttribute(job.name) || '').trim();
                    if (!text || !hasLetters(text)) { continue; }
                    job.original = job.element.getAttribute(job.name);
                }
                inflight.set(job.id, job);
                items.push({ id: job.id, kind: job.kind, text: text });
            }
            return items;
        },

        // pairs: [[id, translatedText]]
        apply(pairs) {
            for (const [id, translated] of pairs) {
                const job = inflight.get(id);
                if (!job) { continue; }
                inflight.delete(id);
                if (job.kind === 'html') { applyHTML(job, translated); }
                else if (job.kind === 'text') { applyText(job, translated); }
                else { applyAttribute(job, translated); }
            }
            // The page need not hear about the script's own changes.
            if (observer) { observer.takeRecords(); }
            return queue.length;
        },

        // Items that could not be translated stay as they are.
        skip(ids) {
            for (const id of ids) {
                const job = inflight.get(id);
                if (job) { job.queued = false; inflight.delete(id); }
            }
        },

        restore() {
            if (observer) { observer.disconnect(); observer = null; }
            clearTimeout(wakeTimer); wakeTimer = null;
            clearTimeout(flushTimer); flushTimer = null;
            pendingRoots = [];
            for (const [element, children] of childLists) { element.replaceChildren(...children); }
            for (const [node, data] of textData) { node.data = data; }
            for (const [element, originals] of attrData) {
                for (const [name, value] of originals) { element.setAttribute(name, value); }
            }
            childLists = new Map(); textData = new Map(); attrData = new Map();
            queue = []; inflight = new Map(); units = new WeakMap(); texts = new WeakMap();
            attrJobs = new WeakMap(); written = new WeakMap(); writtenAttrs = new WeakMap();
            shadowRoots = new WeakSet();
        }
    };
})();
