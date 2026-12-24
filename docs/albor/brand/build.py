#!/usr/bin/env python3
"""Build the Albor brand book (brand-system.html) from brand-system.md + tokens.json.

The markdown is the source of truth for the rules; tokens.json for the values. Each
`<!--viz:NAME-->` comment in the markdown becomes a live specimen (swatches, type, radii,
spacing, motion, the mark). Run: python3 docs/albor/brand/build.py
"""
import base64, html, json, os, re

H = os.path.dirname(os.path.abspath(__file__))
md = open(os.path.join(H, "brand-system.md"), encoding="utf-8").read()
T = json.load(open(os.path.join(H, "tokens.json")))
mark_d = re.search(r'd="([^"]+)"', open(os.path.join(H, "assets/albor-mark.svg")).read()).group(1)
font64 = base64.b64encode(open(os.path.join(H, "assets/Comfortaa-wght.ttf"), "rb").read()).decode()

def mark(size, color="currentColor"):
    return (f'<svg viewBox="0 0 120 120" width="{size}" height="{size}" aria-hidden="true">'
            f'<path fill="{color}" fill-rule="evenodd" d="{mark_d}"/></svg>')

# ---------- inline markdown ----------
def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<![\w*])\*([^*]+)\*(?![\w*])", r"<em>\1</em>", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', s)
    # A hex colour in code gets a chip.
    s = re.sub(r"<code>(#[0-9A-Fa-f]{6})</code>",
               r'<code class="hex"><i style="background:\1"></i>\1</code>', s)
    return s

def slug(t):
    return re.sub(r"[^a-z0-9]+", "-", t.lower()).strip("-")

# ---------- specimens ----------
def swatch(c):
    if "gradient" in c:
        bg = f"linear-gradient(135deg,{','.join(c['gradient'])})"
        vals = " → ".join(c["gradient"])
        return (f'<div class="sw"><div class="chip" style="background:{bg}"></div>'
                f'<b>{c["name"]}</b><small>{vals}</small><small>{c["use"]}</small></div>')
    same = c["light"] == c["dark"]
    chip = (f'<div class="chip" style="background:{c["light"]}"></div>' if same else
            f'<div class="chip split"><span style="background:{c["light"]}"></span>'
            f'<span style="background:{c["dark"]}"></span></div>')
    vals = c["light"] if same else f'{c["light"]} · {c["dark"]}'
    return f'<div class="sw">{chip}<b>{c["name"]}</b><small>{vals}</small><small>{c["use"]}</small></div>'

