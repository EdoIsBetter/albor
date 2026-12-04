# Licensed under GPL-3.0. See LICENSE.
#
# The intro's staging, shared by gen_layers.py (draws the paper), build.py (the Blender scene) and
# sound.py (the soundtrack): where each layer sits, the shape of its torn edge, and the camera's
# path, so picture and sound land on the same frames.
#
# Staging (v2, 29 Nov 2026): a stage of paper "wings", left and right in turn, stepping down
# toward a notch in the far ridge where the sun rises. The camera starts deep inside the stage,
# low, with most layers behind it, and dollies back 23 m: each layer sweeps in from behind the
# lens, rising out of the bottom corners toward the centre, and settles into place, until the
# whole landscape has come together around the sun.
#
# Coordinates: the camera looks along +Y. A layer's shape is given in fractions of the final
# frame at that layer's distance: fx (-0.5 left edge, +0.5 right), fz (-0.5 bottom, +0.5 top).

import math
import numpy as np

FPS = 30
LENGTH = 17.0                      # 0-14 s the scene, 14-15.4 s it clears, then the app's hand-off
HOLD_END = 14.0                    # the camera is locked from here: the app's mark lines up exactly
SENSOR_W, FOCAL = 36.0, 35.0
ASPECT = 1.6                       # the rendered frame, width / height
CARD_WS = 1.35                     # cards are this many frame widths wide
CARD_ASPECT = 1.5                  # card images are 2400 x 1600

CAM_Y0, CAM_Y1 = 14.0, -9.0        # start deep in the stage, end 23 m back
CAM_Z0 = -1.75                     # starts low, inside the cloud sea, and rises out of it
CAM_X0 = -0.35                     # and a little left, for parallax
FINAL_Y = CAM_Y1

SUN_Y = 18.0
SUN_REST_FZ = 0.5 - 0.461          # where the welcome screen's mark sits
SUN_RISE = (3.0, 12.0)


def frame_size(distance):
    fw = distance * SENSOR_W / FOCAL
    return fw, fw / ASPECT


# ---------------------------------------------------------------- camera path
def _smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _path_table():
    t = np.linspace(0, LENGTH, 4801)
    main = (t + 0.25) ** 1.7 * np.clip(12.4 - t, 0, None) ** 1.5
    creep = _smoothstep(10, 12.5, t) * (1 - _smoothstep(12.5, HOLD_END, t))
    dt = t[1] - t[0]
    im = np.concatenate([[0], np.cumsum((main[1:] + main[:-1]) / 2 * dt)])
    ic = np.concatenate([[0], np.cumsum((creep[1:] + creep[:-1]) / 2 * dt)])
    total = CAM_Y0 - CAM_Y1
    creep_travel = 0.3                         # never quite still: a slow drift into the hold
    b = creep_travel / ic[-1]
    a = (total - creep_travel) / im[-1]
    dist = a * im + b * ic
    return t, dist / total


_T, _P = _path_table()


def progress(t):
    """0 at the start of the dolly, 1 at the end."""
    return float(np.interp(t, _T, _P))


def camera(t):
    p = progress(t)
    return (CAM_X0 * (1 - p) ** 1.5, CAM_Y0 + (CAM_Y1 - CAM_Y0) * p, CAM_Z0 * (1 - p) ** 1.3)


def time_at_y(y):
    ys = CAM_Y0 + (CAM_Y1 - CAM_Y0) * _P
    return float(np.interp(-y, -ys, _T))


# ---------------------------------------------------------------- shapes
def noise1d(x, seed, spacing):
    """Smooth value noise along x (in frame fractions), in [-1, 1]."""
    rng = np.random.default_rng(seed)
    grid = rng.uniform(-1, 1, 400)
    g = (x + 2.0) / spacing
    i = np.floor(g).astype(int) % 399
    f = g - np.floor(g)
    f = f * f * (3 - 2 * f)
    return grid[i] * (1 - f) + grid[i + 1] * f


def fbm1d(x, seed, spacing, octaves=5, gain=0.5):
    out = np.zeros_like(x)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        out += amp * noise1d(x, seed + 17 * o, spacing / 2 ** o)
        total += amp
        amp *= gain
    return out / total


