---
title: Colour & gradients
kicker: Chapter 3
lede: Grey neutrals carry the UI, the space colour is laid over them, gold is kept for the brand, and every gradient in the app has one job.
summary: Neutrals, the space colour and its OKLCH maths (with a live lab), roles, gold, status, fixed identities and every gradient.
---

## How colour works

1. **Neutrals carry everything.** Plain greys, no warm tint (owner, 12 Dec 2026).
2. **The space colour is laid over them.** It tints the window frame, soft controls, the main action, marks and the loading light. It is the accent.
3. **Gold is the brand's signature.** It is used only where there is no space colour, and in brand moments.
4. **Status colours carry meaning only.** Never decoration.

## Neutrals

<!--viz:colors:neutrals-->

| Token | Light | Dark | Use |
|---|---|---|---|
| `alborWin` | `#F2F2F2` | `#1C1C1C` | The window, behind everything |
| `alborSurface` | `#FFFFFF` | `#262626` | Raised surfaces: floating cards, the active tile, the page card |
| `alborNeutralTint` | `#9A9A9A` | `#9A9A9A` | The "space colour" of a space without one (was warm `#A89F93`) |
| `alborActionNeutral` | `#6E6E6E` | `#9A9A9A` | The main action with no space colour (white text 5.1:1) |
| `previewCard` | `#FFFFFF` | white 6% | Link preview cards, as in Arc |

Before 12 Dec 2026 these were warm: `#F3EFE8` / `#1B1916`, and `#FFFDF9` / `#252220`.

## The space colour

### The model

A space colour is a point on a round canvas, the theme editor's colour wheel (Arc's, then Zen's and Zigzag's). The centre is neutral. The angle around it is the **hue**, in OKLCH degrees. The distance from the centre is the **saturation**, 0 to 1. A theme holds:

| Field | What it does |
|---|---|
| `points` | The key colour, then up to two more (`maxPoints` 3) |
| `wheel` | How the extra colours sit around the key: **analogous** (+40°, or ±40° for three) or **complementary** (+180°, or +150° / +210°) |
| `second` | A second colour picked freely, which the gradient runs to (after Zigzag, 15 Dec) |
| `more` | Up to three colours after the second, in the gradient's order (22 Dec) |
| `angle` | The direction the gradient runs: 0 left to right, 90 top to bottom; by default top left to bottom right |
| `intensity` | How much of the desktop shows through, and how strong the tint is |
| `tone` | The key colour's lightness when a grey preset sets it |
| `mode` | Auto, Light or Dark: a theme can force the chrome's appearance |
| `grain`, `overlay` | The texture over it (see [Texture](texture.html)) |

### The maths

Every colour comes from OKLCH, so every hue lands at the same perceived lightness and none reads louder than another.

| Derived colour | OKLCH | Use |
|---|---|---|
| Chrome | light L 0.955 − 0.11 s, C 0.11 s · dark L 0.21 + 0.17 s, C 0.13 s (s = saturation × strength) | The window frame and sidebar |
| Accent | L 0.64, C 0.16 × saturation | Dots, folder icons, marks, the loading light |
| Main action | light L 0.55 · dark L 0.64, C 0.16 s | Filled buttons. Light: white text 4.6–5.2:1, never under 4.1:1 (owner chose 0.55 over 0.50, 5 Dec). Dark: laid 62% over the window |
| Space ink | L 0.37, C 0.07 s, light mode only | Sidebar text, softer than black (owner, 5 Dec) |
| Swatch | L 0.95 − 0.2 s, C 0.14 s | Preset swatches |
| Puck | light L 0.99 − 0.27 s · dark L 0.12 + 0.56 s, C 0.17 s | The knob on the canvas |

The strength is `(0.25 + 0.75 × intensity)`, multiplied by 0.55 when the window is inactive. "Some tint survives at zero intensity, as in Arc, so the slider never reads as off." A single colour still draws a gradient, 0.025 lighter at the top and 0.02 darker at the bottom. Lightness is kept between 0.01 and 0.97. A grey space's darkest tone is 0.17, never near-black (owner, 19 Dec 2026; was 0.12), and its lightest dark tone is 0.42.

### The lab

Every number below is computed live by the same functions.

<!--viz:space-lab-->

### Favourite tiles on the space colour

Measured from Arc on a `#B1DAEA` sidebar: tile `#A7CEDD`, selected `#D0E6F1` with a `#A6BFC8` edge.