def viz(name):
    if name == "mark":
        return f'''<div class="spec mark-spec">
  <div class="tile cream">{mark(148, "#EEB048")}</div>
  <div class="tile dark">{mark(148, "#F2B95A")}</div>
  <div class="tile space" data-space>{mark(148, "var(--space-accent)")}<small>in a space</small></div>
  <div class="tile sizes">{mark(64)}{mark(32)}{mark(16)}<small>64 · 32 · 16</small></div>
</div>'''
    if name == "wordmark":
        return f'''<div class="spec wordmark-spec">
  <div class="lockup">{mark(72, "#EEB048")}<span class="wm">albor</span></div>
  <div class="lockup inv">{mark(72, "#F2B95A")}<span class="wm">albor</span></div>
</div>'''
    if name.startswith("colors:"):
        group = name.split(":")[1]
        return '<div class="spec swatches">' + "".join(swatch(c) for c in T["colors"][group]) + "</div>"
    if name == "type":
        rows = "".join(
            f'<div class="ty"><span class="tok">{n}</span><span class="meta">{s} · {w}</span>'
            f'<span style="font-size:{s}px;font-weight:{w}">Light, not paint</span></div>'
            for n, s, w in T["type"])
        return f'<div class="spec typescale">{rows}</div>'
    if name == "radius":
        return '<div class="spec radii">' + "".join(
            f'<div class="rad"><div style="border-radius:{r}px"></div><b>{n}</b><small>{r}</small></div>'
            for n, r in T["radius"]) + "</div>"
    if name == "spacing":
        return '<div class="spec spacing">' + "".join(
            f'<div class="sp"><div style="width:{v*4}px"></div><small>{v}</small></div>'
            for v in T["spacing"]) + '<p class="note">Bars drawn at 4×.</p></div>'
    if name == "frame":
        return '''<div class="spec frame-spec" data-space>
  <div class="win">
    <div class="side"><div class="lights"><i></i><i></i><i></i></div>
      <div class="fav"><i></i><i></i><i></i></div><div class="tabrow sel"></div><div class="tabrow"></div><div class="tabrow"></div></div>
    <div class="card"><div class="bar"><span class="ctl"></span><span class="addr"></span></div><div class="page"></div></div>
  </div>
  <p class="note">The one-card layout: 6 pt window gap, r20 page card, toolbar 40, controls 32, sidebar inset 6.</p>
</div>'''
    if name == "motion":
        cards = "".join(
            f'<button class="mo" data-kind="{m["kind"]}" data-dur="{m.get("duration",0)}" '
            f'data-resp="{m.get("response",0)}" data-damp="{m.get("damping",1)}" data-name="{m["name"]}">'
            f'<div class="stage"><div class="dot"></div></div><b>{m["name"]}</b><small>{m["use"]}</small></button>'
            for m in T["motion"])
        return f'<div class="spec motion-spec">{cards}<p class="note">Click a card to play it. Springs are drawn from the same response and damping the app uses.</p></div>'
    if name == "icons":
        icons = {
            "search": '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
            "arrow-left": '<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>',
            "rotate-cw": '<path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/>',
            "sidebar": '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 3v18"/>',
            "star": '<path d="M11.5 2.3a.6.6 0 0 1 1 0l2.3 4.7a2 2 0 0 0 1.5 1.1l5.2.8a.6.6 0 0 1 .3 1l-3.8 3.7a2 2 0 0 0-.6 1.8l.9 5.2a.6.6 0 0 1-.8.6l-4.6-2.5a2 2 0 0 0-1.9 0l-4.6 2.5a.6.6 0 0 1-.8-.6l.9-5.2a2 2 0 0 0-.6-1.8L2.7 9.9a.6.6 0 0 1 .3-1l5.2-.8a2 2 0 0 0 1.5-1.1z"/>',
            "notebook-pen": '<path d="M13.4 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7.4"/><path d="M2 6h4M2 10h4M2 14h4M2 18h4"/><path d="M21.4 5.6a2.1 2.1 0 1 0-3-3l-5 5a2 2 0 0 0-.5.9l-.8 2.9a.5.5 0 0 0 .6.6l2.9-.8a2 2 0 0 0 .9-.5z"/>',
            "download": '<path d="M12 15V3"/><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/>',
            "x": '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
        }
        def ic(body, w):
            return (f'<svg viewBox="0 0 24 24" width="32" height="32" fill="none" stroke="currentColor" '
                    f'stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round">{body}</svg>')
        row = lambda w, label: ('<div class="icrow"><small>' + label + '</small>' + "".join(
            f'<div class="ic">{ic(b, w)}<small>{n}</small></div>' for n, b in icons.items()) + "</div>")
        return ('<div class="spec icons-spec">' + row(2, "Stroke 2 · rows") + row(1.5, "Stroke 1.5 · toolbar")
                + '<p class="note">Lucide shapes, drawn at 32 px here. In the app: 16 pt.</p></div>')
    return f"<!-- unknown viz {name} -->"

# ---------- block markdown ----------
out, toc = [], []
lines = md.split("\n")
i = 0
def table(block):
    rows = [[c.strip() for c in r.strip().strip("|").split("|")] for r in block]
    head, body = rows[0], rows[2:]
    h = "".join(f"<th>{inline(c)}</th>" for c in head)
    b = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>" for r in body)
    return f'<div class="tw"><table><thead><tr>{h}</tr></thead><tbody>{b}</tbody></table></div>'