def pines(fx, base, trees):
    """Paper-cut pines on a ridge: each (x, width, height) in fx and fz units. The outline is a
    tapering stack of four tiers, each flaring out at its lower edge, on a short trunk."""
    out = base.copy()
    levels = np.linspace(0, 1, 240)                        # height fraction, 0 = ground
    from_top = 1 - levels
    tier = (from_top * 4) % 1
    half = from_top * (0.5 + 0.5 * tier ** 1.4)
    half = np.where(levels < 0.12, 0.07, half)             # the trunk
    for x0, w, hgt in trees:
        dx = np.abs(fx - x0) / (w * 1.5)
        ground = float(np.interp(x0, fx, base))
        reach = half[None, :] >= dx[:, None]
        top = np.where(reach.any(axis=1), levels[np.argmax(reach * levels[None, :], axis=1)], -1.0)
        out = np.maximum(out, np.where(top >= 0, ground + top * hgt, -9.0))
    return out


def edge_detail(fx, seed, scale=1.0):
    """The torn look: gentle undulation, small tears and a fine ragged edge."""
    return scale * (0.022 * fbm1d(fx, seed, 0.55, 4)
                    + 0.006 * fbm1d(fx, seed + 5, 0.06, 3)
                    + 0.0022 * noise1d(fx, seed + 9, 0.006)
                    + 0.0005 * noise1d(fx, seed + 11, 0.0018))


def wing(fx, side, top, low, knee, seed, p=1.35, trees=()):
    if side == "L":
        s = 1 - _smoothstep(-0.675, knee, fx)
    else:
        s = _smoothstep(knee, 0.675, fx)
    base = low + (top - low) * s ** p + edge_detail(fx, seed)
    return pines(fx, base, trees)


# Every layer, far to near. kind: back | band | mountain | ridge | cloud. depth is used for haze.
LAYERS = [
    dict(name="mountains", kind="mountain", y=22.0, seed=5, rim=0.6),
    # clouds: x, z in final-frame fractions at their distance, w = width in frame widths
    dict(name="cloud1", kind="cloud", y=25.0, seed=21, x=-0.30, z=0.30, w=0.46, rim=0.9),
    dict(name="cloud2", kind="cloud", y=21.0, seed=22, x=0.30, z=0.20, w=0.42, rim=1.0),
    dict(name="ridge1", kind="ridge", y=16.0, seed=31, rim=1.0,
         shape=dict(kind="notch", center=-0.075, edge=0.0)),
    dict(name="cloud3", kind="cloud", y=15.0, seed=23, x=0.02, z=-0.095, w=0.62, thin=True, rim=1.2),
    dict(name="cloud4", kind="cloud", y=13.5, seed=24, x=-0.27, z=0.14, w=0.40, rim=0.9),
    dict(name="ridge2", kind="ridge", y=12.5, seed=32, rim=0.9, side="L",
         shape=dict(top=0.03, low=-0.12, knee=0.25)),
    dict(name="cloud5", kind="cloud", y=11.0, seed=25, x=0.33, z=0.25, w=0.38, rim=0.8),
    dict(name="ridge3", kind="ridge", y=10.0, seed=33, rim=0.85, side="R",
         shape=dict(top=0.06, low=-0.15, knee=-0.2)),
    dict(name="ridge4", kind="ridge", y=7.5, seed=34, rim=0.8, side="L",
         shape=dict(top=0.10, low=-0.18, knee=0.15,
                    trees=[(-0.52, 0.018, 0.07), (-0.47, 0.014, 0.05), (-0.41, 0.012, 0.04)])),
    dict(name="cloud6", kind="cloud", y=6.0, seed=26, x=-0.36, z=0.31, w=0.36, rim=0.7),
    dict(name="ridge5", kind="ridge", y=5.0, seed=35, rim=0.75, side="R",
         shape=dict(top=0.14, low=-0.21, knee=-0.1)),
    dict(name="ridge6", kind="ridge", y=2.5, seed=36, rim=0.7, side="C",
         shape=dict(kind="roll", base=-0.25, amp=0.035, trees=[(0.21, 0.012, 0.05), (0.245, 0.009, 0.035)])),
    dict(name="ridge7", kind="ridge", y=0.0, seed=37, rim=0.65, side="L",
         shape=dict(top=0.20, low=-0.30, knee=0.1,
                    trees=[(-0.58, 0.03, 0.13), (-0.5, 0.022, 0.09), (-0.33, 0.016, 0.06)])),
    dict(name="cloud7", kind="cloud", y=-1.0, seed=27, x=0.38, z=0.36, w=0.34, rim=0.6),
    dict(name="ridge8", kind="ridge", y=-2.5, seed=38, rim=0.6, side="R",
         shape=dict(top=0.26, low=-0.36, knee=-0.05, trees=[(0.47, 0.03, 0.12), (0.56, 0.024, 0.09)])),
    dict(name="ridge9", kind="ridge", y=-4.5, seed=39, rim=0.5, side="L",
         shape=dict(top=0.38, low=-0.75, knee=-0.05,
                    trees=[(-0.42, 0.05, 0.2), (-0.31, 0.034, 0.13)])),
    dict(name="ridge10", kind="ridge", y=-6.2, seed=40, rim=0.45, side="R",
         shape=dict(top=0.45, low=-0.75, knee=0.12, trees=[(0.4, 0.06, 0.22)])),
    dict(name="ground", kind="ridge", y=-7.2, seed=41, rim=0.35, side="C",
         shape=dict(kind="roll", base=-0.43, amp=0.02)),
]


