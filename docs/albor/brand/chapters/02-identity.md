---
title: Identity
kicker: Chapter 2
lede: The Dawn mark, the app icon and its watercolour finish, the wordmark, and First light, the film that opens Albor for the first time.
summary: The mark and its eleven rounds, the icon's paper and paint, the wordmark, the intro film and how the mark behaves in each space.
---

<!--viz:mark-hero-->

## The name

*Albor* is Spanish for dawn, the first light. It came from the owner's brief for a mark (22 Nov 2026): "white, then a bright yellow light, the first glimmer of life". Earlier names (Floe, Leeward, Awning, Lull, then moon names) were dropped; Noctilux and Lune are held in reserve. The release is meant as a non-profit, like Zen, so the target domain is `.org`. Nothing is registered yet, and the name and mark still need a trademark check before launch.

## The mark: Dawn A

A sun disc whose white middle (a small rising sun) and white hill make the gold read as an A. It is one solid shape with one true hole: no letters, no gradient in the mark, no sharp edges.

<!--viz:mark-construct-->

| Part | Master | Small (24 px and below) |
|---|---|---|
| Sun disc | radius 50, centre (0, 0) | same |
| Counter (the small sun) | superellipse top (n 2), flat base at y 0, half-width 27, height 26, base corners 6 | half-width 23, height 23, corners 6 |
| Hill (between the legs) | circle radius 57.5 (1.15 R), its top at y 21 (0.42 R) | top at y 23 (0.46 R) |
| Bar under the counter | 21 | 23 |
| Outer rounding | 6 wherever the hill meets the disc | same |
| View box | larger side 92 in 0 0 120 120 | same |

Files: `~/ebrowse/brand/logo/final/albor-mark.svg` (master, one even-odd path) and `albor-mark-small.svg`. Source: `marks11.py` with helpers in `marks10.py`.

### How it was found

Eleven rounds in one day. Each was judged at 16 px before being shown. Every round's verdict is recorded in `brief.md`; the owner's words are quoted below.

<!--viz:logo-rounds-->

What carried it: "something more round or full of a shape" (round 5), "more towards what the word means" (round 6), the owner's own sketch over Dia's icon (round 7), and then the real idea, that the blank middle should make it read as an A (round 8).

### Rules for the mark

- **Clear space (proposed, not yet decided):** the counter's height on every side. No rule exists yet.
- **Minimum size:** 16 px. Use the small master at 24 px and below.
- **The orb is not the logo.** The AI panel's metal orb holds the arch but has its own rules, and never stands in for the mark. See [AI & the orb](ai.html#the-orb).
- **Lockup:** the mark beside the wordmark, as on the welcome screen and in About.

<!--viz:misuse-->

## The mark in context

Inside a window the mark is the space's colour (owner, 6 Dec 2026), made readable against that space's chrome. Where there is no space colour (a private window) it is Sunrise gold. On brand surfaces it is gold on cream, or night gold on dark.

<!--viz:mark-contexts-->

## The app icon

`Nook/Albor.icon` is built in Icon Composer, so macOS 26 draws it at the system size with Liquid Glass. Xcode makes the picture icon for macOS 15.

<!--viz:icon-anatomy-->

### The finish: watercolour on cold-press paper

The owner asked for texture "like Dia", for a warm sunrise gold and for a background "slightly cream, not too much". Six textures were tested (flat, brush, crayon, watercolour, gouache, risograph). The owner chose watercolour, "but refined", then asked for a sharp, plain edge, then for paper. Then came a series of paper tests:

<!--viz:icon-finish-->

The final recipe (`final/tooth-coldpress.svg`; generators `tooth_coldpress.py`, `paper_fine.py`, `watercolour2.py`, `watercolour.py`):

| Layer | Recipe |
|---|---|
| Tile | macOS 824 px continuous-corner body on a 1024 canvas, cream `#FCF8EF`, no texture |
| Paint base | `#F3A62A` |
| Washes | 44 Hobbs-style washes of `#FBBE36` and `#F09A20`; 14 pale morning pools `#FFD866`; 6 deeper pools `#D87E10`; blurred 3.2; clipped to the exact mark outline, so the edge stays a sharp vector |
| Paper (on the sun only) | fine fibre noise (frequency 0.65, 3 octaves, seed 23) lit at azimuth 235°, elevation 60°, surface scale 2.4; split into dark specks (0.84, 0.56, 0.16) and light (1, 0.78, 0.32) at strength 6, light share 0.25, centred on the measured mean |
| Result | the sun averages about rgb(238 176 72), the cold-press colour |
| Small sizes | 16 and 32 px (and 16@2x) use the flat small mark in `#EEB048` on the same tile |

