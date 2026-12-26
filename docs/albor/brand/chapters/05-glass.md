---
title: Glass & materials
kicker: Chapter 5
lede: Three materials, each with one meaning. Flat is content, a well is a fixed home, glass is anything that floats for a moment.
summary: Flat, well and glass; Liquid Glass by job; the window's own glass; elevation and shadows; Reduce Transparency.
---

## Three materials

<!--viz:materials-->

| Material | Meaning | Recipe | Code |
|---|---|---|---|
| **Flat** | Content: the page card, rows, notes | The plain surface and a 0.5 hairline | `Surface.raised`, `hairline` |
| **Well** | A fixed home cut into the chrome for a group of two or more controls: the window buttons on the toolbar and the Library's sections | Fill black 7% (dark 28%); inner shadow black 14% (45%), radius 1, y 1; 0.5 stroke black 8% (30%); a lit lower lip, white 80% (7%), 0.5 below | `AlborWell` (from EBrowse's `.lights-tray` and `.btngroup`) |
| **Glass** | Anything temporary that floats above | Liquid Glass on macOS 26, a material before it | below |

Rules: a well holds only fixed groups (never a single button, and never controls that change from page to page). No well inside a well or inside glass.

## Glass, by job

<!--viz:glass-jobs-->

| Surface | Glass | Why |
|---|---|---|
| Toasts | **Clear** Liquid Glass with a scrim under the words: white 62% in light, black 60% in dark | Reads over any page; the scrim keeps primary text at 4.5:1 or better in the worst case |
| Toolbar panels: site menu, the lock's site panel, ⌘D bookmark card, application menu | **Regular** Liquid Glass, the arrow part of the same outline | Dense text stays readable; the glass flows into the arrow |
| The tab you're on | **Regular, interactive** Liquid Glass that reacts to the pointer | Settings › Appearance › Liquid Glass › On tabs, on by default |
| Settings' section list | The window's own glass, Frosted or Liquid | Navigation floats beside the settings. The cards stay solid, for reading (owner, 23 Dec 2026) |
| Settings' buttons, pop-ups and chosen segment | **Regular, interactive** Liquid Glass over a touch of ink; only the ink before macOS 26 | Controls answer the pointer |
| Edge chip | Regular Liquid Glass | Floats at the page's edge |
| The auto-hide sidebar, when the space's chrome is glass | **Regular** material (Frosted) or **regular** Liquid Glass (Liquid), over the page | It frosts the page under it, not the desktop behind the window. Clear glass left the page as sharp as the titles on it (owner, 22 Dec 2026) |
| Floating focus timer | Regular glass (macOS 26), a dark material before it | Above every app |
| Tooltips | **Dark** Liquid Glass in light and dark, the AI panel's (owner, 24 Dec 2026) | Plainly the browser speaking, over any page |
| Search panel (toolbar field, ⌘T) | Regular Liquid Glass with the floating surface's scrim (owner, 24 Dec 2026) | Up for a moment, like the toolbar panels |
| Password cards, centred pop-ups | **Regular** Liquid Glass with the floating surface's scrim, as anything up for a moment (owner, 24 Dec 2026) | Small and dense |
| Anything up for a moment: tab card, favourite preview, find bar, zoom, PDF controls, Peek's buttons, selection card, small sidebar cards, Control-Tab switcher | **Regular** Liquid Glass over the toasts' scrim (black 60% dark, white 62% light); regular material + `glassEdge` + floating elevation before macOS 26 or with Reduce Transparency | One glass for all of them (owner, 23 Dec 2026). Second-line text is `glassSecondaryText` (primary at 72%), not the system's secondary, which falls under 4.5:1. `nookFloatingSurface`; `thick` is only for the solid sidebar and the toasts' fallback |
| Cards that come and go: approvals, questions, pickers, menus, popovers | **Liquid Glass**, never frosted: no blur material under the glass, only a light scrim where words need it | Owner, 24 Dec 2026. The side panel that holds AI and Notes keeps its light frost |
| Buttons that stay put: Customize and the shortcuts on the new tab page, the empty favourites, the update chip, an open toolbar button, the error pages' quieter button, the chat's copy button, setup's search engines | **Frosted**: `ultraThinMaterial` under a veil, white 10% in dark, black 7% in light (white 50% on the window's chrome). No edge line. The button fill with Reduce Transparency. `nookFrostedControl` | Owner, 24 Dec 2026. Buttons inside a glass popup or a small window keep the plain fill: no glass on glass |
| Widgets (Customize) | Liquid Glass, the Albor surface, or none | Owner's choice per page |

