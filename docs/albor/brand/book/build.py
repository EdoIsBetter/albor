#!/usr/bin/env python3
"""Build the Albor brand book: docs/albor/brand/chapters/*.md -> docs/albor/brand/book/*.html.

Each chapter is plain markdown with a small header (title, kicker, lede). `<!--viz:NAME-->`
lines become live specimens (specimens.py). Raw HTML lines pass through. Run from anywhere:

    python3 docs/albor/brand/book/build.py
"""
import glob, html, json, os, re, sys, time

H = os.path.dirname(os.path.abspath(__file__))
V = str(int(time.time()))
sys.path.insert(0, H)
import icons, specimens  # noqa: E402

BRAND = os.path.dirname(H)
CHAPTERS = sorted(glob.glob(os.path.join(BRAND, "chapters", "*.md")))


def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", lambda m: "<code>" + m.group(1) + "</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])", r"<em>\1</em>", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', s)
    s = re.sub(r"<code>(#[0-9A-Fa-f]{6})</code>", r'<code class="hex"><i style="background:\1"></i>\1</code>', s)
    return s


def slug(t):
    return re.sub(r"[^a-z0-9]+", "-", t.lower()).strip("-")


def parse(path):
    src = open(path, encoding="utf-8").read()
    meta = {}
    m = re.match(r"---\n(.*?)\n---\n", src, re.S)
    if m:
        for line in m.group(1).split("\n"):
            k, v = line.split(":", 1)
            meta[k.strip()] = v.strip()
        src = src[m.end():]
    return meta, src


def convert(src):
    out, toc = [], []
    lines = src.split("\n")
    i = 0

    def table(block):
        rows = [[c.strip() for c in r.strip().strip("|").split("|")] for r in block]
        head, body = rows[0], rows[2:]
        h = "".join(f"<th>{inline(c)}</th>" for c in head)
        b = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>" for r in body)
        return f'<div class="tw"><table><thead><tr>{h}</tr></thead><tbody>{b}</tbody></table></div>'

    while i < len(lines):
        ln = lines[i]
        s = ln.strip()
        m = re.match(r"<!--viz:(.+?)-->", s)
        if m:
            out.append(specimens.render(m.group(1))); i += 1; continue
        if s.startswith("<") and not s.startswith("<!--"):
            out.append(ln); i += 1; continue
        m = re.match(r"(#{2,4}) (.+)", ln)
        if m:
            lvl, text = len(m.group(1)), m.group(2)
            sid = slug(text)
            if lvl == 2:
                toc.append((sid, text))
            out.append(f'<h{lvl} id="{sid}">{inline(text)}</h{lvl}>'); i += 1; continue
        if ln.startswith("|"):
            block = []
            while i < len(lines) and lines[i].startswith("|"):
                block.append(lines[i]); i += 1
            out.append(table(block)); continue
        if ln.startswith("> "):
            q = []
            while i < len(lines) and lines[i].startswith(">"):
                q.append(lines[i][1:].strip()); i += 1
            out.append(f"<blockquote><p>{inline(' '.join(q))}</p></blockquote>"); continue
        if re.match(r"(-|\d+\.) ", ln):
            ordered = bool(re.match(r"\d+\.", ln))
            items = []
            while i < len(lines) and (re.match(r"\s*(-|\d+\.) ", lines[i]) or (lines[i].startswith("  ") and lines[i].strip())):
                l = lines[i]
                if re.match(r"(-|\d+\.) ", l):
                    items.append([re.sub(r"^(-|\d+\.) ", "", l), []])
                elif re.match(r"\s+(-|\d+\.) ", l):
                    items[-1][1].append(re.sub(r"^\s+(-|\d+\.) ", "", l))
                elif items[-1][1]:
                    items[-1][1][-1] += " " + l.strip()
                else:
                    items[-1][0] += " " + l.strip()
                i += 1
            tag = "ol" if ordered else "ul"
            out.append(f"<{tag}>" + "".join(
                f"<li>{inline(t)}" + ("<ul>" + "".join(f"<li>{inline(x)}</li>" for x in sub) + "</ul>" if sub else "") + "</li>"
                for t, sub in items) + f"</{tag}>")
            continue
        if not s:
            i += 1; continue
        para = []
        while i < len(lines) and lines[i].strip() and not re.match(r"(#{2,4} |\||> |(-|\d+\.) |<)", lines[i]):
            para.append(lines[i].strip()); i += 1
        out.append(f"<p>{inline(' '.join(para))}</p>")
    return "\n".join(out), toc