while i < len(lines):
    ln = lines[i]
    m = re.match(r"<!--viz:(.+?)-->", ln.strip())
    if m:
        out.append(viz(m.group(1))); i += 1; continue
    m = re.match(r"(#{1,3}) (.+)", ln)
    if m:
        lvl, text = len(m.group(1)), m.group(2)
        sid = slug(text)
        if lvl == 1:
            out.append(f'<header class="hero" data-space>{mark(56, "var(--space-accent)")}<h1>{inline(text)}</h1></header>')
        else:
            if lvl == 2: toc.append((sid, text))
            out.append(f'<h{lvl} id="{sid}">{inline(text)}</h{lvl}>')
        i += 1; continue
    if ln.startswith("|"):
        block = []
        while i < len(lines) and lines[i].startswith("|"):
            block.append(lines[i]); i += 1
        out.append(table(block)); continue
    if re.match(r"\s*(-|\d+\.) ", ln):
        ordered = bool(re.match(r"\s*\d+\.", ln))
        items = []
        while i < len(lines) and (re.match(r"\s*(-|\d+\.) ", lines[i]) or (lines[i].startswith("  ") and lines[i].strip())):
            l = lines[i]
            if re.match(r"(-|\d+\.) ", l):
                items.append([re.sub(r"^(-|\d+\.) ", "", l), []])
            elif re.match(r"\s+- ", l):
                items[-1][1].append(re.sub(r"^\s+- ", "", l))
            else:
                if items[-1][1]: items[-1][1][-1] += " " + l.strip()
                else: items[-1][0] += " " + l.strip()
            i += 1
        tag = "ol" if ordered else "ul"
        li = "".join(f"<li>{inline(t)}" + ("<ul>" + "".join(f"<li>{inline(s)}</li>" for s in sub) + "</ul>" if sub else "") + "</li>"
                     for t, sub in items)
        out.append(f"<{tag}>{li}</{tag}>"); continue
    if not ln.strip():
        i += 1; continue
    para = []
    while i < len(lines) and lines[i].strip() and not re.match(r"(#{1,3} |\||\s*(-|\d+\.) |<!--)", lines[i]):
        para.append(lines[i].strip()); i += 1
    out.append(f"<p>{inline(' '.join(para))}</p>")

nav = "".join(f'<a href="#{sid}">{html.escape(t)}</a>' for sid, t in toc)

