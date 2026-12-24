// The Albor brand book's live specimens. Every number here is the app's own (file named beside it),
// so a demo plays the way Albor does.
(() => {
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
const root = document.documentElement;
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));

// ---------- colour: OKLCH, as SpaceTheme.swift ----------
const toLin = c => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4;
const toGam = x => { x = clamp(x); return x <= .0031308 ? 12.92 * x : 1.055 * x ** (1 / 2.4) - .055; };
function oklchToRgb(l, c, h) {
  h *= Math.PI / 180; const a = c * Math.cos(h), b = c * Math.sin(h);
  const l_ = l + .3963377774 * a + .2158037573 * b, m_ = l - .1055613458 * a - .0638541728 * b, s_ = l - .0894841775 * a - 1.291485548 * b;
  const L = l_ ** 3, M = m_ ** 3, S = s_ ** 3;
  return [4.0767416621 * L - 3.3077115913 * M + .2309699292 * S, -1.2684380046 * L + 2.6097574011 * M - .3413193965 * S,
          -.0041960863 * L - .7034186147 * M + 1.707614701 * S].map(toGam);
}
const css = ([r, g, b], a = 1) => `rgb(${Math.round(r * 255)} ${Math.round(g * 255)} ${Math.round(b * 255)}${a < 1 ? ` / ${a}` : ""})`;
const hex = ([r, g, b]) => "#" + [r, g, b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("").toUpperCase();
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
const lum = rgb => { const [r, g, b] = rgb.map(toLin); return .2126 * r + .7152 * g + .0722 * b; };
const contrast = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
const hexToRgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255);
window.AlborColor = { oklchToRgb, css, hex, mix, contrast, hexToRgb };

// SpaceTheme.chromeColor / accentColor / alborActionColor / alborInkColor / tileColors.
const Theme = {
  chrome(h, s, dark, strength = 1, tone = null, dl = 0) {
    s *= strength; let l = (dark ? .21 + .17 * s : .955 - .11 * s) + dl;
    if (tone != null) { const n = dark ? .21 : .955, t = dark ? .17 + .25 * tone : .80 + .17 * tone; l = n + (t - n) * strength; }
    return oklchToRgb(clamp(l, .01, .97), dark ? .13 * s : .11 * s, h);
  },
  accent: (h, s) => oklchToRgb(.64, .16 * s, h),
  action: (h, s, dark) => oklchToRgb(dark ? .64 : .55, .16 * s, h),
  // Surface.action: light uses it as is; dark mixes it 62% over the window (#1C1C1C).
  actionFill: (h, s, dark) => { const a = oklchToRgb(dark ? .64 : .55, .16 * s, h); return dark ? mix([28 / 255, 28 / 255, 28 / 255], a, .62) : a; },
  // Surface.onAction: white, unless black reads better on that fill.
  onAction: fill => { const w = contrast([1, 1, 1], fill), k = contrast([0, 0, 0], fill); return w >= 4.5 || w >= k ? [1, 1, 1] : [0, 0, 0]; },
  ink: (h, s) => oklchToRgb(.37, .07 * s, h),
  swatch: (h, s) => oklchToRgb(.95 - .2 * s, .14 * s, h),
  puck: (h, s, dark) => dark ? oklchToRgb(.12 + .56 * s, .17 * s, h) : oklchToRgb(.99 - .27 * s, .17 * s, h),
  tiles(chrome, dark) {
    const W = [1, 1, 1], K = [0, 0, 0];
    if (dark) { const sel = mix(chrome, W, .18); return { fill: mix(chrome, W, .07), hover: mix(chrome, W, .12), selected: sel, border: mix(sel, W, .14) }; }
    const sel = mix(chrome, W, .36); return { fill: mix(chrome, K, .054), hover: mix(chrome, sel, .5), selected: sel, border: mix(sel, K, .2) };
  },
  hues(key, count, wheel) {
    const o = count === 2 ? (wheel === "complementary" ? [0, 180] : [0, 40]) : count === 3 ? (wheel === "complementary" ? [0, 150, 210] : [0, 40, -40]) : [0];
    return o.map(x => (key + x + 360) % 360);
  },
};
window.AlborTheme = Theme;