def page(chapters, idx, body, toc, meta):
    nav = []
    for j, (c_meta, c_file, c_toc) in enumerate(chapters):
        on = " on" if j == idx else ""
        nav.append(f'<a class="ch{on}" href="{c_file}"><i>{c_meta["num"]}</i>{html.escape(c_meta["title"])}</a>')
        if j == idx and toc:
            nav.append('<div class="toc">' + "".join(f'<a href="#{sid}">{html.escape(t)}</a>' for sid, t in toc) + "</div>")
    pager = ""
    if idx is not None:
        prev = chapters[idx - 1] if idx > 0 else None
        nxt = chapters[idx + 1] if idx + 1 < len(chapters) else None
        pager = '<div class="pager">' + (f'<a href="{prev[1]}"><small>Previous</small>{html.escape(prev[0]["title"])}</a>' if prev else "<span></span>") + \
                (f'<a class="next" href="{nxt[1]}"><small>Next</small>{html.escape(nxt[0]["title"])}</a>' if nxt else "<span></span>") + "</div>"
    head = ""
    if meta.get("kicker"):
        head = f'<div class="kicker">{html.escape(meta["kicker"])}</div><h1>{html.escape(meta["title"])}</h1><p class="lede">{inline(meta.get("lede", ""))}</p>'
    icon_json = json.dumps(icons.load(), separators=(",", ":")) if 'data-icon=' in body else "[]"
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(meta["title"]) + ("" if idx is None else " · Albor brand system")}</title>
<link rel="icon" href="assets/albor-mark-small.svg">
<link rel="stylesheet" href="assets/book.css?v={V}"><link rel="stylesheet" href="assets/specimens.css?v={V}"><link rel="stylesheet" href="assets/orb.css?v={V}">
<script>try{{const s=JSON.parse(localStorage.getItem('albor-book')||'{{}}');document.documentElement.dataset.theme=s.theme||(matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light')}}catch(e){{}}</script>
</head><body><div class="shell">
<nav class="side"><a class="brand" href="index.html">{specimens.mark(26, "var(--accent)")}<span>albor</span></a>
{''.join(nav)}
<div class="ctl"><label>Space <input id="hue" type="range" min="0" max="359" aria-label="Space hue"></label>
<label>Colour <input id="sat" type="range" min="0" max="100" aria-label="Space colour strength"></label>
<button class="theme" id="theme">Light / Dark</button></div></nav>
<main>{head}{body}{pager}</main></div>
<script>window.ALBOR_ICONS={icon_json};</script><script src="assets/book.js?v={V}"></script><script src="assets/weather.js?v={V}"></script>
</body></html>"""


def main():
    chapters = []
    parsed = []
    for n, path in enumerate(CHAPTERS):
        meta, src = parse(path)
        meta["num"] = f"{n + 1:02d}"
        name = os.path.splitext(os.path.basename(path))[0]
        fname = name.split("-", 1)[1] + ".html"
        body, toc = convert(src)
        chapters.append((meta, fname, toc))
        parsed.append((body, toc, meta, fname))
    for idx, (body, toc, meta, fname) in enumerate(parsed):
        open(os.path.join(H, fname), "w", encoding="utf-8").write(page(chapters, idx, body, toc, meta))
    # Cover
    cards = "".join(f'<a href="{f}"><i>{m["num"]}</i><b>{html.escape(m["title"])}</b><small>{inline(m.get("summary", ""))}</small></a>' for m, f, _ in chapters)
    cover = f'''<section class="cover">{specimens.mark(84, "var(--accent)")}<div class="wm">albor</div>
<p class="lede" style="margin:0"><b>A calm browser that feels like yours.</b><br>The brand system: every visual decision in the app, why it was made, where it lives in the code, and how to rebuild it.
Built from the product, last checked against Albor Debug on 22 Dec 2026. Move the sliders on the left to see it in any space colour.</p></section>
<div class="cards">{cards}</div>'''
    open(os.path.join(H, "index.html"), "w", encoding="utf-8").write(
        page(chapters, None, cover, [], {"title": "Albor brand system"}))
    print(f"built {len(chapters)} chapters + index into {H}")


if __name__ == "__main__":
    main()
