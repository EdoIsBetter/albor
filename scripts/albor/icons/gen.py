#!/usr/bin/env python3
"""Albor's icon set: Lucide shapes with lucide-animated's hover animations, ported.

One table drives two outputs:
  Packages/NookUI/Sources/NookUI/AlborIcon/AlborIconSpecs.swift   (animated, for AlborIcon)
  Nook/Assets.xcassets/AlborIcons/<name>.imageset/<name>.svg       (the same shapes at rest)

Sources: lucide-animated (MIT, (c) 2024-2026 pqoqubbw, github.com/pqoqubbw/icons) for the
animations; Lucide (ISC, (c) Lucide Icons and Contributors; Feather-derived icons MIT,
(c) 2013-present Cole Bemis) for the shapes. Run: python3 scripts/albor/icons/gen.py
"""
import json, os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))

def rect(x, y, w, h, rx=0):
    if not rx:
        return f"M{x} {y}h{w}v{h}h{-w}z"
    return (f"M{x+rx} {y}h{w-2*rx}a{rx} {rx} 0 0 1 {rx} {rx}v{h-2*rx}a{rx} {rx} 0 0 1 {-rx} {rx}"
            f"h{-(w-2*rx)}a{rx} {rx} 0 0 1 {-rx} {-rx}v{-(h-2*rx)}a{rx} {rx} 0 0 1 {rx} {-rx}z")

def circle(cx, cy, r):
    return f"M{cx-r} {cy}a{r} {r} 0 1 0 {2*r} 0a{r} {r} 0 1 0 {-2*r} 0"

def line(x1, y1, x2, y2):
    return f"M{x1} {y1}L{x2} {y2}"

def poly(*pts):
    return "M" + "L".join(f"{pts[i]} {pts[i+1]}" for i in range(0, len(pts), 2))

# A part: dict(d=..., anim={channel: swift curve}, morph=..., line=(x1,y1,x2,y2), origin='.center')
def P(d, **kw):
    return dict(d=d, **kw)

CHEV = ".keys([0, {v}, 0], times: [0, 0.4, 1], duration: 0.5)"