| State | Light | Dark |
|---|---|---|
| Tile | chrome 5.4% toward black | chrome 7% toward white |
| Hover | halfway to the selected tile | chrome 12% toward white |
| Selected | chrome 36% toward white | chrome 18% toward white |
| Selected edge | selected 20% toward black | selected 14% toward white |

### Colourways

The theme editor offers 21 colourways in four families (`AlborColorway`, owner, 22 Dec 2026). They replaced the 18 earlier presets, which one formula made for every hue. A space already wearing an old preset keeps it.

| Family | Colourways | Feel |
|---|---|---|
| Everyday | Smoke, Silver, Paper, Blue, Navy | Easy to live with: barely any colour, or one calm blue, with a soft grain (Paper has none) |
| Pastel | Blush, Peach, Mint, Sky, Lilac | Soft and clear, no texture |
| Rich | Coral, Ocean, Iris, Pine, Berry, Ember | Deep in light and dark, with a fine grain (Ember's is stronger) |
| Textured | Linen, Denim, Heather, Shell, Dawn | The material is part of the look: see [Texture](texture.html) |

The rules behind them:

1. **One hue, two depths.** People like pairs of the same hue with clear lightness contrast best ([Schloss and Palmer, 2011](https://pmc.ncbi.nlm.nih.gov/articles/PMC3037488)). Dawn, a sunrise, is the one exception.
2. **No olive, no brown.** Dark yellow and dark orange are among the least liked colours; dark red and dark green are liked ([Palmer and Schloss, 2010](https://pmc.ncbi.nlm.nih.gov/articles/PMC2889342)). Warm colourways turn to wine in the dark. Ember is the exception: charcoal (#151919) into a dark ember brown (#2C0D02), mixed by the owner for a space and kept (23 Dec 2026). It stays dark in light mode, and lays 63% of itself on frosted glass where the others lay a third.
3. **Designed twice.** Light and dark are separate pairs, not one worked out from the other. The blend runs round the hue circle in nine steps, so the middle keeps its colour.
4. **Titles read at 4.5:1 or better** on every colourway, light and dark. Smoke, Navy, Ocean, Iris, Pine, Berry, Ember and Denim take white text in both. Coral takes a deep ink in light.

Picking a colour on the dot field lets go of the colourway, and the canvas's own formula takes over.

### Five shades of each colour

Every colourway comes in five shades: Lightest, Lighter, Original, Deeper, Deepest (owner, 22 Dec 2026). A shade keeps the colour's name, texture and glass. Each step goes half the way to the lightest or deepest the colour can be with its titles still at 4.5:1, in light and dark, and none is near-black. On Frosted glass a shade lays 10% more colour a step than the original, or it would hardly show. Paper starts almost white, so its lighter steps in light mode, and its deeper ones in dark, are slight.

## Roles

What to use for what. Each is a function of the current space colour.

<!--viz:roles-->

| Role | Recipe | Use |
|---|---|---|
| `chrome` | space colour over `alborWin`: 16% light, 22% dark (half when inactive) | Frame of a space without a theme |
| `control` | space colour over `alborSurface`: 9% light, 12% dark | Soft filled controls: fields, panel rows, tiles |
| `controlEdge` | space colour at 22% | The control's 0.5 hairline |
| `action` | the main-action colour, first made to show against the chrome (3:1); dark mode laid 62% over the window | The one main action on a surface |
| `onAction` | white, or black where black reads better | The main action's label |
| `primary` | space colour over the window: 72% light, 62% dark | Older main-action fill |
| `readable(c)` | the colour lightened (dark) or darkened (light) just enough for 4.5:1, or 3:1 for graphics | Any space colour drawn as an icon, mark or line |
| `selection` | white 72% (light) / 14% (dark) over the space colour | The chosen row, as Arc draws it |
| `fill` · `fillPressed` | primary at 4.5% · 8% | Hover · pressed |
| `hairline` · `glassEdge` | primary at 8% · 12% | Rules · the edge of glass |
| `scrim` · `mediaScrim` | black 40% · 35% | Behind a dialog · over video |
| `unloaded` | 55% opacity | The icon of a tab whose page is asleep (its title stays full) |

## Gold

<!--viz:colors:brand-->

| Name | Value | Use |
|---|---|---|
| Sunrise gold | `#EEB048` · `#F2B95A` dark | The mark on brand surfaces; the accent only where no space colour exists |
| Paint gold | `#F3A62A` | The app icon's watercolour base only |
| Cream | `#FCF8EF` | The icon tile, brand surfaces |
| Gold ink | `#2A1C05` | Text on gold (12.1:1). Gold never carries white text (2.0:1) |

Rules:
- Gold appears **only** in brand moments, or where there is no space colour (a private window: the loading light, the active space dot, saved stars).
- Never on text, links, numbers, errors, selections or large fills. Never two gold things side by side.
- Tints of gold appear only as a glow, at most 35%.

## Status

<!--viz:colors:status-->

Warm-tuned to sit beside the neutrals: sage `#4E9A6B`, amber `#D9822B` (kept clear of Dawn gold), brick `#C9473C`. Always with an icon or a word. As a button fill they are muted like the main action (`Surface.status`: 82% light, 72% dark).

## Fixed identities

These never take the space colour, so they are never mistaken for a space.

<!--viz:colors:fixed-->

| Name | Value | Use |
|---|---|---|
| Private window | purple rgb(0.36 0.22 0.62) at 38% over the chrome; accent `#8E8E93` | Private chrome |
| Agent space | `#FFB000` → `#FF5A1F` → `#E5177E` at 45%; a 3 pt frame around its pages; its switcher icon at 40% when another space is open | The Agent space |
| Onboarding | a 3 × 3 forest-green mesh, grain 8% | Onboarding's backdrop; white text, dark in either appearance |
| Unread count | `#ED544A`, white text | The count on a favourite, nothing else. Not a status colour, so `bad` only ever means something is wrong (owner, 22 Dec 2026) |
| The orb | metal `#BFBFC3`, arch `#4E4E53`; blue arch `#2A66FF` only while it needs your OK; `#353538` when stuck | The AI panel only ([AI & the orb](ai.html)) |
| Chat bubble | `#DBDBDB` · `#2B2B2B` dark | Your own messages in the AI panel |
| Folder labels | red `#E25F55`, orange `#E88C45`, green `#5FAE6E`, teal `#47A6A4`, blue `#5589EA`, purple `#9878DE`, pink `#DE74A6`, graphite `#8A8A8A` | `AlborFolderColor` (graphite was warm `#8C8882` until 13 Dec) |
| Widget blue | `#2F84E6` · `#4C9BEF` dark | Calendar and clock widgets |
| Sun | `#EC7446` → `#F4B04B` | Weather sun; focus without a space colour; time running out |
| Weather blue | `#7CC4FA` → `#2F84E6` | Rain, storm, snow |

## Every gradient

<!--viz:gradients-->

| Gradient | Recipe | Code |
|---|---|---|
| Space chrome | the theme's stops along its angle; one colour gets +0.025 / −0.02 L | `SpaceThemeBackground` |
| Agent | three stops, top-leading to bottom-trailing | `Surface.agentGradient` |
| Onboarding mesh | points (0,0) (0.5,0) (1,0) / (0,0.5) (0.6,0.45) (1,0.5) / (0,1) (0.5,1) (1,1); colours `#6B8F72 #2C5242 #1D3A2F` / `#2F5A47 #23463A #16302A` / `#13261E #0F1F19 #0A1612` | `Surface.onboardingBackdrop` |
| Loading light | the space colour at 15% → 100% at 12% → 100% at 88% → 15% | `WebsiteLoadingIndicator` |
| Update chip | the action colour with bands 18% toward white, at 45°, one pair per 2 s | `AlborUpdateChip` |
| Focus | coral → gold, top-leading to bottom-trailing (the space colour → 25% lighter when one is set) | `AlborFocusColor.warm` |
| Weather | sun, moon, blue (above); the frost white 80% → grey | `AlborWeatherIcon` |
| Intro sky (drawn) | night rgb(0.02 0.03 0.07) → rgb(0.05 0.07 0.16); dawn rgb(0.14 0.09 0.24) → (0.45 0.2 0.32) at 42% → (0.96 0.6 0.32) at 64% → (0.36 0.16 0.12) | `AlborIntroView` |
| Intro light | rays: angular gradient of warm white at 16–22%; sun core white → (1 0.95 0.8) → (1 0.78 0.45) | `AlborIntroView` |

## Contrast

<!--viz:contrast-->

- Text and icons: 4.5:1. Lines, shapes and large marks: 3:1.
- The main action's label is computed: white, unless black reads better on that fill (owner, 12 Dec: text must always be readable on the space colour).
- Titles on the auto-hide sidebar lie over a page of any colour, so they wear a stronger ink: white in dark, black 90% in light (`AlborInk.overPage`; owner, 22 Dec 2026).
- The toast scrim was sized for the worst case: a black page in Light or a white page in Dark, glass ignored. Primary text still meets 4.5:1.
- Never rely on colour alone. Add an icon or a word.