// ---------- the book's own space colour (sidebar sliders) ----------
let state = {}; try { state = JSON.parse(localStorage.getItem("albor-book") || "{}"); } catch (e) {}
const theme = state.theme || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
root.dataset.theme = theme;
function applySpace() {
  const h = +(state.hue ?? 250), s = (+(state.sat ?? 60)) / 100, dark = root.dataset.theme === "dark";
  const set = (k, v) => root.style.setProperty(k, v);
  if (s < .01) {
    set("--accent", dark ? "#F2B95A" : "#EEB048"); set("--chrome", dark ? "#1C1C1C" : "#F2F2F2"); set("--chrome2", dark ? "#1A1A1A" : "#ECECEC");
    set("--action", dark ? css(mix([28 / 255, 28 / 255, 28 / 255], [154 / 255, 154 / 255, 154 / 255], .62)) : "#6E6E6E"); set("--on-action", "#fff");
  } else {
    const st = .25 + .75 * .45;   // intensity 0.45, the editor's default feel
    const c = Theme.chrome(h, s, dark, st);
    set("--accent", css(Theme.accent(h, s))); set("--chrome", css(mix(c, dark ? [0, 0, 0] : [1, 1, 1], .1)));
    set("--chrome2", css(Theme.chrome((h + 40) % 360, s, dark, st)));
    set("--action", css(Theme.actionFill(h, s, dark))); set("--on-action", css(Theme.onAction(Theme.actionFill(h, s, dark))));
  }
  document.dispatchEvent(new CustomEvent("space"));
}
function save() { try { localStorage.setItem("albor-book", JSON.stringify(state)); } catch (e) {} }
const hue = $("#hue"), sat = $("#sat");
if (hue) { hue.value = state.hue ?? 250; sat.value = state.sat ?? 60;
  hue.oninput = () => { state.hue = +hue.value; save(); applySpace(); };
  sat.oninput = () => { state.sat = +sat.value; save(); applySpace(); }; }
const tb = $("#theme");
if (tb) tb.onclick = () => { root.dataset.theme = root.dataset.theme === "dark" ? "light" : "dark"; state.theme = root.dataset.theme; save(); applySpace(); };
applySpace();

// ---------- springs ----------
// SwiftUI's Spring(response:dampingRatio:) is stiffness (2π/response)², damping 4πζ/response, mass 1.
function springAt(k, c, m, from, to, t) {
  const w0 = Math.sqrt(k / m), z = c / (2 * Math.sqrt(k * m)), x0 = from - to; let e;
  if (z < 1) { const wd = w0 * Math.sqrt(1 - z * z); e = Math.exp(-z * w0 * t) * (Math.cos(wd * t) + z * w0 / wd * Math.sin(wd * t)); }
  else if (z === 1) e = Math.exp(-w0 * t) * (1 + w0 * t);
  else { const r1 = -w0 * (z - Math.sqrt(z * z - 1)), r2 = -w0 * (z + Math.sqrt(z * z - 1)); e = (r2 * Math.exp(r1 * t) - r1 * Math.exp(r2 * t)) / (r2 - r1); }
  return to + x0 * e;
}
const rs = (response, ratio) => ({ k: (2 * Math.PI / response) ** 2, c: 4 * Math.PI * ratio / response, m: 1 });
function settle(k, c, m) { const w0 = Math.sqrt(k / m), z = c / (2 * Math.sqrt(k * m)); return Math.min(Math.log(500) / Math.max(Math.min(z, 1) * w0, 1e-4), 3); }
function springEasing(response, ratio) {
  const { k, c, m } = rs(response, ratio), T = settle(k, c, m), pts = [];
  for (let i = 0; i <= 64; i++) pts.push(springAt(k, c, m, 0, 1, T * i / 64).toFixed(4));
  return { easing: `linear(${pts.join(",")})`, duration: T * 1000 };
}
const bez = (x1, y1, x2, y2) => `cubic-bezier(${x1},${y1},${x2},${y2})`;
window.AlborSpring = { springAt, rs, springEasing };