ICONS = {
    # name: (lucide-animated source, whole-icon anim, parts)
    "sidebar": ("panel-left-close", {}, [
        P(rect(3, 3, 18, 18, 2)), P("M9 3v18"),
        P("m16 15-3-3 3-3", anim={"x": CHEV.format(v=-1.5)})]),
    "sidebarOpen": ("panel-left-open", {}, [
        P(rect(3, 3, 18, 18, 2)), P("M9 3v18"),
        P("m14 9 3 3-3 3", anim={"x": CHEV.format(v=1.5)})]),
    "back": ("chevron-left", {}, [P("m15 18-6-6 6-6", anim={"x": CHEV.format(v=-2)})]),
    "forward": ("chevron-right", {}, [P("m9 18 6-6-6-6", anim={"x": CHEV.format(v=2)})]),
    "chevronDown": ("chevron-down", {}, [P("m6 9 6 6 6-6", anim={"y": CHEV.format(v=2)})]),
    "reload": ("refresh-cw", {"rotate": ".spring(to: 50, stiffness: 250, damping: 25)"}, [
        P("M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"), P("M21 3v5h-5"),
        P("M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"), P("M8 16H3v5")]),
    "notes": ("book-text", {
        "scale": ".keys([1, 1.04, 1], duration: 0.6)",
        "rotate": ".keys([0, -8, 8, -8, 0], times: [0, 0.2, 0.5, 0.8, 1], duration: 0.6)",
        "y": ".keys([0, -2, 0], duration: 0.6)"}, [
        P("M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H19a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H6.5a1 1 0 0 1 0-5H20"),
        P("M8 11h8"), P("M8 7h6")]),
    "library": ("layers", {}, [
        P("m12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83Z"),
        P("m22 17.65-9.17 4.16a2 2 0 0 1-1.66 0L2 17.65", anim={"y": ".keys([0, -9, 0], times: [0, 0.45, 1], duration: 1.1)"}),
        P("m22 12.65-9.17 4.16a2 2 0 0 1-1.66 0L2 12.65", anim={"y": ".keys([0, -5, 0], times: [0, 0.45, 1], duration: 1.1)"})]),
    "plus": ("plus", {"rotate": ".spring(to: 180, stiffness: 100, damping: 15)"}, [P("M5 12h14"), P("M12 5v14")]),
    "folder": ("folder-open", {}, [
        P("m6 14 1.5-2.9A2 2 0 0 1 9.24 10H20a2 2 0 0 1 1.94 2.5l-1.54 6a2 2 0 0 1-1.95 1.5H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h3.9a2 2 0 0 1 1.69.9l.81 1.2a2 2 0 0 0 1.67.9H18a2 2 0 0 1 2 2v2",
          anim={"rotate": ".keys([0, -8, 6, -4, 0], duration: 0.6)"})]),
    "folderClosed": ("folder", {}, [
        P("M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z",
          anim={"rotate": ".keys([0, -8, 6, -4, 0], duration: 0.6)"})]),
    "search": ("search", {
        "x": ".keys([0, 0, -3, 0], duration: 1)", "y": ".keys([0, -4, 0, 0], duration: 1)"}, [
        P(circle(11, 11, 8)), P("m21 21-4.3-4.3")]),
    "spaces": ("copy", {}, [
        P(rect(8, 8, 14, 14, 2), anim={"x": ".spring(to: -3, stiffness: 160, damping: 17)", "y": ".spring(to: -3, stiffness: 160, damping: 17)"}),
        P("M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2", anim={"x": ".spring(to: 3, stiffness: 160, damping: 17)", "y": ".spring(to: 3, stiffness: 160, damping: 17)"})]),
    "download": ("download", {}, [
        P("M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"),
        P(poly(7, 10, 12, 15, 17, 10), anim={"y": ".spring(to: 2, stiffness: 200, damping: 10)"}),
        P(line(12, 15, 12, 3), anim={"y": ".spring(to: 2, stiffness: 200, damping: 10)"})]),
    "clock": ("history", {}, [
        P("M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8", origin="UnitPoint(x: 0.5, y: 0.5)", anim={"rotate": ".spring(to: -50, stiffness: 250, damping: 25)"}),
        P("M3 3v5h5", origin="UnitPoint(x: 1.8, y: 1.8)", anim={"rotate": ".spring(to: -50, stiffness: 250, damping: 25)"}),
        P(line(12, 12, 12, 7), origin="UnitPoint(x: 0, y: 1)", anim={"rotate": ".tween(to: -360, duration: 0.6, ease: .bezier(0.4, 0, 0.2, 1))"}),
        P(line(12, 12, 16, 14), origin="UnitPoint(x: 0, y: 0)", anim={"rotate": ".tween(to: -45, duration: 0.5)"})]),
    "archive": ("archive", {}, [
        P(rect(2, 3, 20, 5, 1), anim={"y": ".spring(to: -1.5, stiffness: 200, damping: 25)"}),
        P("M4 8v11a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8", morph="M4 11v9a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V11", anim={"morph": ".tween(to: 1, duration: 0.3)"}),
        P("M10 12h4", morph="M10 15h4", anim={"morph": ".tween(to: 1, duration: 0.3)"})]),
    "trash": ("trash", {}, [
        P("M3 6h18", anim={"y": ".spring(to: -1.5, stiffness: 500, damping: 30)"}),
        P("M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"),
        P("M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2", anim={"y": ".spring(to: -1.5, stiffness: 500, damping: 30)"})]),
    "sparkle": ("sparkles", {}, [
        P("M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z",
          anim={"y": ".keys([0, -1, 0, 0], duration: 1)", "fill": ".tween(to: 1, duration: 0.3)"}),
        *[P(d, anim={"opacity": ".keys([1, 0, 1, 0, 0, 0, 1], duration: 2)"}) for d in ("M20 3v4", "M22 5h-4", "M4 17v2", "M5 18H3")]]),
    "gear": ("settings", {"rotate": ".spring(to: 180, stiffness: 50, damping: 10)"}, [
        P("M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"),
        P(circle(12, 12, 3))]),
    "lock": ("lock", {
        "rotate": ".keys([-3, 1, -2, 0], duration: 1, ease: .bezier(0.4, 0, 0.2, 1))",
        "scale": ".keys([0.95, 1.05, 0.98, 1], duration: 1, ease: .bezier(0.4, 0, 0.2, 1))"}, [
        P(rect(3, 11, 18, 11, 2)),
        P("M7 11V7a5 5 0 0 1 10 0v4", anim={"pathLength": ".tween(to: 0.7, duration: 0.3, ease: .bezier(0.4, 0, 0.2, 1))"})]),
    "close": ("x", {}, [
        P("M18 6 6 18", anim={"pathLength": ".keys([0, 1], duration: 0.3)", "opacity": ".keys([0, 1], duration: 0.3)"}),
        P("m6 6 12 12", anim={"pathLength": ".keys([0, 1], duration: 0.3, delay: 0.2)", "opacity": ".keys([0, 1], duration: 0.3, delay: 0.2)"})]),
    "eye": ("eye", {}, [
        P("M2.062 12.348a1 1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 0 0 1-19.876 0",
          anim={"scaleY": ".keys([1, 0.1, 1], duration: 0.4)", "opacity": ".keys([1, 0.3, 1], duration: 0.4)"}),
        P(circle(12, 12, 3), anim={"scale": ".keys([1, 0.3, 1], duration: 0.4)", "opacity": ".keys([1, 0.3, 1], duration: 0.4)"})]),
    "shield": ("shield-check", {}, [
        P("M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"),
        P("m9 12 2 2 4-4", anim={"opacity": ".keys([0, 1], duration: 0.1)", "pathLength": ".keys([0, 1], duration: 0.4)", "scale": ".keys([0.5, 1], duration: 0.4)"})]),
    "adblock": ("ban", {}, [
        P(circle(12, 12, 10), anim={"opacity": ".keys([0, 1], duration: 0.1)", "pathLength": ".keys([0, 1], duration: 0.4)"}),
        P("m4.9 4.9 14.2 14.2", anim={"opacity": ".keys([0, 1], duration: 0.1, delay: 0.5)", "pathLength": ".keys([0, 1], duration: 0.4, delay: 0.5)"})]),
    "link": ("link", {}, [
        *[P(d, anim={"pathLength": ".keys([1, 0.97, 1, 0.97, 1], times: [0, 0.2, 0.4, 0.6, 1], duration: 1)",
                     "pathOffset": ".keys([0, 0.05, 0, 0.05, 0], times: [0, 0.2, 0.4, 0.6, 1], duration: 1)",
                     "rotate": ".keys([0, -5, 0], duration: 0.5)"})
          for d in ("M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71",
                    "M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71")]]),
    "key": ("keyboard", {}, [
        P(rect(2, 4, 20, 16, 2)),
        # Keys blink at staggered (fixed) delays, once each way, as the source's random stagger.
        *[P(d, anim={"opacity": f".keys([1, 0.2, 1, 0.2, 1], duration: 3, delay: {delay})"})
          for d, delay in (("M10 8h.01", 0.05), ("M12 12h.01", 0.25), ("M14 8h.01", 0.1), ("M16 12h.01", 0.4),
                           ("M18 8h.01", 0.3), ("M6 8h.01", 0.15), ("M7 16h10", 0.0), ("M8 12h.01", 0.35))]]),
    "ext": ("blocks", {}, [
        P("M10 21V8a1 1 0 0 0-1-1H4a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-5a1 1 0 0 0-1-1H3"),
        P("M14 3h7v7h-7z", anim={"x": ".spring(to: -4, stiffness: 300, damping: 25)", "y": ".spring(to: 4, stiffness: 300, damping: 25)"})]),
    "code": ("terminal", {}, [
        P(poly(4, 17, 10, 11, 4, 5)),
        P(line(12, 19, 20, 19), anim={"opacity": ".keys([1, 0, 1], duration: 0.8, ease: .linear, repeats: true)"})]),
    "wand": ("sliders-horizontal", {}, [
        *[P(line(x1, y1, x2, y2), line=(x1, y1, x2, y2), anim={k: f".spring(to: {v}, stiffness: 100, damping: 12, mass: 0.4)" for k, v in a.items()})
          for (x1, y1, x2, y2, a) in (
              (21, 4, 14, 4, {"x2": 10}), (10, 4, 3, 4, {"x1": 5}), (21, 12, 12, 12, {"x2": 18}),
              (8, 12, 3, 12, {"x1": 13}), (3, 20, 12, 20, {"x2": 4}), (16, 20, 21, 20, {"x1": 8}),
              (14, 2, 14, 6, {"x1": 9, "x2": 9}), (8, 10, 8, 14, {"x1": 14, "x2": 14}), (16, 18, 16, 22, {"x1": 8, "x2": 8}))]]),
    "expand": ("expand", {}, [
        P(d, anim={"x": f".spring(to: {dx}, stiffness: 250, damping: 25)", "y": f".spring(to: {dy}, stiffness: 250, damping: 25)"})
        for d, dx, dy in (("m21 21-6-6m6 6v-4.8m0 4.8h-4.8", 2, 2), ("M3 16.2V21m0 0h4.8M3 21l6-6", -2, 2),
                          ("M21 7.8V3m0 0h-4.8M21 3l-6 6", 2, -2), ("M3 7.8V3m0 0h4.8M3 3l6 6", -2, -2))]),
    "importFile": ("square-arrow-down", {}, [
        P(rect(3, 3, 18, 18, 2)),
        P("m8 12 4 4 4-4", anim={"y": ".keys([0, -3, 0], duration: 0.4)"}),
        P("M12 8v8", morph="M12 8v5", anim={"morph": ".keys([0, 1, 0], duration: 0.4)"})]),
    "users": ("users", {}, [
        P("M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"), P(circle(9, 7, 4)),
        *[P(d, anim={"x": ".keys([-6, 0], duration: 0.5, ease: .bezier(0.34, 1.56, 0.64, 1), delay: 0.1)"})
          for d in ("M22 21v-2a4 4 0 0 0-3-3.87", "M16 3.13a4 4 0 0 1 0 7.75")]]),
    "palette": ("palette", {}, [
        P("M12 2a1 1 0 0 0 0 20l.25 0a1.75 1.75 0 0 0 1.4-2.8l-.3-.4a1.75 1.75 0 0 1 1.4-2.8h2.25a5 5 0 0 0 5-5 10 9 0 0 0-10-9z",
          anim={"pathLength": ".keys([0, 1], duration: 0.45, ease: .bezier(0.65, 0, 0.35, 1))"}),
        *[P(circle(cx, cy, 0.5), anim={"scale": f".keys([0, 1.25, 1], times: [0, 0.6, 1], duration: 0.35, delay: {0.45 + i * 0.08:.2f})"})
          for i, (cx, cy) in enumerate(((6.5, 12.5), (8.5, 7.5), (13.5, 6.5), (17.5, 10.5)))]]),
    "smilePlus": ("smile-plus", {"scale": ".spring(to: 1.1, stiffness: 200, damping: 20)"}, [
        P("M22 11v1a10 10 0 1 1-9-10"), P("M8 14s1.5 2 4 2 4-2 4-2"),
        P(line(9, 9, 9.01, 9)), P(line(15, 9, 15.01, 9)),
        *[P(d, anim={"rotate": ".spring(to: 90, stiffness: 200, damping: 20, delay: 0.1)",
                     "scale": ".spring(to: 1.2, stiffness: 200, damping: 20, delay: 0.1)"})
          for d in ("M16 5h6", "M19 2v6")]]),
    # Plain Lucide (no animated version exists): a small nudge in the same spirit.
    "more": ("ellipsis (lucide)", {}, [
        P(circle(5, 12, 1), anim={"y": ".keys([0, -1.5, 0], duration: 0.4)"}),
        P(circle(12, 12, 1), anim={"y": ".keys([0, -1.5, 0], duration: 0.4, delay: 0.08)"}),
        P(circle(19, 12, 1), anim={"y": ".keys([0, -1.5, 0], duration: 0.4, delay: 0.16)"})]),
    "split": ("columns-2 (lucide)", {}, [
        P(rect(3, 3, 18, 18, 2)), P("M12 3v18", anim={"scaleY": ".keys([1, 0.7, 1], duration: 0.5)"})]),
    "bookmark": ("bookmark (lucide)", {"y": ".keys([0, -2, 0], duration: 0.45)"}, [
        P("m19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z")]),
    # Albor, the tab card's Pin and Ask Albor AI (5 Dec 2026; were only in the Swift file).
    "pin": ("pin (lucide)", {"y": ".keys([0, -1.5, 0], duration: 0.4)"}, [
        P("M12 17v5"),
        P("M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z")]),
    "chat": ("message-circle (lucide)", {"rotate": ".keys([0, -8, 4, 0], duration: 0.5)"}, [
        P("M7.9 20A9 9 0 1 0 4 16.1L2 22Z")]),
    # Albor, the application menu (15 Dec 2026): plain Lucide, a small nudge each.
    "window": ("app-window (lucide)", {"y": ".keys([0, -1.5, 0], duration: 0.4)"}, [
        P(rect(2, 4, 20, 16, 2)), P("M10 4v4"), P("M2 8h20"), P("M6 4v4")]),
    "eyeOff": ("eye-off (lucide)", {}, [
        P("M10.733 5.076a10.744 10.744 0 0 1 11.205 6.575 1 1 0 0 1 0 .696 10.747 10.747 0 0 1-1.444 2.49"),
        P("M14.084 14.158a3 3 0 0 1-4.242-4.242"),
        P("M17.479 17.499a10.75 10.75 0 0 1-15.417-5.151 1 1 0 0 1 0-.696 10.75 10.75 0 0 1 4.446-5.143"),
        P("m2 2 20 20")]),
    "undo": ("undo-2 (lucide)", {}, [
        P("M9 14 4 9l5-5", anim={"x": ".keys([0, -1.5, 0], duration: 0.4)"}),
        P("M4 9h10.5a5.5 5.5 0 0 1 5.5 5.5a5.5 5.5 0 0 1-5.5 5.5H11")]),
    "printer": ("printer (lucide)", {"y": ".keys([0, -1.5, 0], duration: 0.4)"}, [
        P("M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"),
        P("M6 9V3a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v6"), P(rect(6, 14, 12, 8, 1))]),
    "zoomIn": ("zoom-in (lucide)", {"scale": ".keys([1, 1.08, 1], duration: 0.4)"}, [
        P(circle(11, 11, 8)), P("m21 21-4.3-4.3"), P("M11 8v6"), P("M8 11h6")]),
    "zoomOut": ("zoom-out (lucide)", {"scale": ".keys([1, 0.92, 1], duration: 0.4)"}, [
        P(circle(11, 11, 8)), P("m21 21-4.3-4.3"), P("M8 11h6")]),
    "scan": ("scan (lucide)", {"scale": ".keys([1, 0.92, 1], duration: 0.4)"}, [
        P("M3 7V5a2 2 0 0 1 2-2h2"), P("M17 3h2a2 2 0 0 1 2 2v2"),
        P("M21 17v2a2 2 0 0 1-2 2h-2"), P("M7 21H5a2 2 0 0 1-2-2v-2")]),
    "translate": ("languages (lucide)", {"scale": ".keys([1, 1.08, 1], duration: 0.4)"}, [
        P("m5 8 6 6"), P("m4 14 6-6 2-3"), P("M2 5h12"), P("M7 2h1"), P("m22 22-5-10-5 10"), P("M14 18h6")]),
    "mic": ("mic (lucide)", {"scale": ".keys([1, 1.08, 1], duration: 0.4)"}, [
        P(rect(9, 2, 6, 13, 3)), P("M19 10v2a7 7 0 0 1-14 0v-2"), P("M12 19v3")]),
    "command": ("command (lucide)", {"rotate": ".keys([0, -6, 4, 0], duration: 0.5)"}, [
        P("M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3")]),
}