"Paper should look like paper, never change the colour" (owner, round on granulation). That is why the grain is centred on the gold's own mean.

### Debug build

<!--viz:debug-icon-->

## The wordmark

"albor", lowercase, in Comfortaa Bold (SIL Open Font License, bundled in `Nook/Fonts`). Its round a and o echo the sun. Comfortaa is used for the wordmark and nothing else. SF Pro Rounded may not be used for the logo (Apple's licence forbids it).

<!--viz:wordmark-->

## First light

The intro that plays once, before onboarding (designed 28 Nov 2026, shipped in 0.4.0 on 4 Dec). Albor means dawn, so the first thing the app does is let the sun rise.

<!--viz:intro-film-->

### How it is made

- **The film:** a real 3D scene rendered in Blender (`scripts/albor/intro3d/build.py`, 28–29 Nov 2026), 30 fps. Paper cut-outs (back, sky, two cloud strips, three hills) stand at real depths. The camera tracks backward a long way through them, so the nearest hills start behind it and sweep past the lens, with depth of field and motion blur.
- **Its beats, as written for the render:** 0–2 s darkness and a first glint of gold on a paper edge; 2–8 s the journey back through the cards; 5–12 s the sun rises while light and sound swell together; 12–14 s the camera settles on the tableau with the sun at full glow; 14–16 s held still for the hand-off. Sound came first and the picture was cut to it.
- **The sun:** the Dawn mark itself, cut from paper, with a real light behind it shining through haze. It is the only colour in the scene; the paper is warm cream, `#F3EFE8` to `#FFFDF9`. **It stays warm** (owner, 22 Dec 2026), though the app's own greys lost their warmth on 12 Dec: this is a brand moment, like the icon's cream tile.
- **The hand-off:** the finished landscape holds, dissolves in place, and the sun settles onto the welcome screen's measured mark. There is no arc, trail or overshoot. Onboarding's backdrop is underneath.
- **Sound:** `AlborIntro.m4a` at 55%, fading out with the picture.
- **Rules:** plays once ever, the moment onboarding first opens. Clicks and keys are held back while it plays (no skip; owner). Reduce Motion: a 1.2 s fade. The Dock and menu bar hide while it plays.

Two other versions remain in the code as fallbacks. One is a drawn night-to-dawn sky with a rising sun (`AlborIntroView`). The other is a live version of the paper scene, with hills that wave through a Metal shader (`AlborIntroPaper`, `AlborIntroWave.metal`). Their palettes are in [Texture](texture.html).

## The brand moments

The brand may show itself only in these places. Everywhere else, the space colour does the work. The orb is the AI's identity, not a brand moment.

| Moment | What it shows | Code |
|---|---|---|
| First light | The paper dawn, the mark rising as the sun | `AlborIntro`, `AlborIntroHandoff` |
| Onboarding | The forest-green mesh with grain, white text, small drawings of the window so each choice shows what it changes | `Surface.onboardingBackdrop`, `AlborPreviews` |
| Welcome | The mark rises 0.85 s ease-in-out; the words fade in after it settles, without moving | `AlborBrandViews` |
| New tab | The mark in the space colour, a greeting, one field, a faint big mark bleeding off the corner, paper grain | `AlborNewTabPage` |
| Loading light | Dawn breaking on the page's top edge, with a climax | `WebsiteLoadingIndicator` |
| Focus | Light rising from the screen's edges when a phase ends | `AlborFocusPanels` |
| About | The mark and wordmark | `AlborBrandViews` |
| Settings, at the foot of General | The gold mark, the wordmark and the version; opens About | `AlborSettingsPage` |
| Error page | The new tab page's paper and faint big mark with one plain sentence on it, and no picture (owner, 24 Dec 2026). It also asks before an unencrypted site, in place of WebKit's own warning | `LoadErrorView` |
