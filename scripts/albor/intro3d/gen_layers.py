# Licensed under GPL-3.0. See LICENSE.
#
# Draws the intro's paper layers (v2) from timeline.py's staging:
#
#   Blender --background --python gen_layers.py -- [--out layers/] [--scale 1.0]
#
# Each layer gets two images:
#   <name>.png     neutral paper: grey value = the paper's grain and mottle, alpha = the torn cut-out
#   <name>-fx.png  R = rim (the backlit band just inside the torn edge), G = the torn edge's white
#                  fibre fringe; the Blender scene turns these into the gold rim light and the
#                  lighter paper core you see along a real torn edge.
# Plus staging.png: a flat composite of the final frame, for checking the staging before rendering.

import os, sys, math
import numpy as np
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import timeline as tl

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default):
    return argv[argv.index(name) + 1] if name in argv else default

OUT = arg("--out", os.path.join(HERE, "layers"))
SCALE = float(arg("--scale", "1.0"))
os.makedirs(OUT, exist_ok=True)
W, H = int(2400 * SCALE), int(1600 * SCALE)
CW, CH = int(1600 * SCALE), int(600 * SCALE)
PX = SCALE                      # edge widths are given in pixels at scale 1


def smooth(f):
    return f * f * (3 - 2 * f)


def value_noise(h, w, cy, cx, rng):
    gh, gw = int(h / cy) + 3, int(w / cx) + 3
    g = rng.uniform(-1, 1, (gh, gw)).astype(np.float32)
    ys = np.arange(h) / cy
    xs = np.arange(w) / cx
    y0, x0 = ys.astype(int), xs.astype(int)
    fy, fx = smooth(ys - y0)[:, None], smooth(xs - x0)[None, :]
    a = g[np.ix_(y0, x0)]
    b = g[np.ix_(y0, x0 + 1)]
    c = g[np.ix_(y0 + 1, x0)]
    d = g[np.ix_(y0 + 1, x0 + 1)]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def paper(h, w, seed, strength=1.0):
    """Handmade paper: soft cloudy mottle, crossing fibres and a fine tooth."""
    rng = np.random.default_rng(seed)
    s = SCALE
    mottle = sum(value_noise(h, w, c * s, c * s, rng) * g for c, g in [(380, 1), (170, .55), (80, .3), (36, .18)]) / 2.03
    fib1 = value_noise(h, w, 2.2 * s, 26 * s, rng)
    fib2 = value_noise(h, w, 26 * s, 2.2 * s, rng)
    fib3 = value_noise(h, w, 5 * s, 60 * s, rng)
    tooth = value_noise(h, w, 2.6 * s, 2.6 * s, rng)
    grain = rng.normal(0, 1, (h, w)).astype(np.float32)
    # a few longer, brighter fibres caught in the sheet
    strands = np.clip(value_noise(h, w, 1.6 * s, 90 * s, rng) * 3 - 2.2, 0, 1)
    lum = 0.80 + strength * (0.13 * mottle + 0.016 * fib1 + 0.016 * fib2 + 0.035 * fib3
                             + 0.03 * tooth + 0.012 * grain + 0.06 * strands)
    return np.clip(lum, 0, 1).astype(np.float32)


def torn(rows, edge, cols_noise_seed, below=True, rim_width=9.0, rim_gain=None, fringe=(3, 8)):
    """Alpha, rim and fringe for a sheet torn along `edge` (a row per column).
    below=True: paper below the edge (hills); False: paper above it (sky bands)."""
    rng = np.random.default_rng(cols_noise_seed)
    w = edge.shape[0]
    d = (rows - edge[None, :]) if below else (edge[None, :] - rows)      # px into the paper
    alpha = np.clip(d + 0.5, 0, 1)
    fw = fringe[0] * PX + (fringe[1] - fringe[0]) * PX * (value_noise(1, w, 1, 14 * PX, rng)[0] * .5 + .5)
    fibre = value_noise(rows.shape[0], w, 1.4 * PX, 1.4 * PX, rng) * .5 + .5
    fr = np.clip(fw[None, :] - d, 0, 1) * np.clip(d + 1, 0, 1) * (0.65 + 0.35 * fibre)
    # loose fibres standing off the edge
    hair = np.clip(value_noise(rows.shape[0], w, 1.2 * PX, 2.0 * PX, rng) * 2.4 - 1.3, 0, 1)
    off = (d < 0) & (d > -4 * PX)
    hair = np.where(off, hair * np.clip(1 + d / (4 * PX), 0, 1), 0)
    alpha = np.maximum(alpha, 0.75 * hair)
    fr = np.maximum(fr, hair)
    rim = np.exp(-np.clip(d, 0, None) / (rim_width * PX)) * np.clip(d + 1.5, 0, 1)
    rim = np.maximum(rim, hair * 0.5)
    if rim_gain is not None:
        rim = rim * rim_gain[None, :]
    return alpha.astype(np.float32), rim.astype(np.float32), fr.astype(np.float32)