// Draws a curve (value over time) into a small canvas: the motion's own shape.
function plot(cv, f, T, { lo = 0, hi = 1.15 } = {}) {
  const dpr = devicePixelRatio || 1, w = cv.clientWidth, h = cv.clientHeight; cv.width = w * dpr; cv.height = h * dpr;
  const g = cv.getContext("2d"); g.scale(dpr, dpr);
  const ink = getComputedStyle(root).getPropertyValue("--ink3"), acc = getComputedStyle(root).getPropertyValue("--accent");
  const Y = v => h - 6 - (v - lo) / (hi - lo) * (h - 12);
  g.strokeStyle = ink; g.lineWidth = 1; g.setLineDash([3, 3]); g.beginPath(); g.moveTo(0, Y(1)); g.lineTo(w, Y(1)); g.stroke(); g.setLineDash([]);
  g.strokeStyle = acc; g.lineWidth = 2; g.beginPath();
  for (let i = 0; i <= 120; i++) { const t = T * i / 120, x = i / 120 * w; i ? g.lineTo(x, Y(f(t))) : g.moveTo(x, Y(f(t))); }
  g.stroke();
}
function drawCurves() {
  $$("canvas[data-spring]").forEach(cv => { const [r, z] = cv.dataset.spring.split(",").map(Number), { k, c, m } = rs(r, z), T = settle(k, c, m) * 1.15; plot(cv, t => springAt(k, c, m, 0, 1, t), T); });
  $$("canvas[data-phys]").forEach(cv => { const [k, c, m] = cv.dataset.phys.split(",").map(Number), T = settle(k, c, m) * 1.15; plot(cv, t => springAt(k, c, m, 0, 1, t), T); });
}
document.addEventListener("space", drawCurves); addEventListener("resize", drawCurves);

// ---------- motion token cards ----------
$$(".mo").forEach(b => b.addEventListener("click", () => {
  const d = $(".dot", b), sp = b.dataset.kind === "spring" ? springEasing(+b.dataset.resp, +b.dataset.damp) : { easing: b.dataset.ease || "ease-out", duration: +b.dataset.dur * 1000 };
  d.getAnimations().forEach(a => a.cancel());
  d.animate([{ transform: "translateX(0)" }, { transform: "translateX(120px)" }], { duration: sp.duration, easing: sp.easing, fill: "forwards" });
}));

// ---------- demos ----------
const demos = {};

// Toast (AlborToastStyle.swift): in on Motion.panel, Spring(0.30, 0.86), out on Spring(0.26, 0.96).
demos.toast = async el => {
  const t = $(".toast", el); const run = (from, to, r, z) => new Promise(res => {
    const { k, c, m } = rs(r, z), T = settle(k, c, m), t0 = performance.now();
    const f = now => { const s = (now - t0) / 1000, p = s >= T ? to : springAt(k, c, m, from, to, s);
      t.style.opacity = clamp(p); t.style.filter = `blur(${(1 - p) * 6}px)`; t.style.transform = `translateX(-50%) translateY(${(1 - p) * -14}px) scale(${.96 + .04 * p})`;
      s < T ? requestAnimationFrame(f) : res(); }; requestAnimationFrame(f); });
  await run(0, 1, .3, .86); await sleep(1800); await run(1, 0, .26, .96);
};

// Extension popup (AlborExtensionPanel.swift): zoom out of the button, motion blur [0,9,3,0] at [0,.22,.6,1].
demos.popup = async el => {
  const card = $(".pcard", el), btn = $(".pbtn", el); card.getAnimations().forEach(a => a.cancel());
  const b = btn.getBoundingClientRect(), c = card.getBoundingClientRect();
  const sx = b.width / c.width, sy = b.height / c.height, tx = b.left - c.left, ty = b.top - c.top;
  const open = springEasing(.5, .88), close = springEasing(.38, 1);
  card.style.visibility = "visible";
  const from = { transform: `translate(${tx}px,${ty}px) scale(${sx},${sy})`, borderRadius: `${10 / sx}px / ${10 / sy}px`, opacity: .6 };
  const to = { transform: "none", borderRadius: "20px", opacity: 1 };
  card.animate([from, to], { duration: open.duration, easing: open.easing, fill: "forwards" });
  card.animate([{ filter: "blur(0)" }, { filter: "blur(4.5px)", offset: .22 }, { filter: "blur(1.5px)", offset: .6 }, { filter: "blur(0)" }], { duration: open.duration * .8 });
  await sleep(open.duration + 1400);
  card.animate([to, from], { duration: close.duration, easing: close.easing, fill: "forwards" });
  await sleep(close.duration); card.style.visibility = "hidden";
};

