"""Specimens for the brand book: each `<!--viz:NAME-->` in a chapter becomes one of these.

Values are the app's (file named in each comment). Colour that follows the space uses the book's
CSS variables, which book.js computes with SpaceTheme's own OKLCH maths.
"""
import html, json, os, re

H = os.path.dirname(os.path.abspath(__file__))
BRAND = os.path.dirname(H)
T = json.load(open(os.path.join(BRAND, "tokens.json")))
MARK_D = re.search(r'd="([^"]+)"', open(os.path.join(H, "assets/albor-mark.svg")).read()).group(1)
MARK_SMALL_D = re.search(r'd="([^"]+)"', open(os.path.join(H, "assets/albor-mark-small.svg")).read()).group(1)


def mark(size, color="currentColor", small=False, cls=""):
    d = MARK_SMALL_D if small else MARK_D
    return (f'<svg class="{cls}" viewBox="0 0 120 120" width="{size}" height="{size}" aria-hidden="true">'
            f'<path fill="{color}" fill-rule="evenodd" d="{d}"/></svg>')


def esc(s):
    return html.escape(s, quote=True)


# ---------------------------------------------------------------- identity
def v_mark_hero():
    return f'''<div class="spec mark-hero"><div class="mh-tile">{mark(220, "#EEB048")}</div>
<div class="mh-text"><div class="mh-wm">albor</div><p>Spanish for <em>dawn</em>: the first light. The mark is a sun whose
small rising sun and hill make it read as an A.</p></div></div>'''


def v_mark_construct():
    # The geometry from the logo brief, drawn over the master path (scaled: larger side 92 in 120).
    return f'''<div class="spec construct"><div class="grid g2">
<figure class="tile cx">
<svg viewBox="0 0 120 120" width="100%" class="cx-svg">
  <defs><pattern id="g6" width="6" height="6" patternUnits="userSpaceOnUse"><path d="M6 0H0V6" fill="none" stroke="currentColor" stroke-opacity=".08" stroke-width=".3"/></pattern></defs>
  <rect width="120" height="120" fill="url(#g6)"/>
  <path fill="#EEB048" fill-opacity=".9" fill-rule="evenodd" d="{MARK_D}"/>
  <g fill="none" stroke="var(--ink)" stroke-width=".35" stroke-dasharray="1.2 1.2" opacity=".75">
    <circle cx="60" cy="68.33" r="46"/>
    <line x1="10" y1="68.33" x2="110" y2="68.33"/><line x1="60" y1="16" x2="60" y2="118"/>
    <rect x="35.16" y="44.41" width="49.68" height="23.92"/>
    <circle cx="60" cy="140.55" r="52.9"/>
    <line x1="14" y1="114" x2="106" y2="114" stroke-dasharray="none"/><line x1="14" y1="112" x2="14" y2="116" stroke-dasharray="none"/><line x1="106" y1="112" x2="106" y2="116" stroke-dasharray="none"/>
  </g>
  <g font-size="3.4" fill="var(--ink2)" font-family="system-ui">
    <text x="88" y="26">disc R 50</text><text x="62" y="42.5">counter 54 × 26</text><text x="62" y="84.5">hill 1.15 R, top 0.42 R</text>
    <text x="16" y="111">larger side 92 of 120</text>
  </g>
</svg>
<figcaption class="cap">Construction on a centred grid (from the logo brief, round 11). Dashed: the sun disc (R 50, drawn at 0.92), its axes, the counter's box, and the hill circle whose top sits 0.42 R below the centre. Measured from the master path.</figcaption></figure>
<div class="grid" style="gap:10px">
  <div class="tile"><b>Master</b><small>48 px and up: app icon, new tab, About, onboarding.</small><div class="row-marks">{mark(96, "var(--ink)")}{mark(48, "var(--ink)")}</div></div>
  <div class="tile"><b>Small</b><small>24 px and below: a wider bar (23) and a smaller counter (23 × 23) so the A survives.</small>
    <div class="row-marks">{mark(24, "var(--ink)", True)}{mark(20, "var(--ink)", True)}{mark(16, "var(--ink)", True)}<span class="vs">vs master at 16 →</span>{mark(16, "var(--ink)")}</div></div>
  <div class="tile"><b>Clear space · proposed</b><small>The counter's height on every side. Not yet decided by the owner.</small>
    <div class="clear-demo"><div class="cd-box">{mark(72, "#EEB048")}</div></div></div>
</div></div></div>'''


def v_mark_contexts():
    hues = [25, 60, 95, 145, 195, 250, 290, 330]
    cells = "".join(f'<div class="ctx" data-h="{h}" style="--h:{h}"><div class="ctx-chrome"></div><div class="ctx-mark"></div><small>{h}°</small></div>' for h in hues)
    return f'''<div class="spec contexts"><div class="grid" style="grid-template-columns:repeat(8,1fr);gap:8px">{cells}</div>
<div class="grid g4" style="margin-top:14px">
  <div class="tile c-cream">{mark(56, "#EEB048")}<small>App icon · cream</small></div>
  <div class="tile c-private">{mark(56, "#EEB048")}<small>Private window · gold</small></div>
  <div class="tile c-night">{mark(56, "#F2B95A")}<small>Dark brand surface · night gold</small></div>
  <div class="tile c-ink">{mark(56, "#2A1C05")}<small>One colour · gold ink / print</small></div>
</div>
<p class="cap">Inside a window the mark takes the space colour, made readable against its chrome (<code>Surface.readable</code>, 3:1 for graphics). Each tile above runs the app's own maths for that hue.</p></div>
<script>addEventListener('DOMContentLoaded',()=>{{const f=()=>document.querySelectorAll('.ctx').forEach(c=>{{const h=+c.dataset.h,T=AlborTheme,C=AlborColor,dark=document.documentElement.dataset.theme==='dark';
const ch=T.chrome(h,.7,dark,.25+.75*.45),acc=T.accent(h,.7);c.querySelector('.ctx-chrome').style.background=C.css(ch);
c.querySelector('.ctx-mark').innerHTML=`{mark(44, "COLOR")}`.replace('COLOR',C.css(acc));}});f();document.addEventListener('space',f)}});</script>'''


ROUNDS = [
    ("r1-slot", "1", "Slot, Stones, Lid, Lantern, Still wave", "None. Too literal, not premium, no texture: “I like how Dia has texture.”"),
    ("r2-shift", "2", "Quarter, Shift, Seed, Petal, Lean", "Shift, but offset split circles are common."),
    ("r3-sidebar", "3", "Shift as a sidebar: floating, gap, joined", "“Doesn't work well as a logo: proportions, scalability.”"),
    ("r4-shift-bold", "4", "Shift bold, Shift soft, Quarter fan, Corner disc", "Then the name changed: Albor, Latin-Spanish for first light."),
    ("r5-seed", "5", "Seed of light, Leaning seed, Door light", "“Something more round or full of a shape.”"),
    ("r6-waking-orb", "6", "Opening seed, Waking orb, Glint", "“More towards what the word means.” Light at the horizon. No sharp edges."),
    ("r7-first-light", "7", "First light, Round world, Daybreak, Landscape", "The owner drew over Dia's icon: a disc, a cloud, a hill."),
    ("r8-sketch", "8", "The owner's sketch, refined", "The real idea: the blank middle should make it read as an A."),
    ("r9-dawn-a", "9", "Arch A, Tall A, Dawn A", "Dawn A, with a wider, rounder middle."),
    ("r10-wider-round", "10", "Wide round, Wider round, Big dome, Full shoulder", "Wider round: counter half-width 27, height 26."),
    ("r11-bar-21", "11", "Bar 18, 21, 24 and the small version", "Bar 21. Mark locked, 22 Nov 2026."),
]