def fz_to_row(fz):
    v = 0.5 - fz * tl.CARD_ASPECT / (tl.ASPECT * tl.CARD_WS)
    return v * H


def save(name, rgba):
    h, w = rgba.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels.foreach_set(np.ascontiguousarray(rgba[::-1], dtype=np.float32).ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def write_layer(name, lum, alpha, rim, fringe):
    rgba = np.dstack([lum, lum, lum, alpha])
    save(name, rgba)
    fx = np.dstack([np.clip(rim, 0, 1), np.clip(fringe, 0, 1), np.zeros_like(rim), np.ones_like(rim)])
    save(name + "-fx", fx)


cols_fx = ((np.arange(W) + 0.5) / W - 0.5) * tl.CARD_WS
rows = np.arange(H, dtype=np.float32)[:, None]
sun_gain = lambda width: (0.3 + 0.7 * np.exp(-(cols_fx / width) ** 2)).astype(np.float32)
flat = {}            # for the staging composite: name -> (lum, alpha, rim) in card space

for layer in tl.LAYERS:
    name, kind, seed = layer["name"], layer["kind"], layer["seed"]
    print("layer", name)
    if kind == "back":
        # No paper behind everything: just the dawn air, a smooth out-of-focus glow brightest on
        # the horizon under the sun and falling off to the top of the sky.
        rng = np.random.default_rng(seed)
        fz = (0.5 - rows / H) * tl.ASPECT * tl.CARD_WS / tl.CARD_ASPECT
        fxg = cols_fx[None, :]
        horizon = np.exp(-(fxg / 0.75) ** 2 - ((fz + 0.04) / 0.16) ** 2)
        wide = np.exp(-(fxg / 1.1) ** 2 - ((fz + 0.02) / 0.45) ** 2)
        sky = np.clip(1 - (fz + 0.05) / 0.85, 0, 1) ** 1.6
        lum = 0.06 + 0.16 * sky + 0.33 * wide + 0.45 * horizon
        lum = lum + rng.normal(0, 0.004, lum.shape)            # dither, no banding
        lum = np.clip(lum, 0, 1).astype(np.float32)
        alpha = np.ones_like(lum)
        write_layer(name, lum, alpha, np.zeros_like(lum), np.zeros_like(lum))
        flat[name] = (lum, alpha, np.zeros_like(lum))
        continue
    if kind == "cloud":
        rng = np.random.default_rng(seed)
        u = (np.arange(CW) + 0.5) / CW
        env = np.sin(math.pi * np.clip((u - 0.03) / 0.94, 0, 1)) ** 0.55
        puffs = np.zeros_like(u)
        for _ in range(7):
            # broad, rounded billows: a long paper cloud, not a peak
            c, wd, amp = rng.uniform(0.12, 0.88), rng.uniform(0.07, 0.16), rng.uniform(0.04, 0.11)
            puffs += amp * np.sqrt(np.clip(1 - ((u - c) / wd) ** 2, 0, 1))
        k = 0.35 if layer.get("thin") else 1.0
        x = (u - 0.5) * 2
        top = 0.64 - env * k * (0.10 + puffs + 0.03 * tl.fbm1d(x, seed, 0.2, 4)) - tl.edge_detail(x, seed + 2, 0.5) * 2
        bot = 0.64 + env * k * (0.05 + 0.025 * tl.fbm1d(x, seed + 7, 0.25, 3)) + tl.edge_detail(x, seed + 4, 0.4) * 2
        top_px, bot_px = top * CH, bot * CH
        crow = np.arange(CH, dtype=np.float32)[:, None]
        a1, r1, f1 = torn(crow, top_px, seed + 100, below=True, rim_width=2.2)
        a2, r2, f2 = torn(crow, bot_px, seed + 200, below=False, rim_width=5.5)
        alpha = np.minimum(a1, a2) * (bot_px > top_px + 1)[None, :]
        rim = np.clip(r2 * 1.0 + r1 * 0.25, 0, 1) * alpha
        fringe = np.clip(f1 + f2, 0, 1) * alpha
        lum = paper(CH, CW, seed, strength=1.4)
        write_layer(name, lum, alpha, rim, fringe)
        flat[name] = (lum, alpha, rim)
        continue
    fx = cols_fx
    if kind == "band":
        edge = fz_to_row(tl.band_profile(layer, fx))
        alpha, rim, fringe = torn(rows, edge, seed + 50, below=False, rim_width=3, rim_gain=sun_gain(0.5))
        lum = paper(H, W, seed, strength=1.6)
    elif kind == "mountain":
        edge = fz_to_row(tl.mountain_profile(layer, fx))
        alpha, rim, fringe = torn(rows, edge, seed + 50, rim_width=2.5, rim_gain=sun_gain(0.3))
        lum = paper(H, W, seed, strength=1.3)
    else:
        edge = fz_to_row(tl.ridge_profile(layer, fx))
        near = 1 - tl.depth01(layer)
        alpha, rim, fringe = torn(rows, edge, seed + 50, rim_width=2.6 + 2.4 * near,
                                  rim_gain=sun_gain(0.28 + 0.25 * near), fringe=(3 + 2 * near, 8 + 5 * near))
        lum = paper(H, W, seed, strength=1.5)
    write_layer(name, lum, alpha, rim, fringe)
    flat[name] = (lum, alpha, rim)

# ---------------------------------------------------------------- staging check
FW, FH = 960, 600
fxs = (np.arange(FW) + 0.5) / FW - 0.5
fzs = 0.5 - (np.arange(FH) + 0.5) / FH
canvas = np.zeros((FH, FW, 3), np.float32)
gold = np.array([0.95, 0.72, 0.35], np.float32)
def tone(layer):
    t = tl.depth01(layer)
    near, far = np.array([0.06, 0.055, 0.05]), np.array([0.34, 0.29, 0.24])
    return (near + (far - near) * t ** 0.8).astype(np.float32)
for layer in tl.LAYERS:
    lum, alpha, rim = flat[layer["name"]]
    if layer["kind"] == "cloud":
        fw, fh = tl.frame_size(tl.distance(layer))
        cw = layer["w"]
        chh = cw * (CH / CW) * tl.ASPECT
        u = (fxs - layer["x"]) / cw + 0.5
        v = 0.5 - (fzs - layer["z"]) / chh
    else:
        u = fxs / tl.CARD_WS + 0.5
        v = 0.5 - fzs * tl.CARD_ASPECT / (tl.ASPECT * tl.CARD_WS)
    ok_u, ok_v = (u >= 0) & (u < 1), (v >= 0) & (v < 1)
    hh, ww = lum.shape
    ui = np.clip((u * ww).astype(int), 0, ww - 1)
    vi = np.clip((v * hh).astype(int), 0, hh - 1)
    mask = (ok_v[:, None] & ok_u[None, :]).astype(np.float32)
    a = alpha[np.ix_(vi, ui)] * mask
    col = lum[np.ix_(vi, ui)][..., None] * tone(layer)[None, None, :] + rim[np.ix_(vi, ui)][..., None] * gold * 0.8 * layer.get("rim", 0.5)
    canvas = canvas * (1 - a[..., None]) + col * a[..., None]
    if layer["name"] == "mountains":
        # the sun sits between the mountains and the far ridge
        sx, sz = 0.0, tl.SUN_REST_FZ
        r = np.sqrt((fxs[None, :] - sx) ** 2 * tl.ASPECT ** 2 + (fzs[:, None] - sz) ** 2)
        disc = np.clip((0.12 - r) * 300, 0, 1)
        canvas = canvas * (1 - disc[..., None]) + gold * disc[..., None]
canvas = np.clip(canvas, 0, 1) ** (1 / 2.2)
save("staging", np.dstack([canvas, np.ones((FH, FW), np.float32)]))
print("done ->", OUT)