// Loading light (WebsiteLoadingIndicator.swift): grows with progress, breathes past 70%, then the climax.
demos.loading = async el => {
  const lens = $(".lens", el), st = lens.style, W = el.clientWidth - 24;
  const share = p => .06 + (.86 - .06) * (1 - (1 - p) ** 2);
  const growth = springEasing(.55, 1);
  let breathing = false, charge = 0, glow = 0, held = false;
  const paint = () => { const pulse = breathing ? .5 + .5 * Math.sin(performance.now() / 1000 * 2 * Math.PI / 1.1) : 0;
    const a = glow ? 1 : held ? .2 : .3 + .35 * charge + .25 * pulse, r = glow ? 10 : 2 + 3 * charge + 2 * pulse;
    st.filter = `brightness(${1 + (glow ? .25 : held ? -.12 : .08 * charge + .06 * pulse)}) drop-shadow(0 0 ${r}px color-mix(in srgb, var(--accent) ${a * 100}%, transparent))`; };
  let live = true; const loop = () => { if (!live) return; paint(); requestAnimationFrame(loop); }; requestAnimationFrame(loop);
  st.transition = "none"; st.width = "0px"; st.height = "2.25px"; st.opacity = 1; await sleep(30);
  for (const p of [.1, .25, .4, .55, .7, .8, .88]) {
    st.transition = `width ${growth.duration}ms ${growth.easing}`; st.width = share(p) * W + "px"; charge = p; if (p >= .7) breathing = true;
    await sleep(p >= .7 ? 900 : 380);
  }
  breathing = false;
  st.transition = `width 130ms ease-out, height 130ms ease-out`; st.width = parseFloat(st.width) * .94 + "px"; st.height = "1.75px"; held = true; await sleep(140);
  st.transition = `width 300ms ${bez(.6, 0, .9, .55)}`; st.width = W + "px"; held = false; await sleep(170);
  st.transition = `width 300ms, height 130ms ${bez(.42, 0, 1, 1)}`; st.height = "3.5px"; glow = 1; await sleep(160);
  st.transition = `opacity 600ms ${bez(.2, .7, .3, 1)}, height 600ms ${bez(.2, .7, .3, 1)}`; st.opacity = 0; st.height = ".75px"; glow = 0; await sleep(650);
  live = false;
};

// Focus edge glow (AlborFocusPanels.swift): two breaths of 0.72 + 0.88 s, then a 1.2 s fade.
demos.glow = async el => {
  const g = $(".glowframe", el), to = (v, ms, e) => { g.style.transition = `opacity ${ms}ms ${e}`; g.style.opacity = v; return sleep(ms); };
  for (let i = 0; i < 2; i++) { await to(1, 720, bez(.4, 0, .2, 1)); await to(.15, 880, bez(.4, 0, .2, 1)); }
  await to(0, 1200, "ease-out");
};

// Panel (ExtensionLibraryOverlay.swift): grows from its notch, scale .88 → 1 on Spring(0.3, 0.86); closes on Spring(0.25, 1).
demos.panel = async el => {
  const p = $(".notchpanel", el), o = springEasing(.3, .86), c = springEasing(.25, 1); p.getAnimations().forEach(a => a.cancel());
  p.style.visibility = "visible";
  p.animate([{ transform: "scale(.88)", opacity: 0 }, { transform: "scale(1)", opacity: 1 }], { duration: o.duration, easing: o.easing, fill: "forwards" });
  await sleep(o.duration + 1500);
  p.animate([{ transform: "scale(1)", opacity: 1 }, { transform: "scale(.88)", opacity: 0 }], { duration: c.duration, easing: c.easing, fill: "forwards" });
  await sleep(c.duration); p.style.visibility = "hidden";
};

// Update chip (AlborUpdateChip.swift): stripes move one band pair per 2 s, seamlessly.
demos.update = async el => { const c = $(".upchip", el); c.classList.add("open"); await sleep(2600); c.classList.remove("open"); };