def v_logo_rounds():
    cells = "".join(f'''<figure class="round{' final' if r[1]=='11' else ''}"><div class="rimg"><img src="assets/logo/{r[0]}.svg" alt=""></div>
<figcaption><i>Round {r[1]}</i><b>{esc(r[2])}</b><small>{esc(r[3])}</small></figcaption></figure>''' for r in ROUNDS)
    return f'''<div class="spec rounds wide"><div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(190px,1fr))">{cells}
<figure class="round"><div class="rimg"><img src="assets/logo/owner-sketch.png" alt=""></div><figcaption><i>Between 7 and 8</i><b>The owner's sketch</b><small>Drawn over Dia's icon. Round 8 refined it; round 9 found the A in it.</small></figcaption></figure>
</div><p class="cap">One mark shown per round (the one carried forward). All rounds, generators and sheets: <code>~/ebrowse/brand/logo/</code>, decisions in <code>brief.md</code>.</p></div>'''


def v_icon_finish():
    steps = [("icon-sharp", "Flat gold, sharp", "The locked mark, flat #EEB048."),
             ("paper-sun-rich", "Granulation", "Too many dark tones; “paper should never change the colour.”"),
             ("paper-sun-subtle", "Subtle grain", "Better, still blotchy."),
             ("paper-cold-press", "Cold-press paper", "The colour the owner liked."),
             ("paper-fine-tooth", "More tooth", "The texture the owner liked."),
             ("tooth-coldpress", "Final", "More tooth, cold-press colour. 22 Nov 2026.")]
    cells = "".join(f'<figure class="fin{" final" if s[0]=="tooth-coldpress" else ""}"><img src="assets/icon/{s[0]}.png" alt=""><figcaption><b>{s[1]}</b><small>{s[2]}</small></figcaption></figure>' for s in steps)
    return f'<div class="spec finish wide"><div class="grid g6">{cells}</div></div>'


def v_icon_anatomy():
    return '''<div class="spec anatomy"><div class="an-row">
<figure><div class="an-cell an-tile"></div><figcaption><b>1 · Tile</b><small>Solid fill, display-p3 0.984 0.973 0.940 (#FCF8EF). No texture.</small></figcaption></figure>
<i class="an-op">+</i>
<figure><div class="an-cell an-layer"><img src="assets/icon/dawn-layer.png" alt=""></div><figcaption><b>2 · Dawn.png</b><small>The watercolour sun on cold-press paper, scale 1.2, Liquid Glass on.</small></figcaption></figure>
<i class="an-op">+</i>
<figure><div class="an-cell an-tile an-sh"></div><figcaption><b>3 · Shadow</b><small>Neutral, 35%. Translucency off.</small></figcaption></figure>
<i class="an-op">=</i>
<figure><img class="an-final" src="assets/icon/tooth-coldpress.png" alt=""><figcaption><b>Albor.icon</b><small>Icon Composer; macOS 26 adds its glass. Small sizes use the flat mark (icon-small-flat).</small></figcaption></figure>
</div></div>'''


def v_debug_icon():
    return f'''<div class="spec"><div class="grid g4" style="align-items:center">
<div class="dbg-tile release"><img src="assets/icon/tooth-coldpress.png" alt=""><small>Albor</small></div>
<div class="dbg-tile debug"><div class="dbg-sq">{mark(70, "#EEB048")}</div><small>Albor Debug</small></div>
<div style="grid-column:span 2" class="cap">The Debug build is “Albor Debug”: the same gold mark on a tile fading from charcoal (display-p3 0.17 0.17 0.20) to purple (0.24 0.16 0.52), so the two are never confused in the Dock (Nook/AlborDebug.icon, 6 Dec 2026).</div></div></div>'''


def v_wordmark():
    return f'''<div class="spec wordmark"><div class="grid g2">
<div class="lockup l-cream">{mark(64, "#EEB048")}<span>albor</span></div>
<div class="lockup l-dark">{mark(64, "#F2B95A")}<span>albor</span></div>
<div class="lockup l-space">{mark(64, "var(--accent)")}<span>albor</span></div>
<div class="tile wm-spec"><div class="wm-big">albor</div><dl class="kv"><dt>Face</dt><dd>Comfortaa Bold (OFL, Nook/Fonts)</dd><dt>Case</dt><dd>always lowercase</dd>
<dt>Drawn by</dt><dd>AlborWordmark (AlborBrandViews.swift)</dd><dt>Kerning</dt><dd>−1% of the size</dd><dt>Not</dt><dd>SF Pro Rounded (Apple's licence)</dd></dl></div>
</div></div>'''


def v_misuse():
    items = [("dont", "Stretch or squash", "transform:scaleX(1.4)"), ("dont", "Outline", "outline"), ("dont", "Rotate", "transform:rotate(-18deg)"),
             ("dont", "Gradient in the mark", "grad"), ("dont", "Letters in its place", "letters"), ("dont", "Off-palette tile", "offpal")]
    cells = []
    for kind, label, how in items:
        if how == "outline":
            m = f'<svg viewBox="0 0 120 120" width="64" height="64"><path fill="none" stroke="#EEB048" stroke-width="3" fill-rule="evenodd" d="{MARK_D}"/></svg>'
        elif how == "grad":
            m = f'<svg viewBox="0 0 120 120" width="64" height="64"><defs><linearGradient id="bad" x1="0" x2="1"><stop stop-color="#a855f7"/><stop offset="1" stop-color="#ec4899"/></linearGradient></defs><path fill="url(#bad)" fill-rule="evenodd" d="{MARK_D}"/></svg>'
        elif how == "letters":
            m = '<span style="font:800 44px system-ui;color:#EEB048">A</span>'
        elif how == "offpal":
            m = f'<div style="background:#3b82f6;border-radius:14px;padding:6px">{mark(52, "#EEB048")}</div>'
        else:
            m = f'<div style="{how}">{mark(64, "#EEB048")}</div>'
        cells.append(f'<div class="{kind} mis"><div class="mis-m">{m}</div><b>✕</b> {label}</div>')
    return f'<div class="spec"><div class="grid g6">{"".join(cells)}</div></div>'


def v_intro_film():
    beats = [(0.0, 2.0, "Anticipation", "Darkness, then a first glint of gold on a paper edge."),
             (2.0, 8.0, "The journey", "The camera tracks back through the paper; near cards sweep past the lens."),
             (5.0, 12.0, "Sunrise", "The paper sun rises while the scene goes past; light and sound swell together."),
             (12.0, 13.9, "The hold", "The camera settles on the landscape, the sun at full glow."),
             (13.9, 15.4, "Dissolve", "The app holds the last frame, then dissolves it in place over 1.3 s from 14.0 s."),
             (15.4, 17.0, "Hand-off", "The sun settles onto the welcome screen's measured mark in 1.45 s.")]
    stills = [0.5, 3.5, 6.5, 8, 9.5, 11, 12.5, 13.9]
    sb = "".join(f'<div data-t="{a}" data-end="{b}"><i>{a:.1f}–{b:.1f} s</i><b>{t}</b><small>{d}</small></div>' for a, b, t, d in beats)
    st = "".join(f'<figure><img src="assets/intro/f-{s:g}.jpg" alt=""><figcaption>{s:g} s</figcaption></figure>' for s in stills)
    return f'''<div class="spec film wide"><video src="assets/intro/first-light.mp4" controls playsinline preload="metadata" poster="assets/intro/f-13.9.jpg"></video>
<div class="sb">{sb}</div><div class="strip">{st}</div>
<p class="cap">The shipping film: <code>App/Albor/AlborIntro.mov</code>, 1920 × 1080 HEVC, 17 s, with <code>AlborIntro.m4a</code> at 55% volume. Hand-off timing from <code>AlborIntroHandoff.swift</code>: hold 13.9 s, fade 14.0 s for 1.3 s, rise 15.4 s for 1.45 s. Plays once ever, before onboarding; can't be skipped; Reduce Motion gets a 1.2 s fade. Shown here at 960 px.</p></div>'''


