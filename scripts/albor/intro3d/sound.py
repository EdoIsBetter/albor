# Licensed under GPL-3.0. See LICENSE.
#
# The intro's soundtrack (v2), timed from timeline.py so every layer's arrival has its sound:
#
#   <Blender's python> sound.py --clips <dir of decoded Mixkit wavs> --out intro.wav
#
# Everything stays low: a sub drone and a rumble that build for 11 seconds, a deep pass-by
# whoosh and a soft sub thud as each paper layer sweeps in and settles, a long swell into a deep
# boom when the sun clears the ridge, then a warm low chord through the hold and out.
# Stock clips (Mixkit, free licence): 1177 rumble bed, 2664 bass swell, 2671 rumbling swell,
# 2604 whoosh. Nothing above about 3.5 kHz reaches the mix.

import os, sys, wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import timeline as tl

argv = sys.argv[1:]
def arg(name, default):
    return argv[argv.index(name) + 1] if name in argv else default

CLIPS = arg("--clips", ".")
OUT = arg("--out", "intro.wav")
SR = 48000
N = int(tl.LENGTH * SR)
t = np.arange(N) / SR
rng = np.random.default_rng(7)
IMPACT = 11.5                       # the sun clears the far ridge


def load(name):
    with wave.open(os.path.join(CLIPS, name + ".wav")) as w:
        assert w.getsampwidth() == 2 and w.getframerate() == SR
        data = np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float32) / 32768
        return data.reshape(-1, w.getnchannels())[:, :2]


def lowpass(x, fc, order=2):
    """Zero-phase Butterworth-shaped lowpass (in the frequency domain; the whole clip at once)."""
    n = x.shape[0]
    f = np.fft.rfftfreq(n, 1 / SR)
    gain = 1 / np.sqrt(1 + (f / fc) ** (2 * order))
    return np.fft.irfft(np.fft.rfft(x, axis=0) * gain[:, None] if x.ndim == 2 else np.fft.rfft(x) * gain, n=n, axis=0)


def highpass(x, fc, order=2):
    return x - lowpass(x, fc, order)


def env(points):
    """Piecewise-linear envelope from (time, value) pairs."""
    ts, vs = zip(*points)
    return np.interp(t, ts, vs)


def place(buf, clip, at, gain=1.0, pan=0.0):
    """Mix a stereo clip into buf starting at time `at` (may be negative)."""
    start = int(at * SR)
    a, b = max(0, start), min(N, start + clip.shape[0])
    if b <= a:
        return
    seg = clip[a - start:b - start] * gain
    l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    buf[a:b, 0] += seg[:, 0] * l * 1.41
    buf[a:b, 1] += seg[:, 1] * r * 1.41


def repitch(clip, factor):
    """Slower and lower by `factor` (< 1)."""
    idx = np.arange(0, clip.shape[0] - 1, factor)
    return np.stack([np.interp(idx, np.arange(clip.shape[0]), clip[:, c]) for c in range(2)], axis=1)


def rms_peak_time(clip, win=0.25):
    m = clip.mean(axis=1) ** 2
    k = int(win * SR)
    smooth = np.convolve(m, np.ones(k) / k, mode="same")
    return np.argmax(smooth) / SR


mix = np.zeros((N, 2), np.float64)

# ---- the sub drone: low D and A, slowly beating, building to the impact
drone = (np.sin(2 * np.pi * 36.71 * t) + 0.8 * np.sin(2 * np.pi * 55.0 * t + 0.4)
         + 0.55 * np.sin(2 * np.pi * 73.42 * t + 1.1) + 0.45 * np.sin(2 * np.pi * 37.1 * t))
drone *= 1 + 0.18 * np.sin(2 * np.pi * 0.21 * t)
drone_env = env([(0, 0), (0.4, 0.05), (2, 0.32), (6, 0.55), (9, 0.75), (IMPACT, 1.0), (14.0, 0.9), (15.6, 0.45), (17, 0)])
mix += (drone * drone_env * 0.16)[:, None]