// Edge glow, toast, etc. register a replay button.
$$("[data-demo]").forEach(el => {
  const name = el.dataset.demo, fn = demos[name]; if (!fn) return;
  let busy = false; const go = async () => { if (busy) return; busy = true; try { await fn(el); } finally { busy = false; } };
  const b = document.createElement("button"); b.className = "replay"; b.textContent = "Play"; b.onclick = go; el.appendChild(b);
  if (!reduced) new IntersectionObserver((es, ob) => es.forEach(e => { if (e.isIntersecting) { ob.disconnect(); setTimeout(go, 300); } }), { threshold: .6 }).observe(el);
});

// Tooltip timing (AlborHelp.swift): 0.8 s the first time; warm for 0.8 s after one hides.
(() => {
  let warmUntil = 0, timer;
  $$(".tipbtn").forEach(b => {
    const tip = $(".tip", b);
    b.onmouseenter = () => { clearTimeout(timer); timer = setTimeout(() => tip.classList.add("on"), performance.now() < warmUntil ? 0 : 800); };
    b.onmouseleave = () => { clearTimeout(timer); if (tip.classList.contains("on")) warmUntil = performance.now() + 800; tip.classList.remove("on"); };
  });
})();

// Tab card timing (AlborTabCard.swift): 0.6 s to show, 0.15 s from tab to tab, 0.2 s grace into the card.
(() => {
  $$(".tabcard-demo").forEach(d => {
    const card = $(".tcard", d), rows = $$(".trow", d); let shown = null, t, close;
    const show = r => { card.classList.add("on"); card.style.top = r.offsetTop - 4 + "px"; $(".tt", card).textContent = r.dataset.title; $(".th", card).textContent = r.dataset.host; shown = r; };
    rows.forEach(r => {
      r.onmouseenter = () => { clearTimeout(t); clearTimeout(close); t = setTimeout(() => show(r), shown ? 150 : 600); };
      r.onmouseleave = () => { clearTimeout(t); close = setTimeout(() => { card.classList.remove("on"); shown = null; }, 200); };
    });
    card.onmouseenter = () => clearTimeout(close);
    card.onmouseleave = () => { close = setTimeout(() => { card.classList.remove("on"); shown = null; }, 200); };
  });
})();

// Separator wave (SpaceSeparator.swift): amplitude 3, wavelength 56, one cycle per 1.6 s.
$$("svg.wave").forEach(svg => {
  const path = $("path", svg), W = 300; let on = false, amp = 0, t0 = performance.now();
  svg.parentElement.onclick = () => on = !on;
  const f = now => { amp += ((on ? 3 : 0) - amp) * .08; const ph = ((now - t0) / 1000 % 1.6) / 1.6 * 2 * Math.PI; let d = "";
    for (let x = 0; x <= W; x += 2) { const env = Math.sin(Math.PI * x / W); d += (x ? "L" : "M") + x + " " + (10 + amp * env * Math.sin(2 * Math.PI * x / 56 - ph)).toFixed(2); }
    path.setAttribute("d", d); requestAnimationFrame(f); };
  requestAnimationFrame(f);
});

// Zen space marks (AlborZenSpaceMark.swift): 4 pt dots, the hovered space's icon scales in over 150 ms.
// (CSS does the timing; nothing to drive.)

