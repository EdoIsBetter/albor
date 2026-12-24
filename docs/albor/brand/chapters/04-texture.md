---
title: Texture
kicker: Chapter 4
lede: Albor's "human, not techy" finish. Grain on the space's chrome, paper on the new tab, watercolour on the sun. Each one is made so it adds texture without changing the colour.
summary: The chrome textures, grain strengths, the new tab's paper, the icon's cold-press paper and the intro's paper tones.
---

## Why texture

From the first logo round the owner asked for texture: "I like how Dia has texture"; make it "feel human like Dia". In Albor, texture is a material finish, never a picture of a thing. It follows one rule everywhere:

> Texture adds tooth, never colour. Every grain is centred on the colour under it, so the average stays where it was.

Where it is allowed: a space's chrome (when the person turns it up), onboarding's backdrop, First light, the new tab's paper and the app icon's sun. It is never used on working UI: rows, menus, buttons or panels.

## Chrome textures

A space theme can lay a texture over its chrome (`SpaceTheme.Overlay`). The theme editor's Texture slider sets the strength. The six older textures are below; the colourways use Grain and four materials of their own.

<!--viz:textures-->

| Texture | How it is made | Tile |
|---|---|---|
| Grain | Zigzag's grain tile (owner, 15 Dec 2026, replacing Arc's) | 1 texture px : 1 screen px |
| Sand | Clumped speckle: noise blurred a little, then pushed back to full contrast | 96 px, 2× on Retina |
| Denim | A diagonal twill: noise smeared along 45°, with a 6 px twill under the streaks | 300 px |
| Tweed | A woven check: two 4 px stripe sets crossed, roughened by noise | 128 px |
| Diamond | A diamond weave | asset tile |
| Linen | A linen weave | asset tile |

### The colourways' materials

Drawn for the colourways on 22 Dec 2026, because the older tiles barely showed at real size and Sand's repeat made stripes. Each tile is 480 px, two pixels to a point, and wraps with no visible edge.

| Material | Colourway | How it is made |
|---|---|---|
| Weave | Linen | Threads over and under, each with its own slight thickness |
| Twill | Denim | A diagonal twill with faded warp threads |
| Wool | Heather | Thousands of short fibres, softened like felt |
| Paper | Shell | Pressed bumps, lit from one side |

### How a tile becomes texture

`FilmGrain.swift` turns each tile into light and dark specks around its own average brightness (where the tile is see-through, mid grey is added behind it). Above middle grey becomes white and below becomes black, with alpha growing away from the middle. Tiled over any colour, it adds texture without greying it.

The weaves draw one texture pixel to two screen pixels on Retina. At one to one, the four textures were the same faint fuzz and picking one seemed to do nothing (Albor, 15 Dec 2026).

### Strengths

| Where | Strength | Why |
|---|---|---|
| A theme's grain at the knob's end | 0.18 | Zigzag's: "as much as reads as texture without becoming noise" |
| A theme's other textures at the knob's end | 0.4 | `Surface.themeGrainOpacity`, set for Arc's softer tiles |
| A colourway's material at the knob's end | 0.2 | `SpaceChromeBackground.materialStrength`; a quarter softer on a dark sidebar, except on the deep colourways |
| Plain-space glass grain (Settings › Appearance) | grain × 0.4 | `albor.glass.grain` |
| Onboarding's backdrop | 0.08 | `Surface.grainOpacity` |
| First light (drawn version) | 0.18, falling to 0 during the fold | `AlborIntroView` |
| First light lens layer | 0.14 | `AlborIntroView` |

Performance: grain is drawn only when its strength is above 0.001, because each overlay blend is a compositing pass on every frame the window redraws, visible or not.

## Paper on the new tab

<!--viz:paper-->

The new tab page is Albor's paper: the `AlborPaper` texture under the page, the mark in the space colour, and a faint big mark bleeding off the bottom right (520 pt on its glyph box). The big mark is darker than the card so it recedes: `#888` at 6% in light, black 22% in dark. The page itself is neutral white (owner, 12 Dec 2026; it was warm `#FFFDF9`).

Widgets on the new tab are drawn *on* the paper, not on cards (see [Components](components.html)).

## Paper on the sun

The app icon's sun is watercolour on cold-press paper, the only place texture meets gold. The recipe is in [Identity](identity.html#the-app-icon). The owner's rules that shaped it:

1. "Watercolour, but refined, not too imperfect."
2. "Brighter, a little more morning sun."
3. The edge stays sharp and plain: the paint is clipped to the vector outline.
4. Paper goes on the sun only, not the tile.
5. "Paper should look like paper, never change the colour." The specks are centred on the gold's own mean.

## Paper in First light

The film is made of paper cut-outs, and keeps its warm cream tones (owner, 22 Dec 2026). The live version of the same scene (still in the code) records its tones: each layer is a little lighter toward the viewer, so depth reads as tone.

<!--viz:intro-paper-->