# Albor, 19 Dec 2026: the chrome's one icon family. These replace the SF Symbols the chrome used;
# plain Lucide shapes (ISC), no motion. Paths are the lucide-react 1.18.0 icon nodes.
ICONS.update({
    "chevronUp": ("chevron-up", {}, [
        P("m18 15-6-6-6 6")]),
    "chevronsUpDown": ("chevrons-up-down", {}, [
        P("m7 15 5 5 5-5"),
        P("m7 9 5-5 5 5")]),
    "check": ("check", {}, [
        P("M20 6 9 17l-5-5")]),
    "circleCheck": ("circle-check", {}, [
        P(circle(12, 12, 10)),
        P("m9 12 2 2 4-4")]),
    "circleX": ("circle-x", {}, [
        P(circle(12, 12, 10)),
        P("m15 9-6 6"),
        P("m9 9 6 6")]),
    "circleArrowDown": ("circle-arrow-down", {}, [
        P(circle(12, 12, 10)),
        P("M12 8v8"),
        P("m8 12 4 4 4-4")]),
    "arrowLeft": ("arrow-left", {}, [
        P("m12 19-7-7 7-7"),
        P("M19 12H5")]),
    "arrowRight": ("arrow-right", {}, [
        P("M5 12h14"),
        P("m12 5 7 7-7 7")]),
    "arrowDown": ("arrow-down", {}, [
        P("M12 5v14"),
        P("m19 12-7 7-7-7")]),
    "arrowUpRight": ("arrow-up-right", {}, [
        P("M7 7h10v10"),
        P("M7 17 17 7")]),
    "arrowLeftRight": ("arrow-left-right", {}, [
        P("M8 3 4 7l4 4"),
        P("M4 7h16"),
        P("m16 21 4-4-4-4"),
        P("M20 17H4")]),
    "star": ("star", {}, [
        P("M11.525 2.295a.53.53 0 0 1 .95 0l2.31 4.679a2.123 2.123 0 0 0 1.595 1.16l5.166.756a.53.53 0 0 1 .294.904l-3.736 3.638a2.123 2.123 0 0 0-.611 1.878l.882 5.14a.53.53 0 0 1-.771.56l-4.618-2.428a2.122 2.122 0 0 0-1.973 0L6.396 21.01a.53.53 0 0 1-.77-.56l.881-5.139a2.122 2.122 0 0 0-.611-1.879L2.16 9.795a.53.53 0 0 1 .294-.906l5.165-.755a2.122 2.122 0 0 0 1.597-1.16z")]),
    "play": ("play", {}, [
        P("M5 5a2 2 0 0 1 3.008-1.728l11.997 6.998a2 2 0 0 1 .003 3.458l-12 7A2 2 0 0 1 5 19z")]),
    "pause": ("pause", {}, [
        P(rect(14, 3, 5, 18, 1)),
        P(rect(5, 3, 5, 18, 1))]),
    "stop": ("square", {}, [
        P(rect(3, 3, 18, 18, 2))]),
    "skipForward": ("skip-forward", {}, [
        P("M21 4v16"),
        P("M6.029 4.285A2 2 0 0 0 3 6v12a2 2 0 0 0 3.029 1.715l9.997-5.998a2 2 0 0 0 .003-3.432z")]),
    "rotateCcw": ("rotate-ccw", {}, [
        P("M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"),
        P("M3 3v5h5")]),
    "timer": ("timer", {}, [
        P(line(10, 2, 14, 2)),
        P(line(12, 14, 15, 11)),
        P(circle(12, 14, 8))]),
    "globe": ("globe", {}, [
        P(circle(12, 12, 10)),
        P("M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"),
        P("M2 12h20")]),
    "minus": ("minus", {}, [
        P("M5 12h14")]),
    "copy": ("copy", {}, [
        P(rect(8, 8, 14, 14, 2)),
        P("M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2")]),
    "share": ("share", {}, [
        P("M12 2v13"),
        P("m16 6-4-4-4 4"),
        P("M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8")]),
    "camera": ("camera", {}, [
        P("M13.997 4a2 2 0 0 1 1.76 1.05l.486.9A2 2 0 0 0 18.003 7H20a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2h1.997a2 2 0 0 0 1.759-1.048l.489-.904A2 2 0 0 1 10.004 4z"),
        P(circle(12, 13, 3))]),
    "volume": ("volume-2", {}, [
        P("M11 4.702a.705.705 0 0 0-1.203-.498L6.413 7.587A1.4 1.4 0 0 1 5.416 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.416a1.4 1.4 0 0 1 .997.413l3.383 3.384A.705.705 0 0 0 11 19.298z"),
        P("M16 9a5 5 0 0 1 0 6"),
        P("M19.364 18.364a9 9 0 0 0 0-12.728")]),
    "volumeOff": ("volume-x", {}, [
        P("M11 4.702a.705.705 0 0 0-1.203-.498L6.413 7.587A1.4 1.4 0 0 1 5.416 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.416a1.4 1.4 0 0 1 .997.413l3.383 3.384A.705.705 0 0 0 11 19.298z"),
        P(line(22, 9, 16, 15)),
        P(line(16, 9, 22, 15))]),
    "lockOpen": ("lock-open", {}, [
        P(rect(3, 11, 18, 11, 2)),
        P("M7 11V7a5 5 0 0 1 9.9-1")]),
    "equal": ("equal", {}, [
        P(line(5, 9, 19, 9)),
        P(line(5, 15, 19, 15))]),
    "pip": ("picture-in-picture-2", {}, [
        P("M21 9V6a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2v10c0 1.1.9 2 2 2h4"),
        P(rect(12, 13, 10, 7, 2))]),
    "pipExit": ("picture-in-picture", {}, [
        P("M2 10h6V4"),
        P("m2 4 6 6"),
        P("M21 10V7a2 2 0 0 0-2-2h-7"),
        P("M3 14v2a2 2 0 0 0 2 2h3"),
        P(rect(12, 14, 10, 7, 1))]),
    "keyboard": ("keyboard", {}, [
        P("M10 8h.01"),
        P("M12 12h.01"),
        P("M14 8h.01"),
        P("M16 12h.01"),
        P("M18 8h.01"),
        P("M6 8h.01"),
        P("M7 16h10"),
        P("M8 12h.01"),
        P(rect(2, 4, 20, 16, 2))]),
    "triangleAlert": ("triangle-alert", {}, [
        P("m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"),
        P("M12 9v4"),
        P("M12 17h.01")]),
    "listFilter": ("list-filter", {}, [
        P("M2 5h20"),
        P("M6 12h12"),
        P("M9 19h6")]),
    "moonStar": ("moon-star", {}, [
        P("M18 5h4"),
        P("M20 3v4"),
        P("M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401")]),
    "cornerDownLeft": ("corner-down-left", {}, [
        P("M20 4v7a4 4 0 0 1-4 4H4"),
        P("m9 10-5 5 5 5")]),
    "copyPlus": ("copy-plus", {}, [
        P(line(15, 12, 15, 18)),
        P(line(12, 15, 18, 15)),
        P(rect(8, 8, 14, 14, 2)),
        P("M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2")]),
    "paintbrush": ("paintbrush", {}, [
        P("m14.622 17.897-10.68-2.913"),
        P("M18.376 2.622a1 1 0 1 1 3.002 3.002L17.36 9.643a.5.5 0 0 0 0 .707l.944.944a2.41 2.41 0 0 1 0 3.408l-.944.944a.5.5 0 0 1-.707 0L8.354 7.348a.5.5 0 0 1 0-.707l.944-.944a2.41 2.41 0 0 1 3.408 0l.944.944a.5.5 0 0 0 .707 0z"),
        P("M9 8c-1.804 2.71-3.97 3.46-6.583 3.948a.507.507 0 0 0-.302.819l7.32 8.883a1 1 0 0 0 1.185.204C12.735 20.405 16 16.792 16 15")]),
    "repeatAll": ("repeat", {}, [
        P("m17 2 4 4-4 4"),
        P("M3 11v-1a4 4 0 0 1 4-4h14"),
        P("m7 22-4-4 4-4"),
        P("M21 13v1a4 4 0 0 1-4 4H3")]),
    "moon": ("moon", {}, [
        P("M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401")]),
    "sun": ("sun", {}, [
        P(circle(12, 12, 4)),
        P("M12 2v2"),
        P("M12 20v2"),
        P("m4.93 4.93 1.41 1.41"),
        P("m17.66 17.66 1.41 1.41"),
        P("M2 12h2"),
        P("M20 12h2"),
        P("m6.34 17.66-1.41 1.41"),
        P("m19.07 4.93-1.41 1.41")]),
    "bell": ("bell", {}, [
        P("M10.268 21a2 2 0 0 0 3.464 0"),
        P("M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326")]),
    "bellOff": ("bell-off", {}, [
        P("M10.268 21a2 2 0 0 0 3.464 0"),
        P("M17 17H4a1 1 0 0 1-.74-1.673C4.59 13.956 6 12.499 6 8a6 6 0 0 1 .258-1.742"),
        P("m2 2 20 20"),
        P("M8.668 3.01A6 6 0 0 1 18 8c0 2.687.77 4.653 1.707 6.05")]),
    "contrast": ("contrast", {}, [
        P(circle(12, 12, 10)),
        P("M12 18a6 6 0 0 0 0-12v12z")]),
    "move": ("move", {}, [
        P("M12 2v20"),
        P("m15 19-3 3-3-3"),
        P("m19 9 3 3-3 3"),
        P("M2 12h20"),
        P("m5 9-3 3 3 3"),
        P("m9 5 3-3 3 3")]),
    "wandSparkles": ("wand-sparkles", {}, [
        P("m21.64 3.64-1.28-1.28a1.21 1.21 0 0 0-1.72 0L2.36 18.64a1.21 1.21 0 0 0 0 1.72l1.28 1.28a1.2 1.2 0 0 0 1.72 0L21.64 5.36a1.2 1.2 0 0 0 0-1.72"),
        P("m14 7 3 3"),
        P("M5 6v4"),
        P("M19 14v4"),
        P("M10 2v2"),
        P("M7 8H3"),
        P("M21 16h-4"),
        P("M11 3H9")]),
    "hand": ("hand", {}, [
        P("M18 11V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2"),
        P("M14 10V4a2 2 0 0 0-2-2a2 2 0 0 0-2 2v2"),
        P("M10 10.5V6a2 2 0 0 0-2-2a2 2 0 0 0-2 2v8"),
        P("M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15")]),
    "hammer": ("hammer", {}, [
        P("m15 12-9.373 9.373a1 1 0 0 1-3.001-3L12 9"),
        P("m18 15 4-4"),
        P("m21.5 11.5-1.914-1.914A2 2 0 0 1 19 8.172v-.344a2 2 0 0 0-.586-1.414l-1.657-1.657A6 6 0 0 0 12.516 3H9l1.243 1.243A6 6 0 0 1 12 8.485V10l2 2h1.172a2 2 0 0 1 1.414.586L18.5 14.5")]),
    "gitPull": ("git-pull-request-arrow", {}, [
        P(circle(5, 6, 3)),
        P("M5 9v12"),
        P(circle(19, 18, 3)),
        P("m15 9-3-3 3-3"),
        P("M12 6h5a2 2 0 0 1 2 2v7")]),

})