# ---------------------------------------------------------------- colour
def swatch(c):
    if "gradient" in c:
        bg = f"linear-gradient(135deg,{','.join(c['gradient'])})"
        return f'<div class="tile sw"><div class="chip" style="background:{bg}"></div><b>{c["name"]}</b><small>{" → ".join(c["gradient"])}</small><small>{c["use"]}</small></div>'
    same = c["light"] == c["dark"]
    chip = (f'<div class="chip" style="background:{c["light"]}"></div>' if same else
            f'<div class="chip"><span style="background:{c["light"]}"></span><span style="background:{c["dark"]}"></span></div>')
    vals = c["light"] if same else f'{c["light"]} · {c["dark"]}'
    return f'<div class="tile sw">{chip}<b>{c["name"]}</b><small>{vals}</small><small>{c["use"]}</small></div>'


def v_colors(group):
    return f'<div class="spec"><div class="grid auto">{"".join(swatch(c) for c in T["colors"][group])}</div></div>'


def v_space_lab():
    return '''<div class="spec lab wide"><div class="lab-grid">
<div class="lab-ctl">
  <label>Hue <input name="h" type="range" min="0" max="359" value="250"></label>
  <label>Saturation <input name="s" type="range" min="0" max="100" value="70"></label>
  <label>Intensity <input name="i" type="range" min="0" max="100" value="45"></label>
  <label>Colours <select name="n"><option>1</option><option selected>2</option><option>3</option></select></label>
  <label>Wheel <select name="w"><option value="analogous">Analogous</option><option value="complementary">Complementary</option></select></label>
  <label>Mode <select name="m"><option value="auto">Auto</option><option value="light">Light</option><option value="dark">Dark</option></select></label>
  <label>Grain <input name="g" type="range" min="0" max="100" value="40"></label>
  <label class="chk"><input name="d" type="checkbox"> Inactive window</label>
  <div class="cap">Hues: <span data-out="hues"></span></div>
</div>
<div class="labwin">
  <div class="lw-grain"></div>
  <div class="lw-side">
    <div class="lw-lights"><i></i><i></i><i></i></div>
    <div class="lw-favs"><span></span><span class="sel"></span><span></span></div>
    <div class="lw-row sel">Albor brand system</div><div class="lw-row">Inbox</div><div class="lw-row">Design review</div>
    <div class="lw-space"><i></i><i class="on"></i><i></i></div>
  </div>
  <div class="lw-card"><div class="lw-bar"><span></span><span class="addr">albor.app</span></div>
    <div class="lw-page"><div class="lw-mark"></div><button class="lw-act">Main action</button></div></div>
</div>
<div class="lab-vals" data-out="vals"></div>
</div><p class="cap">SpaceTheme.resolve, live: strength = (0.25 + 0.75 × intensity) × (0.55 when the window is inactive); each colour becomes chrome at L 0.955 − 0.11 s (light) or 0.21 + 0.17 s (dark); one colour still draws a slight gradient (+0.025 / −0.02 L). Tiles: SpaceTheme.tileColors.</p></div>'''


def v_roles():
    roles = [("control", "var(--r-control)", "Soft filled control"), ("controlEdge", "var(--r-edge)", "Its hairline"),
             ("selection", "var(--selection)", "The chosen row"), ("fill", "var(--fill)", "Hover"), ("fillPressed", "var(--fill2)", "Pressed"),
             ("action", "var(--action)", "The main action"), ("accent", "var(--accent)", "Marks, dots, the loading light")]
    cells = "".join(f'<div class="tile role"><div class="chip" style="background:{v}"></div><b>{n}</b><small>{u}</small></div>' for n, v, u in roles)
    return f'<div class="spec roles" style="background:linear-gradient(135deg,var(--chrome),var(--chrome2))"><div class="grid auto">{cells}</div><p class="cap">Drawn on the book\'s current space colour (sidebar sliders).</p></div>'


def v_gradients():
    g = [
        ("Space chrome", "linear-gradient(135deg,var(--chrome),var(--chrome2))", "SpaceTheme stops along the theme's angle; default top-left → bottom-right"),
        ("Agent space", "linear-gradient(135deg,#FFB000,#FF5A1F,#E5177E)", "#FFB000 → #FF5A1F → #E5177E at 45% over the chrome"),
        ("Onboarding mesh", "ONBOARD", "3 × 3 mesh, centre point moved to (0.6, 0.45), lightest top left, grain 8%"),
        ("Sun", "linear-gradient(135deg,#EC7446 10%,#F4B04B 90%)", "Weather sun and the focus warm gradient"),
        ("Moon", "linear-gradient(135deg,#F6D9A0 10%,#FBEBC8 90%)", "Weather moon"),
        ("Rain, storm, snow", "linear-gradient(180deg,#7CC4FA,#2F84E6)", "Weather blue, top to bottom"),
        ("Dawn sky (intro, drawn)", "linear-gradient(180deg,rgb(36 23 61) 0%,rgb(115 51 82) 42%,rgb(245 153 82) 64%,rgb(92 41 31) 100%)", "Violet above, amber at the horizon (AlborIntro.swift)"),
        ("Night (intro, drawn)", "linear-gradient(180deg,rgb(5 8 18),rgb(13 18 41))", "Before the dawn"),
        ("Loading light", "LOADING", "The space colour, 15% at the ends, full from 12% to 88%"),
        ("Update chip", "UPDATE", "The space colour with soft light bands (18% toward white), one pair per 2 s"),
        ("Focus glow", "GLOW", "Three strokes: 120 pt at 22% blur 60 · 36 pt at 55% blur 24 · 3 pt accent at 60% blur 1.5"),
        ("AI tool glow (Nook)", "conic-gradient(#BC82F3,#C686FF,#8D9FFF,#F5B9EA,#FF6778,#FFBA71,#BC82F3)", "Nook's, not in the palette (see audit)"),
    ]
    def bg(v):
        if v == "ONBOARD":
            return ("background:radial-gradient(at 0% 0%,#6B8F72,transparent 60%),radial-gradient(at 50% 0%,#2C5242,transparent 60%),"
                    "radial-gradient(at 100% 0%,#1D3A2F,transparent 60%),radial-gradient(at 0% 50%,#2F5A47,transparent 60%),"
                    "radial-gradient(at 60% 45%,#23463A,transparent 60%),radial-gradient(at 100% 50%,#16302A,transparent 60%),"
                    "radial-gradient(at 0% 100%,#13261E,transparent 60%),radial-gradient(at 50% 100%,#0F1F19,transparent 60%),#0A1612")
        if v == "LOADING":
            return "background:linear-gradient(90deg,color-mix(in srgb,var(--accent) 15%,transparent),var(--accent) 12%,var(--accent) 88%,color-mix(in srgb,var(--accent) 15%,transparent))"
        if v == "UPDATE":
            return "background:repeating-linear-gradient(135deg,var(--action) 0 14px,color-mix(in srgb,var(--action),white 18%) 14px 28px)"
        if v == "GLOW":
            return "background:var(--surface);box-shadow:inset 0 0 60px 30px color-mix(in srgb,var(--accent) 35%,transparent),inset 0 0 0 1.5px color-mix(in srgb,var(--accent) 60%,transparent)"
        return f"background:{v}"
    cells = "".join(f'<div class="tile grd"><div class="gchip" style="{bg(v)}"></div><b>{n}</b><small>{u}</small></div>' for n, v, u in g)
    return f'<div class="spec wide"><div class="grid g4">{cells}</div></div>'


def v_contrast():
    return '''<div class="spec contrast"><div class="grid g4" id="ctr"></div><p class="cap">The main action's label for eight hues at saturation 0.7, computed live as the app does. Light: the action at L 0.55, white label (4.1:1 at worst). Dark: the action at L 0.64 laid 62% over the window, and the label is white unless black reads better (<code>Surface.action</code>, <code>onAction</code>).</p></div>
<script>addEventListener('DOMContentLoaded',()=>{const T=AlborTheme,C=AlborColor,el=document.getElementById('ctr');
const cell=(h,dark)=>{const f=T.actionFill(h,.7,dark),o=T.onAction(f);return `<span style="background:${C.css(f)};color:${C.css(o)}">${dark?'Dark':'Light'} ${C.contrast(o,f).toFixed(1)}</span>`};
el.innerHTML=[25,60,95,145,195,250,290,330].map(h=>`<div class="tile"><div class="ctr-pair">${cell(h,false)}${cell(h,true)}</div><small>${h}°</small></div>`).join('')})</script>'''