One rule for every glass: **the glass is a layer behind the content, never its container.** Content inside a glass effect gets vibrant styles that follow the page behind, not the scrim, and could turn dark text onto a dark scrim. Since 19 Dec the selected tab, the favourite tile and the edge chip follow this too: their icons had come out dark on dark. Behind, text keeps plain appearance colours.

## The window's glass

The chrome itself can be glass: Settings › Appearance › Glass, Frosted or Liquid, with Transparency and Grain.

<!--viz:window-glass-->

| Case | Recipe |
|---|---|
| A plain space | its chrome colour × (0.92 − 0.82 × transparency) over the blurred desktop |
| A themed space | the theme's gradient × (0.10 + 0.88 × intensity): "clear glass to nearly solid" |
| A colourway | the same, but never less than a floor: Liquid 80% in light and 82% in dark, Frosted 30%. The wallpaper can't turn Mint olive, and titles stay readable |
| Frosted | A thin coat: about a third of a colourway's colour, over a 60% black or white veil, over the blur. The veil calms the wallpaper and holds the titles' contrast (Yab's recipe with a bit more colour, owner, 22 Dec 2026) |
| Grain on Frosted | Thins with the colour, so the frost stays clean. Woven materials keep their strength |
| A colourway's Liquid Glass | **Regular**, Apple's choice for a sidebar with text. Other themes keep clear glass |
| Blur | WindowServer's: `NSVisualEffectView` (.hudWindow, always live) for Frosted, `AlborFrost`, `NSGlassEffectView` for Liquid |
| Inactive window | Stays glass; its colour loses 30% of its strength |
| A theme's forced mode | reaches the material too, so the glass matches the chrome |
| Small previews | no live blur: each one is a WindowServer layer of its own |

### Each colour picks its glass

| Glass | Colours | Why |
|---|---|---|
| **Frosted** | Smoke, Silver, Paper, Linen, Denim, Heather, Shell | Matte colours and soft materials: a shiny pane would fight them |
| **Liquid** | Blue, Navy, Blush, Peach, Mint, Sky, Lilac, Coral, Ocean, Iris, Pine, Berry, Dawn | Clear and vivid colours, which light suits |

Picking a colour sets its glass (owner, 22 Dec 2026). The Glass setting can still change it for that space, until another colour is picked. Spaces coloured before this keep the glass they had.

## Elevation

<!--viz:elevation-->

| Level | Shadow | Use | Code |
|---|---|---|---|
| Flat | none | Conditional elevation | `Elevation.flat` |
| Raised | black 5%, radius 2, y 1, with a hairline | Active row, tile, settings group | `Elevation.raised` |
| Page | black 20% radius 6 y 2, plus black 8% radius 1 | The page card, drawn apart from the web view | `nookWebPageShadow` |
| Floating | black 16%, radius 32, y 12, with its own hairline | Menu, palette, toast, dialog | `Elevation.floating` |
| Extension popup | black 45% (dark) / 18% (light), radius 18, y −6 | The popup panel | `AlborExtensionPanel` |
| Tab lift | black 20%, radius 8, y 3 | A tab being dragged | `Tab.liftShadow*` |
| Switch knob | black 18%, radius 1, y 0.5 | `NookSwitch` | |

Shadows must never be cut off. The glass sidebar's shadow is cut out where the card lies, so it never darkens the glass. Small windows (tooltips) keep 12 of room round the plate for the glass's own shadow. The extension panel keeps a 48 pt margin for its shadow.

## Reduce Transparency

Settings › Appearance › Liquid Glass takes it away without that (owner, 25 Dec 2026). **On tabs** covers the open tab and favourite. **Everywhere else** covers all other glass inside the window, the AI panel's and Notes' too. The window's own glass stays, as each space chose it on purpose. In its place:

| Instead of glass | A card that floats | A control that stays put |
|---|---|---|
| Solid | The raised surface, the glass edge and the floating shadow | The button fill, no outline |
| Frosted | A regular material, with the same edge and shadow. Allowed only because the person chose it | A thin material under the button fill, no outline |

The AI and Notes panels' own ground follows it too (owner, 25 Dec 2026): Solid is one flat colour with nothing showing through (`AlborPanelCard.ground`), Frosted keeps the light frost.

New glass goes through `alborGlass` (`yabGlass` in the panels), never `glassEffect` directly, so both switches reach it.

With Reduce Transparency on, every glass above becomes the solid floating surface, and the window's chrome becomes opaque. Nothing else changes.