# The filled (selected) look: which parts go solid and which are cut out as holes.
# Icons left out keep their lines when selected (no silhouette to fill: arrows, plus, close).
ROLES = {
    "sidebar": {0: "solid", 1: "hole", 2: "hole"},
    "sidebarOpen": {0: "solid", 1: "hole", 2: "hole"},
    "notes": {0: "solid", 1: "hole", 2: "hole"},
    "library": {0: "solid"},
    "folder": {0: "solid"},
    "folderClosed": {0: "solid"},
    "spaces": {0: "solid"},
    "download": {},
    "clock": {0: "solid", 2: "hole", 3: "hole"},
    "archive": {0: "solid", 1: "solid", 2: "hole"},
    "trash": {1: "solid"},
    "sparkle": {0: "solid"},
    "gear": {0: "solid", 1: "hole"},
    "lock": {0: "solid"},
    "eye": {0: "solid", 1: "hole"},
    "shield": {0: "solid", 1: "hole"},
    "adblock": {0: "solid", 1: "hole"},
    "key": {0: "solid", **{i: "hole" for i in range(1, 9)}},
    "ext": {0: "solid", 1: "solid"},
    "importFile": {0: "solid", 1: "hole", 2: "hole"},
    "split": {0: "solid", 1: "hole"},
    "bookmark": {0: "solid"},
    "pin": {1: "solid"},
    "chat": {0: "solid"},
    "mic": {0: "solid"},
    "users": {0: "solid", 1: "solid", 2: "solid", 3: "solid"},
    "star": {0: "solid"},
    "play": {0: "solid"},
    "pause": {0: "solid", 1: "solid"},
    "stop": {0: "solid"},
    "moon": {0: "solid"},
    "circleCheck": {0: "solid", 1: "hole"},
    "circleX": {0: "solid", 1: "hole", 2: "hole"},
    "palette": {0: "solid", 1: "hole", 2: "hole", 3: "hole", 4: "hole"},
}
for _name, _roles in ROLES.items():
    for _i, _r in _roles.items():
        ICONS[_name][2][_i]["role"] = _r