# ---- rumble: the stock bed plus synthesised brown noise, both kept under 150 Hz
bed = load("1177")
bed = bed[int(3 * SR):int(3 * SR) + N]
bed = lowpass(bed, 150, 3)
rumble_env = env([(0, 0), (0.8, 0.15), (3, 0.4), (7, 0.7), (IMPACT, 1.0), (13, 0.75), (14.4, 0.8), (15.6, 0.25), (17, 0)])
mix += bed * rumble_env[:, None] * 1.6
brown = np.cumsum(rng.normal(0, 1, (N, 2)), axis=0)
brown = highpass(lowpass(brown, 75, 3), 22, 2)
brown /= np.abs(brown).max()
mix += brown * rumble_env[:, None] * 0.35

# ---- the arrivals: a deep whoosh as each layer sweeps in, a soft sub thud as it settles
whoosh = load("2604")
w_peak = rms_peak_time(whoosh)
arrivals = []
for layer in tl.LAYERS:
    te = tl.entry_time(layer)
    if te is None or te < 0.5:
        continue
    near = 1 - tl.depth01(layer)
    pan = {"L": -0.55, "R": 0.55}.get(layer.get("side"), 0.0)
    arrivals.append((te, near, pan, layer["name"]))
for i, (te, near, pan, name) in enumerate(arrivals):
    factor = 0.78 - 0.16 * near                      # nearer sheets are bigger, slower, lower
    clip = lowpass(repitch(whoosh, factor), 900 + 500 * (1 - near), 2)
    peak = w_peak / factor
    place(mix, clip, te + 0.22 - peak, gain=0.55 + 0.45 * near, pan=pan)
    # a synthesised body under it: noise falling from 320 Hz to 70 Hz
    dur = 1.6
    n = int(dur * SR)
    tt = np.arange(n) / SR
    noise = rng.normal(0, 1, (n, 2))
    bright, dark = lowpass(noise, 320, 2), lowpass(noise, 70, 2)
    shape = np.clip(tt / 0.35, 0, 1) ** 2 * np.exp(-np.clip(tt - 0.35, 0, None) / 0.45)
    fall = np.clip(tt / 0.9, 0, 1)
    body = (bright * (1 - fall)[:, None] + dark * fall[:, None]) * shape[:, None]
    body /= np.abs(body).max()
    place(mix, body, te - 0.15, gain=0.32 + 0.3 * near, pan=pan * 0.6)
    # the thud: a sub note dropping as the sheet lands on the stack
    n = int(0.9 * SR)
    tt = np.arange(n) / SR
    freq = 52 - 14 * np.clip(tt / 0.4, 0, 1)
    thud = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-tt / 0.28) * np.clip(tt / 0.01, 0, 1)
    place(mix, np.stack([thud, thud], 1), te + 0.75, gain=0.30 + 0.25 * near)

# ---- the long swell into the impact
for name, gain in [("2664", 1.1), ("2671", 0.8)]:
    clip = lowpass(load(name), 1400, 2)
    pk = rms_peak_time(clip, 0.5)
    place(mix, clip, IMPACT - pk, gain=gain)
riser_n = int(3.2 * SR)
rt = np.arange(riser_n) / SR
riser = lowpass(rng.normal(0, 1, (riser_n, 2)), 260, 2) * ((rt / rt[-1]) ** 2.4)[:, None]
riser = riser / np.abs(riser).max()
place(mix, riser, IMPACT - 3.2, gain=0.38)

# ---- the boom as the sun clears the ridge
n = int(4.0 * SR)
tt = np.arange(n) / SR
freq = 34 + 38 * np.exp(-tt / 0.35)
boom = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-tt / 1.4) * np.clip(tt / 0.006, 0, 1)
burst = lowpass(rng.normal(0, 1, n), 140, 2) * np.exp(-tt / 0.5)
burst /= np.abs(burst).max()
boom_st = np.stack([boom + 0.35 * burst, boom + 0.35 * burst], 1)
place(mix, boom_st, IMPACT, gain=0.85)