# ---------------------------------------------------------------- texture
def v_textures():
    tex = [("grain", "Grain", "Zigzag's grain tile, 1 texture px = 1 screen px; theme strength at the knob's end 0.18"),
           ("sand", "Sand", "Clumped speckle: noise blurred a little, pushed back to full contrast; 96 px"),
           ("denim", "Denim", "A diagonal twill: noise smeared along 45°; 300 px, 6 px repeat"),
           ("tweed", "Tweed", "A woven check: two 4 px stripe sets crossed, roughened; 128 px"),
           ("diamond", "Diamond", "A diamond weave tile"), ("linen", "Linen", "A linen weave tile")]
    cells = "".join(f'<div class="tile"><div class="texcell" style="--max:{.18 if k == "grain" else .4}"><i style="background-image:url(assets/texture/{k}.png)"></i></div><b>{n}</b><small>{d}</small></div>' for k, n, d in tex)
    return f'''<div class="spec texlab wide"><label class="cap" style="display:flex;gap:10px;align-items:center">Strength <input type="range" min="0" max="100" value="60" style="width:200px;accent-color:var(--accent)"></label>
<div class="grid g3" style="margin-top:12px">{cells}</div>
<p class="cap">Each tile is turned into light and dark specks around its own average brightness (FilmGrain.swift), so it adds texture without greying the space colour. Shown here over the book's space colour; the app draws grain at 2 texture px per point on Retina for the weaves.</p></div>'''


def v_paper():
    return '''<div class="spec wide"><div class="grid g2">
<div class="tile paper-nt"><div class="pnt-mark"></div><div class="pnt-field">Search or enter address</div><div class="pnt-wm"></div><small class="pnt-cap">New tab: paper grain, the mark in the space colour, a faint big mark bleeding off the bottom right (#888 at 6% light, black 22% dark)</small></div>
<div class="tile"><img src="assets/texture/paper.png" style="width:100%;border-radius:10px;image-rendering:auto" alt=""><b>AlborPaper</b><small>The new tab's paper texture (Assets.xcassets/AlborPaper), multiplied over the page at low strength.</small></div>
</div></div>'''


def v_intro_paper():
    light = [("back", "#E6DED2"), ("sky", "#EDE6DB"), ("cloud", "#FFFDF9"), ("hill 1", "#E9E1D5"), ("hill 2", "#F1EBE2"), ("hill 3", "#FFFDF9"), ("ground", "#D9D0C3")]
    dark = [("back", "#141210"), ("sky", "#221F1C"), ("cloud", "#3A352F"), ("hill 1", "#24211D"), ("hill 2", "#2C2925"), ("hill 3", "#37332E"), ("ground", "#0C0B0A")]
    row = lambda xs: "".join(f'<div class="ip"><span style="background:{c}"></span><small>{n}<br><code>{c}</code></small></div>' for n, c in xs)
    return f'''<div class="spec"><h4 style="margin-top:0">Light</h4><div class="ipr">{row(light)}</div><h4>Dark</h4><div class="ipr">{row(dark)}</div>
<p class="cap">The paper scene's tones (AlborIntro.swift, the paper layers), stepping lighter toward the viewer so depth reads as tone. The sun warms them as it rises: lit by up to 32% (light) / 55% (dark) toward gold; backlit layers fall toward umber #2E2119 / #120C09. These are the last warm neutrals in Albor (see audit).</p></div>'''


# ---------------------------------------------------------------- glass
def v_materials():
    return '''<div class="spec"><div class="grid g3 mats">
<div class="tile mat-flat"><div class="m-demo"><div class="m-card">Page card</div></div><b>Flat</b><small>Content. The plain surface and a hairline.</small></div>
<div class="tile mat-well"><div class="m-demo"><div class="well"><i></i><i></i><i></i></div></div><b>Well</b><small>A fixed home for 2+ controls, cut into the chrome. Fill black 7% / 28%, inner shadow 1 pt, 0.5 hairline, lit lower lip.</small></div>
<div class="tile mat-glass"><div class="m-demo busy"><div class="m-glass">Floating</div></div><b>Glass</b><small>Anything temporary that floats above. Liquid Glass on macOS 26.</small></div>
</div></div>'''


def v_glass_jobs():
    return '''<div class="spec wide"><div class="grid g4 gj">
<div class="tile"><div class="gj-stage busy"><div class="g-toast"><span>✓</span> Link copied</div></div><b>Clear glass + scrim</b><small>Toasts: clear Liquid Glass, white 62% / black 60% scrim under the words (≥ 4.5:1 on any page)</small></div>
<div class="tile"><div class="gj-stage busy"><div class="g-panel"><div class="g-notch"></div>Site menu</div></div><b>Regular glass, notched</b><small>Toolbar panels: the notch is part of the same outline, so the glass flows into it</small></div>
<div class="tile"><div class="gj-stage busy"><div class="g-thick">Go back <span>⌘[</span></div></div><b>Thick material</b><small>The solid sidebar over the page, toasts before macOS 26</small></div>
<div class="tile"><div class="gj-stage busy"><div class="g-tab">● Selected tab</div></div><b>Interactive glass</b><small>The tab you're on (Settings › Appearance › Liquid Glass tab, on by default)</small></div>
</div><p class="cap">Approximated with CSS backdrop filters over a busy page. The glass is a layer behind the words, never their container, so text keeps plain appearance colours.</p></div>'''


def v_window_glass():
    return '''<div class="spec wglass"><div class="grid g2" style="align-items:center">
<div class="wg-desk busy"><div class="wg-win"><div class="wg-chrome"></div><div class="wg-card"></div></div></div>
<div><label class="cap">Transparency (albor.glass.clear) <input type="range" min="0" max="100" value="30" oninput="this.closest('.wglass').style.setProperty('--clear',this.value/100)"></label>
<dl class="kv" style="margin-top:12px"><dt>Plain space</dt><dd>chrome × (0.92 − 0.82 × clear) over the blurred desktop</dd>
<dt>Themed space</dt><dd>theme × (0.10 + 0.88 × intensity)</dd><dt>Blur</dt><dd>NSVisualEffectView .underWindowBackground, or NSGlassEffectView (Liquid)</dd>
<dt>Grain</dt><dd>albor.glass.grain × 0.4</dd><dt>Inactive</dt><dd>flat grey (the material's own dimming)</dd><dt>Reduce Transparency</dt><dd>solid</dd></dl></div></div></div>'''


def v_elevation():
    lv = [("Flat", "none"), ("Raised", "0 1px 2px rgba(0,0,0,.05), 0 0 0 .5px var(--hair)"), ("Page", "0 2px 6px rgba(0,0,0,.2), 0 0 1px rgba(0,0,0,.08)"),
          ("Floating", "0 12px 32px rgba(0,0,0,.16), 0 0 0 .5px var(--hair)"), ("Popup", "0 -6px 18px rgba(0,0,0,.18), 0 0 0 .5px var(--hair)"), ("Tab lift", "0 3px 8px rgba(0,0,0,.2)")]
    return '<div class="spec elev"><div class="grid g6">' + "".join(f'<div class="ev"><div style="box-shadow:{s}"></div><small>{n}</small></div>' for n, s in lv) + '</div></div>'


# ---------------------------------------------------------------- motion
def v_motion_tokens():
    cards = []
    for m in T["motion"]:
        if m["kind"] == "spring":
            curve = f'<canvas data-spring="{m["response"]},{m["damping"]}"></canvas>'
            spec = f'response {m["response"]} · damping {m["damping"]}'
        else:
            curve = '<canvas class="flat"></canvas>'
            spec = f'{m.get("ease","ease-out")} {m["duration"]} s'
        cards.append(f'''<button class="mo" data-kind="{m["kind"]}" data-dur="{m.get("duration",0)}" data-resp="{m.get("response",0)}" data-damp="{m.get("damping",1)}" data-ease="{m.get("ease","")}">
<div class="mstage"><div class="dot"></div></div>{curve}<b>{m["name"]}</b><small>{spec}</small><small>{m["use"]}</small></button>''')
    return f'<div class="spec motiontok wide"><div class="grid g4">{"".join(cards)}</div><p class="cap">Click a card to play it. Curves are drawn from the same spring maths the app uses (dashed line = rest).</p></div>'