def swift_anim(anim):
    if not anim:
        return "[:]"
    return "[" + ", ".join(f".{k}: {v}" for k, v in anim.items()) + "]"

def swift():
    out = ["// Licensed under GPL-3.0. See LICENSE.",
           "// GENERATED by scripts/albor/icons/gen.py: edit the table there, not this file.",
           "//",
           "// Shapes: Lucide (ISC, (c) Lucide Icons and Contributors; Feather-derived icons MIT,",
           "// (c) 2013-present Cole Bemis). Animations: lucide-animated (MIT, (c) 2024-2026 pqoqubbw).",
           "",
           "import SwiftUI", "",
           "public enum AlborIconName: String, CaseIterable, Sendable {"]
    out += [f"    case {n}" for n in ICONS]
    out += ["", "    public var spec: AlborIconSpec {", "        switch self {"]
    for n in ICONS:
        out.append(f"        case .{n}: Self.{n}Spec")
    out += ["        }", "    }", ""]
    for n, (src, whole, parts) in ICONS.items():
        out.append(f"    // {src}")
        out.append(f"    private static let {n}Spec = AlborIconSpec(parts: [")
        for p in parts:
            args = [json.dumps(p["d"])]
            if "morph" in p: args.append(f"morphTo: {json.dumps(p['morph'])}")
            if "line" in p: args.append("line: (" + ", ".join(str(float(v)) for v in p["line"]) + ")")
            if "origin" in p: args.append(f"origin: {p['origin']}")
            if p.get("anim"): args.append(f"anim: {swift_anim(p['anim'])}")
            if p.get("role"): args.append(f"role: .{p['role']}")
            out.append(f"        AlborIconPart({', '.join(args)}),")
        out.append(f"    ], whole: {swift_anim(whole)})")
        out.append("")
    out.append("}")
    return "\n".join(out) + "\n"

def svgs():
    base = os.path.join(ROOT, "Nook/Assets.xcassets/AlborIcons")
    for n, (_, _, parts) in ICONS.items():
        n = {"forward": "fwd", "importFile": "import"}.get(n, n)   # the asset names the app already uses
        d = os.path.join(base, f"{n}.imageset")
        os.makedirs(d, exist_ok=True)
        for f in os.listdir(d):
            if f.endswith(".svg"): os.remove(os.path.join(d, f))
        body = "".join(f'<path d="{p["d"]}"/>' for p in parts)
        open(os.path.join(d, f"{n}.svg"), "w").write(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="16" height="16" fill="none" '
            'stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + body + '</svg>')
        json.dump({"images": [{"filename": f"{n}.svg", "idiom": "universal"}], "info": {"author": "xcode", "version": 1},
                   "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"}},
                  open(os.path.join(d, "Contents.json"), "w"), indent=2)

if __name__ == "__main__":
    open(os.path.join(ROOT, "Packages/NookUI/Sources/NookUI/AlborIcon/AlborIconSpecs.swift"), "w").write(swift())
    svgs()
    print(f"{len(ICONS)} icons")
