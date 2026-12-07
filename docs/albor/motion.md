# Motion in Albor

**The rule (owner, 5 Dec 2026): animations must feel satisfying.** Premium, snappy, a small spring, no glitches. A motion that is technically correct but hitches, cuts or makes the person wait is not done.

This page says what "satisfying" means here, how to get it, and how to check it. The page full screen's grow-from-the-player motion (commits 83c2ba8a, 38e0e92d, file `App/Albor/AlborPageFullScreen.swift`) was the worked example. On 7 Dec 2026 the owner had page full screen reverted to WebKit's own (a window of its own in a new Space), because in Albor's in-window full screen the page got no mouse moves (no hover, no cursor-following) unless a button was held. The code is in git history.

## What it means

1. **It answers at once.** Something visible changes on the first frame after the click or key: a dim, the first step of a move. Never a still pause before anything happens. Slow work (layout, pictures, window changes) runs behind a motion that has already started.
2. **Springs, not curves.** Every moving value is a spring (response and damping), stepped on the display link. Going in, a small overshoot (damping about 0.85). Going out or closing, quicker and calmer (damping 0.95 or more), because the person is done.
3. **Exits are faster than entrances.** About 0.8× the response.
4. **Interruptible.** A new target mid-motion keeps the speed the value already has. No jump, no restart. Keep springs in screen points so a retarget is continuous.
5. **One thing, one path.** The element the person clicked is the thing that moves (shared element / FLIP). Don't swap in a different picture at the end. If a swap can't be avoided, it must land on identical pixels.
6. **Shapes morph, they don't cut.** Corners follow progress: a growing view stays round most of the way and squares only at the edges. A shrinking one rounds early. Radii stay concentric with their container (see the Apple corner rule in `spacing-plan.md`).
7. **Hide relayouts.** When content has to lay itself out again (a page resizing), do it unseen (alpha 0, or under a still) and reveal it only once it has painted.
8. **Nothing goes blank or grey.** Whatever is behind a moving element stays as it was. If its content has to leave, a picture of it stands in (owner, 5 Dec 2026: no grey layer, no blank page, no black player).
9. **Light to run.** No heavy work on the main thread while something moves. Measure first; remove the biggest cost.

## Known costs (measured, macOS 26, Dec 2026)

| Work | Cost | What to do |
|---|---|---|
| `WKWebView.takeSnapshot` | about 450 ms at full resolution; about 0.1 s at one pixel per point (`snapshotWidth`); about 0.9 s for a full-screen video, at any size | Use one pixel per point, take it before the window moves, and never wait on it to start a motion. |
| A video's current frame (canvas `drawImage` in the page) | about 16 ms | The fresh frame for a player stand-in. Fails for protected (DRM) video and iframes. |
| `cacheDisplay` of a window | about 190 ms | Avoid. |
| A page laying out at a new size | 150–420 ms | Do it unseen, behind a motion that has already started. |
| `NSWindow.setFrame` | 9–16 ms, then a stall of up to 370 ms | Put it where nothing moves yet (the pause before a growth). |

## How to check

- **Timing log (Debug):** `AlborPageFullScreen.Timing` writes to `build/snap/fs-log.txt`: each slow step's time, frames per motion, the average and longest gap between frames, and every frame over 30 ms (`late frame`). A motion is smooth when nothing over about 20 ms falls while things move.
- **Recording:** `screencapture -v -V <secs> -x file.mov`, then an ffmpeg tile sheet (`fps=20–30, tile=6x6`) to see each frame. Look for: a pause before the first change, cuts, size jumps at the end, flashes.
- **Still frames can't prove feel.** A sheet shows order and shape, not smoothness or weight. Say what wasn't seen live; the owner judges the feel.