def v_demo_toast():
    return '''<div class="spec demo" data-demo="toast"><div class="stage dstage busy" style="height:150px"><div class="d-toolbar"></div>
<div class="toast"><span class="t-ic">✓</span><span><b>Link copied</b><small>albor.app/brand</small></span><span class="t-act">Undo</span></div></div>
<dl class="kv"><dt>In</dt><dd>Spring(response 0.30, damping 0.86): rise 14, blur 6 → 0, scale 0.96 → 1 from the top, fade</dd><dt>Out</dt><dd>Spring(0.26, 0.96), the same path back</dd>
<dt>Shape</dt><dd>r16, 44 tall, action 28 tall r8 (concentric across 8), max 380 wide</dd><dt>Stack</dt><dd>3 at most, newest on top, 6 apart, 8 under the toolbar</dd><dt>Stay</dt><dd>4 s with an action, 2.5 s without; hover pauses</dd></dl></div>'''


def v_demo_popup():
    return '''<div class="spec demo" data-demo="popup"><div class="stage dstage" style="height:300px"><div class="d-toolbar"><span class="pbtn"></span></div>
<div class="pcard"><div class="pc-head"></div><div class="pc-l"></div><div class="pc-l s"></div><div class="pc-l"></div></div></div>
<dl class="kv"><dt>Open</dt><dd>CASpringAnimation(perceptualDuration 0.5, bounce 0.12): the whole panel scaled onto the button and cropped to its shape</dd>
<dt>Corners</dt><dd>button radius ÷ scale → 20, so they stay round all the way</dd><dt>Motion blur</dt><dd>CIGaussianBlur keyframes 0, 9, 3, 0 at 0, 0.22, 0.6, 1 (peaks early, clear before rest)</dd>
<dt>Close</dt><dd>perceptualDuration 0.38, bounce 0, back into the button</dd><dt>Status</dt><dd>built 19 Dec 2026, not yet approved live</dd></dl></div>'''


def v_demo_loading():
    return '''<div class="spec demo" data-demo="loading"><div class="stage dstage" style="height:120px;background:linear-gradient(180deg,var(--chrome),var(--chrome2))">
<div class="ld-card"><div class="lens"></div></div></div>
<div class="grid g4 beats"><div><i>1 · grow</i>Spring(0.55, 1) to 0.06 + 0.80 × (1 − (1 − p)²) of the width; never past 86% while loading</div>
<div><i>2 · wait</i>Past 70%: breathes, a 1.1 s sine on glow and brightness</div><div><i>3 · held breath</i>0.13 s ease-out: draws in 6%, thins to 1.75, dims (140 ms)</div>
<div><i>4 · climax</i>Rush to both edges, cubic(0.6, 0, 0.9, 0.55) 0.3 s; swell to 3.5 and flash; release cubic(0.2, 0.7, 0.3, 1) 0.6 s, fading where it is</div></div>
<p class="cap">“It must have a climax” (owner, 4 Dec 2026). A lens of light on the page card's top edge, thinning to points over 22% at each end, in the space colour (readable to 3:1 against the chrome). A failed load just fades.</p></div>'''


def v_demo_glow():
    return '''<div class="spec demo" data-demo="glow"><div class="stage dstage busy" style="height:200px"><div class="glowframe"></div></div>
<p class="cap">When a focus phase ends: two breaths (rise 0.72 s and fall to 15% over 0.88 s, both cubic(0.4, 0, 0.2, 1)), then a 1.2 s ease-out. Three strokes on the screen's edge: 120 pt at 22% blurred 60, 36 pt at 55% blurred 24, a 3 pt accent line at 60% blurred 1.5. Clicks pass through. Reduce Motion: one 1.4 s fade in and out.</p></div>'''


def v_demo_panel():
    return '''<div class="spec demo" data-demo="panel"><div class="stage dstage busy" style="height:260px"><div class="d-toolbar"><span class="nbtn"></span></div>
<div class="notchpanel"><div class="np-notch"></div><div class="np-row"></div><div class="np-row"></div><div class="np-row s"></div></div></div>
<p class="cap">Toolbar panels grow out of their button: scale 0.88 → 1 about its arrow, Spring(0.3, 0.86); closing Spring(0.25, 1). Regular Liquid Glass, r16, 300 wide, notch 18 × 8, 10 under the button.</p></div>'''


def v_demo_tooltip():
    btns = "".join(f'<span class="tipbtn">{i}<span class="tip">{t} <em>{k}</em></span></span>' for i, t, k in [("‹", "Go back", "⌘["), ("›", "Go forward", "⌘]"), ("↻", "Reload", "⌘R"), ("☰", "Site menu", "")])
    return f'''<div class="spec"><div class="stage dstage" style="height:120px"><div class="d-toolbar tips">{btns}</div></div>
<p class="cap">Hover a button and wait: 0.8 s the first time (owner, 6 Dec: 0.5 felt too quick). Move to the next within 0.8 s and it shows at once, as macOS and Dia do. 26 tall, r8, 6 under the control, the shortcut at 60%.</p></div>'''


def v_demo_tabcard():
    rows = [("Albor brand system", "albor.app"), ("Inbox (3)", "mail.example.com"), ("Design review", "docs.example.com"), ("Weather", "weather.example.com")]
    r = "".join(f'<div class="trow" data-title="{t}" data-host="{h}"><i></i>{t}</div>' for t, h in rows)
    return f'''<div class="spec tabcard-demo"><div class="stage dstage" style="height:260px;background:linear-gradient(135deg,var(--chrome),var(--chrome2))">
<div class="tc-side">{r}</div><div class="tcard"><div class="tthumb"></div><div class="tt"></div><div class="th"></div><div class="tbtns"><i></i><i></i><i></i><i></i></div></div></div>
<p class="cap">Rest the pointer on a tab: the card shows after 0.6 s, moves to the next tab in 0.15 s, and waits 0.2 s for you to travel into it. 260 wide, r16, an 8 inset to a 150-tall thumbnail (r8), four 32 buttons (r8). Fades and scales from 0.97 on the quick curve.</p></div>'''


def v_demo_wave():
    return '''<div class="spec"><div class="stage dstage" style="height:90px;display:grid;place-items:center;cursor:pointer;background:linear-gradient(135deg,var(--chrome),var(--chrome2))">
<svg class="wave" viewBox="0 0 300 20" width="300" height="20"><path fill="none" stroke="var(--ink3)" stroke-width="1"/></svg></div>
<p class="cap">Click it. The space separator is its own progress indicator: while the organiser works the rule ripples (amplitude 3, wavelength 56, one cycle per 1.6 s) and settles on smooth 0.6 s. Reduce Motion shows a spinner instead.</p></div>'''


def v_demo_update():
    return '''<div class="spec demo" data-demo="update"><div class="stage dstage" style="height:110px;display:grid;place-items:center"><div class="upchip"><span class="up-t">Update available</span><span class="up-b">Restart to update</span></div></div>
<p class="cap">Nook's update card, kept and recoloured: the space colour with soft light bands (18% toward white) that move one band pair every 2 s and repeat seamlessly. Hover: the title slides up 25 and the button scales in from 0.8 on the snappy spring.</p></div>'''


def v_demo_zen():
    return '''<div class="spec"><div class="stage dstage" style="height:90px;display:grid;place-items:center"><div class="zen">
<span class="z"><i>●</i><b>⌂</b></span><span class="z cur"><i>●</i><b>★</b></span><span class="z"><i>●</i><b>✎</b></span><span class="z"><i>●</i><b>♫</b></span><span class="z"><i>●</i><b>☾</b></span></div></div>
<p class="cap">The space bar exactly as Zen draws it (owner, 12 Dec): only the hovered space shows its icon (scales from 0 and fades in, 150 ms ease-in-out); every other space is a 4 pt dot; spaces neither current nor hovered sit at 70% in greyscale (200 ms). 13 pt icons, 17 pt pitch.</p></div>'''