CSS = """
@font-face{font-family:Comfortaa;src:url(data:font/ttf;base64,__FONT__) format('truetype');font-weight:300 700}
:root{--win:#F2F2F2;--surface:#FFFFFF;--ink:#1d1d1f;--ink2:rgba(0,0,0,.55);--hair:rgba(0,0,0,.08);--fill:rgba(0,0,0,.045);
 --space-accent:#EEB048;--space-chrome:#F2F2F2;--space-action:#6E6E6E;color-scheme:light}
[data-theme=dark]{--win:#1C1C1C;--surface:#262626;--ink:#f5f5f7;--ink2:rgba(255,255,255,.55);--hair:rgba(255,255,255,.08);--fill:rgba(255,255,255,.045);color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;background:var(--space-chrome);color:var(--ink);font:13px/1.55 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;-webkit-font-smoothing:antialiased;transition:background .22s}
.shell{display:grid;grid-template-columns:224px 1fr;gap:6px;padding:6px;min-height:100vh}
nav{position:sticky;top:6px;align-self:start;height:calc(100vh - 12px);overflow:auto;padding:49px 6px 12px}
nav a{display:block;padding:7px 10px;border-radius:12px;color:var(--ink);text-decoration:none;font-weight:500}
nav a:hover{background:var(--fill)}
nav .tools{position:absolute;top:14px;left:12px;display:flex;gap:6px;align-items:center}
nav .tools button{border:0;background:var(--fill);color:var(--ink);border-radius:8px;height:26px;padding:0 10px;font:500 12px system-ui;cursor:pointer}
nav .hue{display:flex;align-items:center;gap:8px;padding:12px 10px 4px;font-size:11px;color:var(--ink2)}
nav input[type=range]{flex:1;accent-color:var(--space-accent)}
main{background:var(--surface);border-radius:20px;padding:56px clamp(24px,6vw,88px) 120px;box-shadow:0 2px 6px rgba(0,0,0,.08),0 0 0 .5px var(--hair);min-width:0}
main>*{max-width:860px}
.hero{display:flex;align-items:center;gap:18px;color:var(--space-accent);margin-bottom:28px}
.hero h1{color:var(--ink);font-size:34px;letter-spacing:-.02em;margin:0}
h2{font-size:22px;letter-spacing:-.01em;margin:64px 0 12px;padding-top:12px;border-top:.5px solid var(--hair)}
h3{font-size:15px;margin:32px 0 8px}
p,li{color:var(--ink)} p{margin:0 0 12px}
ul,ol{padding-left:20px;margin:0 0 14px} li{margin:3px 0}
a{color:inherit;text-decoration-color:var(--ink2)}
code{font:12px ui-monospace,SFMono-Regular,Menlo,monospace;background:var(--fill);padding:1px 5px;border-radius:5px}
code.hex i{display:inline-block;width:9px;height:9px;border-radius:3px;margin-right:4px;vertical-align:-0.5px;box-shadow:0 0 0 .5px var(--hair)}
.tw{overflow-x:auto;margin:8px 0 18px;border-radius:14px;box-shadow:0 0 0 .5px var(--hair) inset}
table{border-collapse:collapse;width:100%;font-size:12.5px}
th,td{text-align:left;padding:8px 12px;vertical-align:top;border-bottom:.5px solid var(--hair)}
th{font-weight:600;font-size:11px;color:var(--ink2);background:var(--fill)}
tr:last-child td{border-bottom:0}
.spec{margin:14px 0 22px;padding:20px;border-radius:16px;background:var(--win);max-width:none}
.note{font-size:11px;color:var(--ink2);margin:12px 0 0;width:100%}
.mark-spec{display:grid;grid-template-columns:repeat(4,1fr);gap:12px}
.tile{aspect-ratio:1;border-radius:22%;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;position:relative}
.tile small{position:absolute;bottom:10px;font-size:10px;color:var(--ink2)}
.tile.cream{background:#FCF8EF}.tile.dark{background:#1C1C1C}.tile.space{background:var(--space-chrome);color:var(--space-accent);box-shadow:0 0 0 .5px var(--hair) inset}
.tile.sizes{background:var(--surface);flex-direction:row;gap:14px;box-shadow:0 0 0 .5px var(--hair) inset}
.wordmark-spec{display:grid;grid-template-columns:1fr 1fr;gap:12px}
.lockup{display:flex;align-items:center;justify-content:center;gap:14px;padding:36px;border-radius:16px;background:#FCF8EF;color:#2A1C05}
.lockup.inv{background:#1C1C1C;color:#fff}
.wm{font-family:Comfortaa;font-weight:700;font-size:56px;letter-spacing:-.01em}
.swatches{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:14px}
.sw b{display:block;margin-top:8px;font-size:12px}.sw small{display:block;font-size:11px;color:var(--ink2)}
.chip{height:64px;border-radius:12px;box-shadow:0 0 0 .5px var(--hair) inset;overflow:hidden}
.chip.split{display:flex}.chip.split span{flex:1}
.typescale .ty{display:grid;grid-template-columns:120px 70px 1fr;align-items:baseline;gap:12px;padding:6px 0;border-bottom:.5px solid var(--hair)}
.typescale .ty:last-child{border:0}.tok{font:12px ui-monospace,Menlo,monospace}.meta{font-size:11px;color:var(--ink2)}
.radii{display:flex;flex-wrap:wrap;gap:18px}.rad{text-align:center}.rad div{width:84px;height:84px;background:var(--surface);box-shadow:0 0 0 1px var(--space-accent) inset}
.rad b{display:block;font-size:12px;margin-top:6px}.rad small{color:var(--ink2)}
@supports (corner-shape:superellipse(2)){.rad div,.tile,.chip,main,.spec{corner-shape:superellipse(1.6)}}
.spacing{display:flex;flex-direction:column;gap:6px}.sp{display:flex;align-items:center;gap:10px}.sp div{height:14px;border-radius:3px;background:var(--space-accent)}.sp small{font-size:11px;color:var(--ink2)}
.frame-spec .win{display:grid;grid-template-columns:150px 1fr;gap:6px;padding:6px;height:300px;border-radius:14px;background:var(--space-chrome);box-shadow:0 0 0 .5px var(--hair) inset,0 12px 32px rgba(0,0,0,.12)}
.side{padding:8px 6px;display:flex;flex-direction:column;gap:3px}
.lights{display:flex;gap:6px;padding:4px 6px 14px}.lights i{width:10px;height:10px;border-radius:50%;background:#ff5f57}.lights i:nth-child(2){background:#febc2e}.lights i:nth-child(3){background:#28c840}
.fav{display:grid;grid-template-columns:repeat(3,1fr);gap:4px;margin-bottom:8px}.fav i{height:28px;border-radius:9px;background:rgba(127,127,127,.14)}
.tabrow{height:24px;border-radius:9px}.tabrow.sel{background:rgba(255,255,255,.6)}[data-theme=dark] .tabrow.sel{background:rgba(255,255,255,.14)}
.card{border-radius:14px;background:var(--surface);overflow:hidden;display:flex;flex-direction:column;box-shadow:0 2px 6px rgba(0,0,0,.12)}
.bar{height:30px;display:flex;gap:6px;align-items:center;padding:0 4px}.ctl{width:48px;height:22px;border-radius:9px;background:var(--fill)}.addr{flex:1;height:22px;border-radius:9px;background:var(--fill)}
.page{flex:1;background:linear-gradient(180deg,var(--fill),transparent 40%)}
.motion-spec{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:12px}
.mo{all:unset;cursor:pointer;background:var(--surface);border-radius:14px;padding:12px;box-shadow:0 0 0 .5px var(--hair) inset}
.mo:focus-visible{outline:2px solid var(--space-accent)}
.mo b{display:block;font-size:12px;margin-top:8px}.mo small{display:block;font-size:11px;color:var(--ink2)}
.stage{height:70px;border-radius:10px;background:var(--win);position:relative;overflow:hidden}
.dot{position:absolute;left:14px;top:21px;width:28px;height:28px;border-radius:9px;background:var(--space-accent)}
.icons-spec .icrow{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:10px}
.icrow>small{width:130px;font-size:11px;color:var(--ink2)}
.ic{width:72px;text-align:center;color:var(--ink2)}.ic:hover{color:var(--ink)}.ic small{display:block;font-size:10px}
@media (max-width:820px){.shell{grid-template-columns:1fr}nav{position:static;height:auto;padding-top:48px}.mark-spec{grid-template-columns:1fr 1fr}.wordmark-spec{grid-template-columns:1fr}}
@media (prefers-reduced-motion:reduce){*{transition:none!important}}
"""