// ---------- the icon engine: AlborIcon.swift, curve for curve ----------
const ease = {
  linear: t => t,
  cubic(x1, y1, x2, y2, t) { // solve x(s) = t, as AlborEase.cubic
    const b = (a, c, s) => 3 * a * s * (1 - s) ** 2 + 3 * c * s * s * (1 - s) + s ** 3; let lo = 0, hi = 1, s = t;
    for (let i = 0; i < 30; i++) { s = (lo + hi) / 2; b(x1, x2, s) < t ? lo = s : hi = s; } return b(y1, y2, s);
  },
};
function curveEase(e, t) {
  if (!e || e === "easeInOut") return ease.cubic(.42, 0, .58, 1, t);
  if (e === "linear") return t; if (e === "easeIn") return ease.cubic(.42, 0, 1, 1, t); if (e === "easeOut") return ease.cubic(0, 0, .58, 1, t);
  if (Array.isArray(e)) return ease.cubic(...e, t); return t;
}
function curveValue(c, t, rest) {
  const delay = c.delay || 0; if (t < delay) return rest;
  if (c.kind === "keys") {
    const v = c.values; if (v.length < 2) return rest; let p = (t - delay) / Math.max(c.duration, 1e-4);
    p = c.repeats ? p % 1 : Math.min(p, 1); const stops = c.times || v.map((_, i) => i / (v.length - 1));
    for (let i = 1; i < v.length; i++) if (p <= stops[i] || i === v.length - 1) { const sp = Math.max(stops[i] - stops[i - 1], 1e-4), l = clamp((p - stops[i - 1]) / sp); return v[i - 1] + (v[i] - v[i - 1]) * curveEase(c.ease, l); }
    return v[v.length - 1];
  }
  if (c.kind === "spring") return springAt(c.stiffness ?? 100, c.damping ?? 10, c.mass ?? 1, rest, c.to, t - delay);
  if (c.kind === "tween") return rest + (c.to - rest) * curveEase(c.ease, Math.min((t - delay) / Math.max(c.duration, 1e-4), 1));
  return rest;
}
function curveSettle(c) {
  const d = c.delay || 0;
  if (c.kind === "keys") return c.repeats ? Infinity : d + c.duration;
  if (c.kind === "spring") return d + settle(c.stiffness ?? 100, c.damping ?? 10, c.mass ?? 1);
  return d + c.duration;
}
const REST = { x: 0, y: 0, rotate: 0, scale: 1, scaleY: 1, opacity: 1, pathLength: 1, pathOffset: 0, fill: 0, morph: 0 };
const nums = d => d.match(/-?\d*\.?\d+(?:e-?\d+)?/g).map(Number);
function morphD(a, b, p) { const A = nums(a), B = nums(b); let i = 0; return a.replace(/-?\d*\.?\d+(?:e-?\d+)?/g, () => { const v = A[i] + (B[i] - A[i]) * p; i++; return +v.toFixed(3); }); }