def v_demo_tabs():
    return '''<div class="spec"><div class="stage dstage" style="height:170px;padding:16px;background:linear-gradient(135deg,var(--chrome),var(--chrome2))"><div class="tabs-demo">
<div class="tb sel">Albor brand system</div><div class="tb">Inbox</div><div class="tb">Design review</div><div class="tb drag">Dragging…</div></div></div>
<p class="cap">Press a tab: it sinks to 0.985. Dragging lifts it to 1.025 at 96% with a shadow (black 20%, radius 8, y 3). Rows reorder on ease-out 0.10 s and close on 0.20 s; a rename blurs in on the spring; a page changing its own title swaps without motion.</p></div>'''


def v_icon_gallery():
    import icons
    specs = icons.load()
    cells = "".join(f'<div class="ic"><span data-icon="{s["name"]}" data-size="40"></span><small>{s["name"]}</small><code>{s["lucide"].replace(" (lucide)","")}</code></div>' for s in specs)
    return f'''<div class="spec icons wide"><div class="ic-bar"><button class="replay icon-play-all" style="position:static">Play all</button><span class="cap">Click any icon. {len(specs)} icons, from the app's own table. 48 of them have no motion; the rest play once.</span></div>
<div class="icgrid">{cells}</div></div>'''


def v_icon_filled():
    import icons
    names = ["notes", "library", "bookmark", "folderClosed", "lock", "mic", "pin", "download"]
    have = {s["name"] for s in icons.load()}
    row = lambda filled: "".join(f'<div class="ic"><span data-icon="{n}" data-size="36" data-filled="{1 if filled else 0}"></span><small>{n}</small></div>' for n in names if n in have)
    return f'''<div class="spec"><h4 style="margin-top:0">Line (rest)</h4><div class="icgrid">{row(False)}</div><h4>Filled (selected)</h4><div class="icgrid">{row(True)}</div>
<p class="cap">Selected icons fill Apple-style: the outer shape solid, details inside cut out as holes (roles <code>solid</code> and <code>hole</code> in the icon table).</p></div>'''


def v_icon_strokes():
    import icons
    names = ["back", "reload", "sidebar", "search", "notes", "download"]
    row = lambda w: "".join(f'<div class="ic"><span data-icon="{n}" data-size="48" data-stroke="{w}"></span></div>' for n in names)
    return f'''<div class="spec"><div class="grid g2"><div><h4 style="margin-top:0">Stroke 2 · Lucide's own (1.33 pt at 16 pt)</h4><div class="icgrid">{row(2)}</div></div>
<div><h4 style="margin-top:0">Stroke 1.5 · the toolbar and edge chip (1.0 pt)</h4><div class="icgrid">{row(1.5)}</div></div></div></div>'''


def v_weather():
    kinds = [("sun", "Clear"), ("partly", "Partly cloudy"), ("cloudy", "Cloudy"), ("rain", "Rain"), ("storm", "Storm"), ("snow", "Snow"), ("fog", "Fog"), ("moon", "Clear night"), ("nightcloud", "Cloudy night")]
    l = "".join(f'<figure><span data-weather="{k}" data-size="80" data-dark="0"></span><figcaption>{n}</figcaption></figure>' for k, n in kinds)
    d = "".join(f'<figure><span data-weather="{k}" data-size="80" data-dark="1"></span><figcaption>{n}</figcaption></figure>' for k, n in kinds)
    s = "".join(f'<span data-weather="{k}" data-size="20" data-dark="0"></span>' for k, _ in kinds)
    return f'''<div class="spec weather wide"><div class="wx light">{l}</div><div class="wx dark">{d}</div><div class="wx small">{s}<small>20 px</small></div>
<p class="cap">The approved weather set (owner, 6 Dec 2026), drawn by the sketch's own code: frosted clouds that blur what's behind, a soft shadow, a white top rim. Sun #EC7446 → #F4B04B, moon #F6D9A0 → #FBEBC8, rain, storm and snow #7CC4FA → #2F84E6.</p></div>'''


# ---------------------------------------------------------------- type
def v_type():
    rows = "".join(f'<div class="ty"><code>{n}</code><span class="meta">{s} / {w}</span><span style="font-size:{s}px;font-weight:{w}">Light, not paint</span></div>' for n, s, w in T["type"])
    return f'<div class="spec typescale">{rows}</div>'


def v_numbers():
    return '''<div class="spec"><div class="grid g4 nums">
<div class="tile"><span class="rn" style="font-size:46px">9:41</span><small>Time · SF Pro Rounded Light 46</small></div>
<div class="tile"><span class="rn" style="font-size:46px">21°</span><small>Temperature · 46</small></div>
<div class="tile"><span class="rn" style="font-size:28px;font-weight:400">24:59</span><small>Timer, countdown · Regular 28, monospaced digits</small></div>
<div class="tile"><span class="rn" style="font-size:56px">12</span><small>Large widget · 40 / 44 / 56</small></div></div>
<p class="cap">Numbers that are the content (time, temperature, timers) are SF Pro Rounded: Light above 40 pt, Regular at 40 and under. Everything else is SF Pro. Captions 12 / 500 secondary.</p></div>'''


# ---------------------------------------------------------------- layout
def v_frame():
    return '''<div class="spec frame wide"><svg viewBox="0 0 900 520" width="100%" class="frame-svg">
<rect x="0" y="0" width="900" height="520" rx="17" fill="var(--chrome)"/>
<g class="fs-side"><circle cx="24" cy="26" r="6" fill="#ff5f57"/><circle cx="44" cy="26" r="6" fill="#febc2e"/><circle cx="64" cy="26" r="6" fill="#28c840"/>
<rect x="12" y="49" width="64" height="41" rx="12" fill="var(--fill2)"/><rect x="82" y="49" width="64" height="41" rx="12" fill="var(--selection)"/><rect x="152" y="49" width="64" height="41" rx="12" fill="var(--fill2)"/>
<rect x="6" y="110" width="212" height="36" rx="12" fill="var(--selection)"/><rect x="6" y="148" width="212" height="36" rx="12" fill="none"/>
<text x="20" y="133" class="fs-t">Selected tab</text><text x="20" y="171" class="fs-t">Tab</text><text x="20" y="209" class="fs-t">Tab</text></g>
<rect x="230" y="6" width="664" height="508" rx="11" fill="var(--surface)" stroke="var(--hair)"/>
<rect x="234" y="10" width="656" height="32" rx="16" fill="none"/>
<rect x="238" y="10" width="76" height="32" rx="16" fill="var(--fill2)"/><rect x="320" y="10" width="420" height="32" rx="16" fill="var(--fill)"/>
<g class="dim"><line x1="0" y1="480" x2="6" y2="480"/><text x="2" y="472">6</text>
<line x1="224" y1="300" x2="230" y2="300"/><text x="221" y="292">6</text>
<line x1="880" y1="0" x2="880" y2="6"/><text x="884" y="7">6</text>
<line x1="230" y1="60" x2="894" y2="60" stroke-dasharray="3 3"/><text x="540" y="56">toolbar 40 · controls 32, 4 from every edge · capsule ends</text>
<line x1="6" y1="100" x2="6" y2="220"/><text x="10" y="236">inset 6</text>
<text x="20" y="104">favourites 41, 6 apart</text><text x="560" y="300">page card r 11 (17 − 6)</text>
<line x1="0" y1="49" x2="12" y2="49" stroke-dasharray="2 2"/><text x="84" y="45">content top 49</text></g>
</svg><p class="cap">The one-card layout (spacing plan §9, Dia's measurements adopted 12 Dec 2026): every first-level card 6 from the window and its neighbours; the toolbar is the top 40 of the page card.</p></div>'''