def ridge_profile(layer, fx):
    s = layer["shape"]
    seed = layer["seed"]
    kind = s.get("kind")
    if kind == "notch":
        base = s["center"] + (s["edge"] - s["center"]) * np.clip(np.abs(fx) / 0.6, 0, 1) ** 1.6
        return base + edge_detail(fx, seed, 0.8)
    if kind == "roll":
        base = s["base"] + s["amp"] * np.sin(fx * 7.1 + seed) + edge_detail(fx, seed)
        return pines(fx, base, s.get("trees", ()))
    return wing(fx, layer["side"], s["top"], s["low"], s["knee"], seed, trees=s.get("trees", ()))


def band_profile(layer, fx):
    return layer["edge"] + 0.025 * fbm1d(fx, layer["seed"], 0.4, 4) + edge_detail(fx, layer["seed"] + 1, 0.6)


def mountain_profile(layer, fx):
    peaks = 0.035 * np.abs(fbm1d(fx, layer["seed"], 0.35, 3)) * 2.2 - 0.015
    return peaks + edge_detail(fx, layer["seed"] + 3, 0.5)


def distance(layer):
    return layer["y"] - FINAL_Y


def depth01(layer):
    """0 for the nearest layer, 1 for the back sheet: the haze."""
    return float(np.clip((distance(layer) - 1.8) / (43 - 1.8), 0, 1))


# ---------------------------------------------------------------- when each layer arrives
def entry_time(layer):
    """When the layer's paper first shows in frame as the camera pulls back (None if from the start)."""
    if layer["kind"] not in ("ridge",):
        return None
    fx = np.linspace(-0.675, 0.675, 271)
    prof = ridge_profile(layer, fx)
    d_final = distance(layer)
    fw, fh = frame_size(d_final)
    xs, zs = fx * fw, prof * fh
    for t in np.arange(0, LENGTH, 1 / FPS):
        cx, cy, cz = camera(t)
        d = layer["y"] - cy
        if d <= 0.02:
            continue
        vw, vh = frame_size(d)
        sx = (xs - cx) / vw
        sz = (zs - cz) / vh
        if np.any((np.abs(sx) < 0.5) & (sz > -0.5)):
            return float(t)
    return None


# ---------------------------------------------------------------- fog
# Banks of mist that rush in from behind the lens and roll forward over the paper, sinking into
# the valleys just under the ridge lines and settling there. (start s, travel s, settle y, ridge
# whose edge it settles under, depth m, thickness 0-1)
FOG_WAVES = [
    (1.2, 3.0, 13.2, "ridge1", 5.0, 1.0),
    (3.5, 3.2, 6.3, "ridge3", 4.5, 0.95),
    (6.0, 3.4, -0.9, "ridge6", 4.0, 0.85),
    (8.8, 3.6, -5.4, "ridge8", 2.6, 0.6),
]


def edge_z(name, fx=0.0):
    """A ridge's top at fx, in world metres (relative to the final camera)."""
    layer = next(l for l in LAYERS if l["name"] == name)
    _, fh = frame_size(distance(layer))
    return float(ridge_profile(layer, np.array([fx]))[0]) * fh


# ---------------------------------------------------------------- the stage clears
CLEAR_START = 14.0
SUN_SWAP = 14.0                    # the film's sun leaves; the app's mark is already over it
EXIT_LENGTH = 0.95


def exit_order():
    """Nearest first, the far sky last: the stage clears from the lens outward."""
    movers = [l for l in LAYERS if l["kind"] != "back"]
    return sorted(movers, key=lambda l: l["y"])


def exit_time(layer):
    order = [l["name"] for l in exit_order()]
    i = order.index(layer["name"])
    return CLEAR_START + 0.06 * i


def sun_rect():
    """The film's sun box at rest, as fractions of the frame: centre (x, y from the top) and side
    as a fraction of the frame height. The mark texture is the SVG's full box."""
    return 0.5, 0.5 - SUN_REST_FZ, 0.30


if __name__ == "__main__":
    for t in range(0, 17, 2):
        print(t, [round(v, 2) for v in camera(t)])
    for layer in LAYERS:
        print(layer["name"], layer["y"], "passes", round(time_at_y(layer["y"]), 2), "enters", entry_time(layer))