function mountIcon(host, spec, { size = 40, stroke = 2, filled = false } = {}) {
  const NS = "http://www.w3.org/2000/svg", svg = document.createElementNS(NS, "svg");
  svg.setAttribute("viewBox", "0 0 24 24"); svg.setAttribute("width", size); svg.setAttribute("height", size);
  svg.setAttribute("fill", "none"); svg.setAttribute("stroke", "currentColor"); svg.setAttribute("stroke-width", stroke);
  svg.setAttribute("stroke-linecap", "round"); svg.setAttribute("stroke-linejoin", "round"); svg.style.overflow = "visible";
  const whole = document.createElementNS(NS, "g"); svg.appendChild(whole);
  let mask = null;
  if (filled) { const defs = document.createElementNS(NS, "defs"); mask = document.createElementNS(NS, "mask"); mask.id = "m" + Math.random().toString(36).slice(2);
    const bg = document.createElementNS(NS, "rect"); bg.setAttribute("x", -4); bg.setAttribute("y", -4); bg.setAttribute("width", 32); bg.setAttribute("height", 32); bg.setAttribute("fill", "white");
    mask.appendChild(bg); defs.appendChild(mask); svg.appendChild(defs); whole.setAttribute("mask", `url(#${mask.id})`); }
  const parts = spec.parts.map(p => {
    const g = document.createElementNS(NS, "g"), path = document.createElementNS(NS, "path");
    path.setAttribute("d", p.d); path.setAttribute("pathLength", 1); g.appendChild(path);
    if (filled && p.role === "solid") path.setAttribute("fill", "currentColor");
    if (filled && p.role === "hole") { const cut = path.cloneNode(); cut.setAttribute("stroke", "black"); cut.setAttribute("fill", "none"); mask.appendChild(cut); }
    whole.appendChild(g); return { p, g, path, cut: filled && p.role === "hole" ? mask.lastChild : null };
  });
  host.appendChild(svg);
  parts.forEach(o => { const b = o.path.getBBox(); o.ox = b.x + b.width * .5; o.oy = b.y + b.height * .5; });
  const all = [...Object.values(spec.whole), ...spec.parts.flatMap(p => Object.values(p.anim || {}))];
  const settleT = Math.max(0, ...all.map(curveSettle));
  let hover = false, start = 0, end = 0, raf = 0;
  const sample = (c, rest, now) => {
    if (!c) return rest;
    if (hover) return curveValue(c, (now - start) / 1000, rest);
    const held = curveValue(c, Math.max(end - start, 0) / 1000, rest), t = (now - end) / 1000;
    if (c.kind === "spring") return springAt(c.stiffness ?? 100, c.damping ?? 10, c.mass ?? 1, held, rest, t);
    const p = Math.min(t / .25, 1); return held + (rest - held) * ease.cubic(0, 0, .58, 1, p);
  };
  const frame = now => {
    const W = k => sample(spec.whole[k], REST[k], now);
    whole.setAttribute("transform", `translate(${12 + W("x")} ${12 + W("y")}) rotate(${W("rotate")}) scale(${W("scale")} ${W("scale") * W("scaleY")}) translate(-12 -12)`);
    whole.style.opacity = W("opacity");
    parts.forEach(o => {
      const a = o.p.anim || {}, V = k => sample(a[k], REST[k], now);
      let d = o.p.d;
      if (o.p.morphTo) d = morphD(o.p.d, o.p.morphTo, V("morph"));
      if (o.p.line) { const [x1, y1, x2, y2] = o.p.line; d = `M${sample(a.x1, x1, now)} ${sample(a.y1, y1, now)}L${sample(a.x2, x2, now)} ${sample(a.y2, y2, now)}`; }
      if (d !== o.path.getAttribute("d")) { o.path.setAttribute("d", d); o.cut && o.cut.setAttribute("d", d); }
      o.g.setAttribute("transform", `translate(${o.ox + V("x")} ${o.oy + V("y")}) rotate(${V("rotate")}) scale(${V("scale")} ${V("scale") * V("scaleY")}) translate(${-o.ox} ${-o.oy})`);
      o.g.style.opacity = clamp(V("opacity"));
      const len = clamp(V("pathLength")), off = V("pathOffset");
      o.path.style.strokeDasharray = len < .999 || off > .001 ? `${len} 1` : ""; o.path.style.strokeDashoffset = off > .001 ? -off : "";
      const fill = V("fill"); if (!(filled && o.p.role === "solid")) o.path.setAttribute("fill", fill > .001 ? "currentColor" : "none"), o.path.style.fillOpacity = fill;
    });
    const t = (now - (hover ? start : end)) / 1000;
    if (hover ? t < settleT + .05 : t < .65) raf = requestAnimationFrame(frame); else raf = 0;
  };
  const kick = () => { if (!raf) raf = requestAnimationFrame(frame); };
  return { enter() { hover = true; start = performance.now(); kick(); }, leave() { hover = false; end = performance.now(); kick(); } };
}
window.AlborIcons = { mountIcon };
const ICONS = window.ALBOR_ICONS || [];
$$("[data-icon]").forEach(host => {
  const spec = ICONS.find(i => i.name === host.dataset.icon); if (!spec) return;
  const ctl = mountIcon(host, spec, { size: +(host.dataset.size || 40), stroke: +(host.dataset.stroke || 2), filled: host.dataset.filled === "1" });
  const hot = host.closest(".ic") || host; hot.addEventListener("click", () => { ctl.enter(); setTimeout(ctl.leave, 900); });
});
$$(".icon-play-all").forEach(b => b.onclick = () => $$(".ic").forEach((el, i) => setTimeout(() => el.dispatchEvent(new Event("click")), i * 60)));