def v_newtab_layouts():
    return '''<div class="spec"><div class="grid g3 ntl">
<div class="tile"><div class="ntl-p q"><i class="t"></i><i class="f"></i><i class="w1"></i><i class="w2"></i><i class="w3"></i><i class="d"></i></div><b>Quiet</b><small>The field alone in the middle (centre at 46%); the time top left, widgets in the other corners (40 from the sides, 34 top, 64 bottom); favourites in a dock.</small></div>
<div class="tile"><div class="ntl-p c"><i class="g"></i><i class="f"></i><i class="fav"></i><i class="col"></i></div><b>Columns</b><small>Greeting, field and favourites from 9% in and 22% down; widgets in a column at 66%, 25% wide, hairlines between. Pages under 860 fall back to quiet.</small></div>
<div class="tile"><div class="ntl-p l"><i class="big"></i><i class="f"></i><i class="row"></i><i class="d"></i></div><b>Lock</b><small>The time large at the top, the field under it, widgets in one row; centred 4% above the middle of the room over the dock.</small></div>
</div></div>'''


def v_spacing():
    return '<div class="spec spacing">' + "".join(f'<div class="sp"><div style="width:{v*5}px"></div><code>{v}</code></div>' for v in T["spacing"]) + '<p class="cap">Bars at 5×.</p></div>'


def v_radius():
    return '<div class="spec radii">' + "".join(f'<div class="rad"><div style="border-radius:{r}px"></div><b>{n}</b><small>{r}</small></div>' for n, r in T["radius"]) + '</div>'


def v_concentric():
    return '''<div class="spec"><div class="grid g3 conc">
<div class="tile"><div class="cc" style="--r:17px;--i:6px"><div></div></div><b>Window 17 → inset 6 → 11</b><small>The page card in the window</small></div>
<div class="tile"><div class="cc" style="--r:16px;--i:8px"><div></div></div><b>Toast 16 → inset 8 → 8</b><small>The toast's action</small></div>
<div class="tile"><div class="cc" style="--r:16px;--i:6px"><div></div></div><b>Chip 16 → inset 6 → 10</b><small>The edge chip's top button</small></div>
</div><p class="cap">Inner radius = outer radius − inset. Continuous (G2) corners on every rounded rectangle; circular (G1) only for circles and capsules.</p></div>'''


# ---------------------------------------------------------------- components
def v_comp_tabs():
    return '''<div class="spec comp" style="background:linear-gradient(135deg,var(--chrome),var(--chrome2))"><div class="grid g3">
<div class="cstate"><div class="ctab">Rest</div><small>clear</small></div><div class="cstate"><div class="ctab hov">Hover</div><small>fill 4.5%</small></div>
<div class="cstate"><div class="ctab sel">Selected</div><small>selection: white 72% / 14%, or Liquid Glass</small></div>
<div class="cstate"><div class="ctab sel press">Pressed</div><small>scale 0.985</small></div><div class="cstate"><div class="ctab asleep">Asleep</div><small>only the icon fades, to 55%</small></div>
<div class="cstate"><div class="ctab sel dim">Inactive window</div><small>chrome tint halved</small></div></div>
<p class="cap">36 tall (Roomier 38), r12, 2 apart, favicon 16, title 13 regular, hover-only close button 20.</p></div>'''


def v_comp_favs():
    return '''<div class="spec comp" style="background:linear-gradient(135deg,var(--chrome),var(--chrome2))"><div class="grid g4">
<div class="cstate"><div class="cfav"><i style="--c:#e25f55"></i></div><small>Rest · tile fill</small></div>
<div class="cstate"><div class="cfav hov"><i style="--c:#47a6a4"></i></div><small>Hover · a lighter fill</small></div>
<div class="cstate"><div class="cfav sel"><i style="--c:#5589ea"></i></div><small>Selected · white 80% / 30%, the site's glow and a 2 pt edge</small></div>
<div class="cstate"><div class="cfav sel dim"><i style="--c:#9878de"></i></div><small>Inactive · halved, no glow</small></div></div>
<p class="cap">41 tall, 6 apart, three to a row at 224 wide. Only the open tile glows with its site's colour (its icon, blurred to a quarter of the tile).</p></div>'''


def v_comp_buttons():
    return '''<div class="spec comp"><div class="grid g4">
<div class="cstate"><button class="b-pri">Continue</button><small>Main action</small></div><div class="cstate"><button class="b-pri hov">Continue</button><small>Hover</small></div>
<div class="cstate"><button class="b-pri prs">Continue</button><small>Pressed · 85%, 0.98</small></div><div class="cstate"><button class="b-pri" disabled>Continue</button><small>Disabled · 45%</small></div>
<div class="cstate"><button class="b-sec">Not now</button><small>Secondary</small></div><div class="cstate"><button class="b-sec hov">Not now</button><small>Hover · fill</small></div>
<div class="cstate"><button class="b-sec prs">Not now</button><small>Pressed · fillPressed</small></div><div class="cstate"><div class="b-switch"><i></i></div><small>Switch · 18 knob, shadow 18%</small></div>
</div><p class="cap">36 tall, r14 (control), 16 side padding, label 13 semibold (main) / medium (secondary). The main action is the space's action colour with white or black, whichever reads.</p></div>'''


def v_comp_toolbar():
    return '''<div class="spec comp"><div class="tbar-demo"><div class="well lights"><i></i><i></i><i></i></div><span class="tb-i">‹</span><span class="tb-i">›</span><span class="tb-i">↻</span>
<div class="addr-pill"><span class="lk">⌂</span>albor.app/brand</div><span class="tb-i">⋯</span><div class="upchip open mini"><span class="up-b">Update</span></div></div>
<p class="cap">The toolbar: 40 tall, its 32 controls r12, 4 from every edge and 4 apart. Only the window buttons sit in a well; the address is text on the bar at rest and a field on focus; back and forward show only when they can be used (12 Dec 2026).</p></div>'''


def v_comp_overlays():
    return '''<div class="spec comp wide"><div class="grid g3">
<div class="tile"><div class="ov-stage busy"><div class="toast static"><span class="t-ic">✓</span><span><b>Saved to bookmarks</b></span><span class="t-act">Edit</span></div></div><b>Toast</b><small>r16 · 44 · clear glass + scrim</small></div>
<div class="tile"><div class="ov-stage busy"><div class="g-thick">Site menu</div></div><b>Tooltip</b><small>26 · r8 · thick material · system shadow</small></div>
<div class="tile"><div class="ov-stage busy"><div class="notchpanel static"><div class="np-notch"></div><div class="np-row"></div><div class="np-row s"></div></div></div><b>Toolbar panel</b><small>r16 · 300 · arrow 32 × 10.65</small></div>
<div class="tile"><div class="ov-stage" style="background:var(--win)"><div class="echip"><i></i><i></i><i></i></div></div><b>Edge chip</b><small>Regular glass, r16, 28 buttons, top button r10</small></div>
<div class="tile"><div class="ov-stage" style="background:var(--win)"><div class="pcard static"><div class="pc-head"></div><div class="pc-l"></div><div class="pc-l s"></div></div></div><b>Extension popup</b><small>r20 · 0.5 hairline 12% · 8 from the button</small></div>
<div class="tile"><div class="ov-stage" style="background:var(--win)"><svg viewBox="0 0 40 200" height="150"><path d="M20 0C20 12 20.75 24 20.75 36L20.75 164C20.75 176 20 188 20 200C20 188 19.25 176 19.25 164L19.25 36C19.25 24 20 12 20 0Z" fill="var(--ink2)"/></svg></div><b>Resize line</b><small>1.5 pt, tapers over 18% at each end, fades over 12%</small></div>
</div></div>'''