JS = r"""
// OKLCH -> sRGB, the same maths as SpaceTheme.swift.
function oklch(l,c,h){h=h*Math.PI/180;const a=c*Math.cos(h),b=c*Math.sin(h);
 const l_=l+.3963377774*a+.2158037573*b,m_=l-.1055613458*a-.0638541728*b,s_=l-.0894841775*a-1.291485548*b;
 const L=l_**3,M=m_**3,S=s_**3;
 const r=4.0767416621*L-3.3077115913*M+.2309699292*S,g=-1.2684380046*L+2.6097574011*M-.3413193965*S,bb=-.0041960863*L-.7034186147*M+1.707614701*S;
 const f=x=>{x=Math.min(1,Math.max(0,x));return Math.round(255*(x<=.0031308?12.92*x:1.055*x**(1/2.4)-.055))};
 return `rgb(${f(r)} ${f(g)} ${f(bb)})`}
const root=document.documentElement;
function setSpace(){const h=+hue.value,s=+sat.value/100,dark=root.dataset.theme==='dark';
 if(s===0){root.style.setProperty('--space-accent','#EEB048');root.style.setProperty('--space-chrome',dark?'#1C1C1C':'#F2F2F2');return}
 root.style.setProperty('--space-accent',oklch(.64,.16*s,h));
 root.style.setProperty('--space-chrome',dark?oklch(.21+.17*s*.35,.13*s*.35,h):oklch(.955-.11*s*.35,.11*s*.35,h));}
const hue=document.getElementById('hue'),sat=document.getElementById('sat');
hue.oninput=sat.oninput=setSpace;
document.getElementById('theme').onclick=()=>{root.dataset.theme=root.dataset.theme==='dark'?'light':'dark';setSpace()};
if(matchMedia('(prefers-color-scheme: dark)').matches)root.dataset.theme='dark';
setSpace();
// A damped spring (response, damping fraction) sampled into a CSS linear() easing.
function spring(resp,damp){const w=2*Math.PI/resp,pts=[];let T=0;
 const x=t=>damp<1?1-Math.exp(-damp*w*t)*(Math.cos(w*Math.sqrt(1-damp*damp)*t)+damp/Math.sqrt(1-damp*damp)*Math.sin(w*Math.sqrt(1-damp*damp)*t)):1-Math.exp(-w*t)*(1+w*t);
 for(T=0;T<4;T+=.01){if(Math.abs(1-x(T))<.001&&T>.05)break}
 for(let i=0;i<=60;i++)pts.push(x(T*i/60).toFixed(4));return{easing:`linear(${pts.join(',')})`,duration:T*1000}}
document.querySelectorAll('.mo').forEach(b=>b.onclick=()=>{const d=b.querySelector('.dot'),n=b.dataset.name;
 const sp=b.dataset.kind==='spring'?spring(+b.dataset.resp,+b.dataset.damp):{easing:'ease-out',duration:+b.dataset.dur*1000};
 let k=[{transform:'translateX(0)'},{transform:'translateX(110px)'}];
 if(n==='toast')k=[{transform:'translate(55px,-14px) scale(.96)',opacity:0,filter:'blur(6px)'},{transform:'translate(55px,0) scale(1)',opacity:1,filter:'blur(0)'}];
 if(n==='popup')k=[{transform:'translate(14px,0) scale(.3)',borderRadius:'30px',filter:'blur(0)'},{offset:.22,filter:'blur(3px)'},{transform:'translate(60px,-14px) scale(2)',borderRadius:'5px',filter:'blur(0)'}];
 d.getAnimations().forEach(a=>a.cancel());d.animate(k,{duration:sp.duration,easing:sp.easing,fill:'forwards'})});
"""

page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Albor brand system</title><style>{CSS.replace("__FONT__", font64)}</style></head>
<body><div class="shell">
<nav><div class="tools"><button id="theme">Light / Dark</button></div>
<div class="hue"><span>Space</span><input id="hue" type="range" min="0" max="360" value="250" aria-label="Space hue"></div>
<div class="hue"><span>Colour</span><input id="sat" type="range" min="0" max="100" value="70" aria-label="Space saturation"></div>
{nav}</nav>
<main>{"".join(out)}</main></div><script>{JS}</script></body></html>"""

dest = os.path.join(H, "brand-system.html")
open(dest, "w", encoding="utf-8").write(page)
print(f"wrote {dest} ({len(page)//1024} KB, {len(toc)} sections)")