# ---- the warm low chord through the hold
chord = (np.sin(2 * np.pi * 110 * t) + 0.7 * np.sin(2 * np.pi * 164.81 * t + 0.6)
         + 0.45 * np.sin(2 * np.pi * 220 * t + 1.3) + 0.6 * np.sin(2 * np.pi * 73.42 * t))
chord *= 1 + 0.08 * np.sin(2 * np.pi * 0.5 * t)
chord_env = env([(0, 0), (IMPACT - 0.2, 0), (IMPACT + 1.2, 1.0), (14.0, 0.85), (15.6, 0.7), (16.4, 1.0), (17, 0)])
mix += (chord * chord_env * 0.07)[:, None]

# ---- the stage clears: each sheet leaves with the arrival whoosh played backwards, low
for layer in tl.exit_order():
    if layer["kind"] not in ("ridge", "mountain"):
        continue
    te = tl.exit_time(layer)
    near = 1 - tl.depth01(layer)
    pan = {"L": -0.6, "R": 0.6}.get(layer.get("side"), 0.0)
    factor = 0.7 - 0.12 * near
    clip = lowpass(repitch(whoosh, factor)[::-1], 700 + 400 * (1 - near), 2)
    pk = clip.shape[0] / SR - w_peak / factor
    place(mix, clip, te + 0.7 - pk, gain=0.22 + 0.3 * near, pan=pan)

# ---- the light opens onto onboarding: a soft low bloom, no hit
n = int(1.6 * SR)
tt = np.arange(n) / SR
bloom = (np.sin(2 * np.pi * 82.41 * tt) + 0.6 * np.sin(2 * np.pi * 123.47 * tt + 0.5)) * np.sin(np.pi * tt / tt[-1]) ** 2
place(mix, np.stack([bloom, bloom], 1), 15.7, gain=0.12)

# ---- the fog: a rush of air as it pours in past the lens, then wind carrying it to the sun
n = int(3.2 * SR)
tt = np.arange(n) / SR
air = rng.normal(0, 1, (n, 2))
low, mid = lowpass(air, 260, 2), lowpass(air, 1100, 2)
open_ = np.clip(tt / 1.1, 0, 1) ** 1.6 * np.exp(-np.clip(tt - 1.1, 0, None) / 0.9)
sweep = np.sin(np.pi * np.clip(tt / 2.2, 0, 1)) ** 2
rush = low * open_[:, None] + mid * (open_ * sweep * 0.55)[:, None]
rush /= np.abs(rush).max()
place(mix, rush, 0.15, gain=0.5)
wind = lowpass(rng.normal(0, 1, (N, 2)), 520, 2)
wind = highpass(wind, 60, 2)
wind /= np.abs(wind).max()
gust = 0.75 + 0.25 * np.sin(2 * np.pi * 0.23 * t + 1.0) * np.sin(2 * np.pi * 0.11 * t)
wind_env = env([(0, 0), (1.4, 0), (2.6, 0.55), (8, 0.5), (12, 0.42), (14.0, 0.4), (15.2, 0), (17, 0)])
mix += wind * (wind_env * gust)[:, None] * 0.32

# ---- master: nothing high, gently saturated, peaks at -1.5 dB
mix = lowpass(mix, 3500, 2)
mix = highpass(mix, 24, 2)
fade = env([(0, 0), (0.05, 1), (16.2, 1), (17, 0)])
mix *= fade[:, None]
mix /= np.abs(mix).max()
mix = np.tanh(mix * 1.8) / np.tanh(1.8)                 # density: the quiet parts come up
mix *= 10 ** (-1.5 / 20) / np.abs(mix).max()

pcm = (np.clip(mix, -1, 1) * 32767).astype(np.int16)
with wave.open(OUT, "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print("arrivals:", [(round(a, 2), n) for a, _, _, n in arrivals])
print("wrote", OUT)