def v_comp_widgets():
    return '''<div class="spec comp wide paperwidgets"><div class="grid g4">
<div class="pw"><small>Tuesday</small><span class="rn" style="font-size:46px">9:41</span></div>
<div class="pw"><small>Lisbon</small><div style="display:flex;align-items:center;gap:8px"><span data-weather="partly" data-size="40"></span><span class="rn" style="font-size:46px">21°</span></div>
<div class="fc"><span>Wed<b>19°</b></span><span>Thu<b>22°</b></span><span>Fri<b>18°</b></span></div></div>
<div class="pw"><small>Focus</small><div style="display:flex;align-items:center;gap:12px"><svg width="40" height="40" viewBox="0 0 40 40"><circle cx="20" cy="20" r="18.5" fill="none" stroke="var(--fill2)" stroke-width="3"/><circle cx="20" cy="20" r="18.5" fill="none" stroke="var(--accent)" stroke-width="3" stroke-dasharray="80 200" transform="rotate(-90 20 20)" stroke-linecap="round"/></svg><span class="rn" style="font-size:28px">18:20</span></div></div>
<div class="pw"><small>Next</small><div style="display:flex;gap:10px;align-items:center"><i class="mbar"></i><span><b>Design review</b><br><small>10:30 · 30 min</small></span></div></div>
</div><p class="cap">Paper widgets (owner, 6 Dec 2026): no cards, type and line art in the page's ink, the space colour only for what's live (the timer's ring, the next meeting's bar 3 × 30, today's high). Ring 40 with a 3 line.</p></div>'''


def v_audit_counts():
    rows = [("AlborIcon uses", 69, 167), ("Drawn SF Symbols", 137, 91), ("Font sizes typed in", 172, 154), ("Literal colours", 115, 114),
            ("Literal animations", 65, 45), ("Literal radii", 57, 60), ("Shadows in place", 32, 34)]
    mx = 172
    return '<div class="spec audit"><div class="ab">' + "".join(
        f'<div class="abr"><span>{n}</span><i style="width:{now/mx*100:.0f}%"></i><b>{now}</b><small>was {was}</small></div>' for n, was, now in rows) + '</div></div>'


def v_inventory():
    txt = open(os.path.join(BRAND, "audit/motion-inventory.txt"), encoding="utf-8").read()
    files = re.findall(r"^## (.+?) \((\d+)\)$", txt, re.M)
    rows = "".join(f"<tr><td><code>{esc(f)}</code></td><td>{n}</td></tr>" for f, n in sorted(files, key=lambda x: -int(x[1])))
    total = sum(int(n) for _, n in files)
    return f'<details class="spec"><summary><b>All {total} animation sites in {len(files)} files, 25 Dec 2026</b> (open)</summary><div class="tw" style="max-height:420px;overflow:auto"><table><thead><tr><th>File</th><th>Sites</th></tr></thead><tbody>{rows}</tbody></table></div><p class="cap">Every line, with the comment that explains it: <code>audit/motion-inventory.txt</code>. Not counted: the original code of the AI panel (<code>vendor/YabOriginal</code>).</p></details>'


# ---------------------------------------------------------------- AI
_orb_n = 0


def orb(state, small=False):
    """The approved orb sheet's markup (docs/albor/design/header-obsidian.html)."""
    global _orb_n
    _orb_n += 1
    n, g = _orb_n, json.load(open(os.path.join(H, "assets/orb-mark.json")))

    def cloud(cls, seed, freq):
        i = f"obc{n}{cls}"
        return (f'<svg class="cloud {cls}" viewBox="0 0 300 300" preserveAspectRatio="none"><filter id="{i}"><feTurbulence type="fractalNoise" baseFrequency="{freq}" numOctaves="4" seed="{seed}"/>'
                f'<feColorMatrix type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  2.6 0 0 0 -1.05" result="a"/><feFlood class="puff" result="c"/><feComposite in="c" in2="a" operator="in"/></filter>'
                f'<rect width="300" height="300" filter="url(#{i})"/></svg>')
    return (f'<div class="obw s-{state}{" sm" if small else ""}" aria-hidden="true"><div class="obm"><div class="ob"><div class="rig"><div class="key"></div><div class="fill"></div><div class="dark"></div></div>'
            f'<div class="liquid"></div><div class="brush"></div><div class="band"></div><div class="mists">{cloud("b2", 11, ".011").replace("cloud b2", "cloud c2")}{cloud("b1", 4, ".016").replace("cloud b1", "cloud c1")}</div><svg class="mark" viewBox="0 0 120 120"><defs><mask id="obe{n}" maskUnits="userSpaceOnUse" x="0" y="0" width="120" height="120">'
            f'<path d="{g["out"]}" fill="#fff"/><path class="eye" d="{g["win"]}" fill="#000"/></mask></defs><rect class="markfill" width="120" height="120" mask="url(#obe{n})"/></svg>'
            f'<div class="mists veil">{cloud("c2", 11, ".011")}{cloud("c1", 4, ".016")}</div><div class="grain"></div><div class="shade"></div></div></div></div>')


def v_orb():
    st = [("idle", "Idle", "Resting; glances about and blinks"), ("think", "Thinking", "Looks up, the light swings"), ("step", "Step", "A small press for each thing it does"),
          ("ask", "Asking you", "Blue: it needs your OK"), ("stuck", "Stuck", "The eye droops, with a small shrug")]
    cells = "".join(f'<div>{orb(s)}<b>{n}</b><small>{c}</small></div>' for s, n, c in st)
    return (f'<div class="spec wide"><div class="orbs">{cells}</div><div class="orbrow">{orb("ask", True)}<span>Needs your OK</span></div>'
            '<p class="cap">The approved design sheet with its misty edge, playing live at the app\'s two sizes, 104 and 36. Switch Light / Dark to see it turn round. The space sliders don\'t change it.</p></div>')


VIZ = {
    "orb": v_orb,
    "mark-hero": v_mark_hero, "mark-construct": v_mark_construct, "mark-contexts": v_mark_contexts, "logo-rounds": v_logo_rounds,
    "icon-finish": v_icon_finish, "icon-anatomy": v_icon_anatomy, "debug-icon": v_debug_icon, "wordmark": v_wordmark, "misuse": v_misuse,
    "intro-film": v_intro_film, "space-lab": v_space_lab, "roles": v_roles, "gradients": v_gradients, "contrast": v_contrast,
    "textures": v_textures, "paper": v_paper, "intro-paper": v_intro_paper, "materials": v_materials, "glass-jobs": v_glass_jobs,
    "window-glass": v_window_glass, "elevation": v_elevation, "motion-tokens": v_motion_tokens, "demo-toast": v_demo_toast,
    "demo-popup": v_demo_popup, "demo-loading": v_demo_loading, "demo-glow": v_demo_glow, "demo-panel": v_demo_panel,
    "demo-tooltip": v_demo_tooltip, "demo-tabcard": v_demo_tabcard, "demo-wave": v_demo_wave, "demo-update": v_demo_update,
    "demo-zen": v_demo_zen, "demo-tabs": v_demo_tabs, "icon-gallery": v_icon_gallery, "icon-filled": v_icon_filled,
    "icon-strokes": v_icon_strokes, "weather": v_weather, "type": v_type, "numbers": v_numbers, "frame": v_frame,
    "newtab-layouts": v_newtab_layouts, "spacing": v_spacing, "radius": v_radius, "concentric": v_concentric,
    "comp-tabs": v_comp_tabs, "comp-favs": v_comp_favs, "comp-buttons": v_comp_buttons, "comp-toolbar": v_comp_toolbar,
    "comp-overlays": v_comp_overlays, "comp-widgets": v_comp_widgets, "audit-counts": v_audit_counts, "inventory": v_inventory,
}


def render(name):
    if name.startswith("colors:"):
        return v_colors(name.split(":")[1])
    if name.startswith("shot:"):
        f, _, cap = name.split(":", 1)[1].partition("|")
        p = os.path.join(H, "assets/shots", f + ".png")
        if not os.path.exists(p):
            return f'<div class="spec shot-missing cap">Screenshot <code>{f}</code> not captured yet.</div>'
        c = f'<figcaption class="cap">{cap}</figcaption>' if cap else ""
        return f'<figure class="spec shot wide"><img src="assets/shots/{f}.png" alt="">{c}</figure>'
    fn = VIZ.get(name)
    return fn() if fn else f"<!-- unknown viz {name} -->"