// ---------- the space lab ----------
$$(".lab").forEach(lab => {
  const q = n => $(`[name=${n}]`, lab), out = n => $(`[data-out=${n}]`, lab);
  const draw = () => {
    const h = +q("h").value, s = +q("s").value / 100, intensity = +q("i").value / 100, count = +q("n").value, wheel = q("w").value;
    const mode = q("m").value, dark = mode === "dark" ? true : mode === "light" ? false : root.dataset.theme === "dark", dim = q("d").checked;
    const strength = (.25 + .75 * intensity) * (dim ? .55 : 1);
    const hues = Theme.hues(h, count, wheel);
    let stops = hues.map(x => Theme.chrome(x, s, dark, strength));
    if (stops.length === 1) stops = [Theme.chrome(h, s, dark, strength, null, .025), Theme.chrome(h, s, dark, strength, null, -.02)];
    const grad = `linear-gradient(135deg, ${stops.map(c => css(c)).join(",")})`;
    const chrome = stops[0], tiles = Theme.tiles(chrome, dark), acc = Theme.accent(h, s), act = Theme.actionFill(h, s, dark), on = Theme.onAction(act);
    const win = $(".labwin", lab); win.style.background = grad; win.dataset.dark = dark ? "1" : "0";
    win.style.setProperty("--lab-acc", css(acc)); win.style.setProperty("--lab-act", css(act)); win.style.setProperty("--lab-on", css(on));
    win.style.setProperty("--lab-fill", css(tiles.fill)); win.style.setProperty("--lab-hover", css(tiles.hover));
    win.style.setProperty("--lab-sel", css(tiles.selected)); win.style.setProperty("--lab-border", css(tiles.border));
    win.style.setProperty("--lab-ink", dark ? "#f5f5f7" : css(Theme.ink(h, s)));
    win.style.setProperty("--lab-grain", q("g").value / 100 * .18);
    const white = [1, 1, 1];
    const rows = [["Chrome (top)", stops[0]], ["Chrome (bottom)", stops[stops.length - 1]], ["Accent", acc], ["Main action", act],
      ["Space ink", Theme.ink(h, s)], ["Tile", tiles.fill], ["Tile hover", tiles.hover], ["Tile selected", tiles.selected], ["Tile edge", tiles.border], ["Swatch", Theme.swatch(h, s)]];
    out("vals").innerHTML = rows.map(([n, c]) => `<div><i style="background:${css(c)}"></i><span>${n}</span><code>${hex(c)}</code></div>`).join("") +
      `<div class="ratio">Label on the main action: <b>${on[0] ? "white" : "black"}, ${contrast(on, act).toFixed(2)}:1</b></div>`;
    out("hues").textContent = hues.map(x => Math.round(x) + "°").join(" · ");
  };
  $$("input,select", lab).forEach(i => i.addEventListener("input", draw)); document.addEventListener("space", draw); draw();
});

// ---------- texture explorer ----------
// FilmGrain.swift, ported line for line: luminance (+ grey behind see-through pixels), the tile's
// mean, a spread at the 98th percentile, then white above the mean and black below, alpha = |d|.
function filmGrain(img) {
  const w = img.naturalWidth, h = img.naturalHeight, cv = document.createElement("canvas"); cv.width = w; cv.height = h;
  const g = cv.getContext("2d"); g.drawImage(img, 0, 0); const d = g.getImageData(0, 0, w, h), px = d.data, n = w * h, lum = new Float64Array(n);
  for (let i = 0; i < n; i++) { const a = px[i * 4 + 3] / 255; lum[i] = (.299 * px[i * 4] + .587 * px[i * 4 + 1] + .114 * px[i * 4 + 2]) / 255 + (1 - a) * .5; }
  let mean = 0; for (let i = 0; i < n; i++) mean += lum[i]; mean /= n;
  const dev = Array.from(lum, l => Math.abs(l - mean)).sort((x, y) => x - y), spread = dev[Math.floor((n - 1) * .98)] || 1;
  for (let i = 0; i < n; i++) { const dd = (lum[i] - mean) / spread, al = Math.min(1, Math.abs(dd)), v = dd > 0 ? al : 0;
    px[i * 4] = px[i * 4 + 1] = px[i * 4 + 2] = v * 255; px[i * 4 + 3] = al * 255; }
  g.putImageData(d, 0, 0); return cv.toDataURL();
}
$$(".texlab").forEach(t => {
  const r = $("input", t), on = $$(".texcell", t);
  on.forEach(c => { const i = $("i", c), src = (i.style.backgroundImage.match(/url\("?([^")]+)/) || [])[1]; if (!src) return;
    const img = new Image(); img.onload = () => { try { i.style.backgroundImage = `url(${filmGrain(img)})`; i.style.backgroundSize = `${img.naturalWidth / 2}px`; } catch (e) {} }; img.src = src; });
  const draw = () => on.forEach(c => c.style.setProperty("--k", r.value / 100));
  r.oninput = draw; draw();
});

// ---------- the intro film's storyboard follows the video ----------
$$(".film").forEach(f => {
  const v = $("video", f), cells = $$(".sb [data-t]", f);
  cells.forEach(c => c.onclick = () => { v.currentTime = +c.dataset.t; v.play(); });
  v.ontimeupdate = () => cells.forEach(c => c.classList.toggle("on", v.currentTime >= +c.dataset.t && v.currentTime < +(c.dataset.end || 99)));
});

drawCurves();
})();
