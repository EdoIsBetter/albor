---
title: Polish review
kicker: Chapter 13
lede: Why Albor feels less finished than Zen, measured against Zen's own source and Apple's Human Interface Guidelines. A ranked list from 19 Dec 2026, and what has been done about it.
summary: Ranked fixes from a side-by-side with Zen and Apple's guidelines.
---

## How this was done

1. Read Zen's own source (`zen-browser/desktop`: `zen-theme.css`, `zen-tokens.css`, `vertical-tabs.css`) for its tab, colour and motion values.
2. Read Apple's Human Interface Guidelines pages: Sidebars, Toolbars, Materials, Layout, Typography, Color, Motion, Designing for macOS.
3. Captured both browsers at the same window size (1512 × 902, dark, 19 Dec 2026) and measured them pixel by pixel.

<!--viz:shot:sidebar-vs-zen|Left: Albor Debug. Right: Zen. Same window size, both dark.-->

## The short answer

Zen feels calm because it keeps the spread small: one text brightness, a sidebar only a step darker than the page, almost nothing on a new tab, short simple motion, and one icon set. Albor has more ideas on screen at once, and each one uses its own contrast, weight, colour or motion.

## Ranked fixes

| # | What | Measured | Zen / Apple | Proposed fix | Where |
|---|---|---|---|---|---|
| 1 | Tab titles use three brightnesses | Albor titles peak at 102 (sleeping tabs, 55%), 170 (normal) and 255 bold (selected) | Zen: every title 168, the selected tab shown by its fill alone | One title colour for all tabs; selection by fill; sleeping tabs at 80% or not dimmed | `SpaceTab.swift:125, 144, 166, 179`; `Surface.unloadedOpacity` 0.55 |
| 2 | The sidebar is far darker than the page | Albor sidebar 7, page 40 (of 255); Zen sidebar 40, page 61 | Apple: controls and content as two layers that stay related | Lift the dark sidebar so it sits one step below the page. Why this window's sidebar reads near black (glass over a dark desktop, or the space colour) is not yet verified | `SpaceTheme` dark chrome, the window glass |
| 3 | The new tab is crowded | 11 separate things: clock, greeting, countdown, weather with 5 days, 3 reading links, focus timer, calendar, 3 dock tiles, Customize, field, the big mark | Zen and Dia show a field and little else. Apple: "comfortable information density" | Default to the field and the clock; every widget opt-in from Customize | `AlborNewTabPage.swift`, `AlborNewTabSettings` |
| 4 | Selected states are loud | Selected favourite tile: white 45% in dark | Zen: white 13–30% for a selected essential, with a 0.8 / 1.5 px shadow | Selected tile near 25–30% white in dark, with a hairline shadow | `Surface.favoriteSelectedFill` |
| 5 | Colour in the toolbar | The bookmarks bar shows full-colour favicons under the address | Apple: "Reduce the use of toolbar backgrounds and tinted controls"; prefer a monochrome toolbar. Zen hides the bar by default | Bookmarks bar off by default, or its icons at lower saturation | Bookmarks bar view |
| 6 | Motion on every hover | 49 toolbar and sidebar icons play a motion each time they are hovered | Apple: "avoid adding motion to UI interactions that occur frequently". Zen: 0.06–0.15 s fades and moves | Play icon motion on click or state change only; keep hover to a fill | `AlborIcon` specs |
| 7 | Many motion curves | 135 animations written in place across 38 files | Zen: a few eases at 0.1–0.15 s | Three motion tokens (quick, panel, emphasis); every animation uses one | see the Audit chapter |
| 8 | Two icon families | 137 SF Symbols still sit beside `AlborIcon` (Lucide) | Zen: one set. Apple: "Minimize the number of typefaces"; the same holds for icons | Move chrome icons to `AlborIcon`; keep SF Symbols for menus only | see the Audit chapter |
| 9 | Light weights at small sizes | Paper numbers use `.light` (weather, focus 28 and 40 pt) | Apple: avoid Light and thinner weights, "especially when text is small" | Regular under 40 pt; keep the 76 pt clock thin | `AlborPaperWidgets.swift:31`, `AlborFocusPanels.swift:105`, `AlborFocusViews.swift:165` |
| 10 | The intro cannot be cancelled | Clicks and keys are held back while it plays | Apple: "Let people cancel motion" | Owner's earlier decision: no skipping. Listed only because it conflicts with Apple's rule | `AlborIntro.swift:126` |

## Done: the sidebar pass (19 Dec 2026)

The owner chose Zen's way for items 1, 2 and 4. Measured again in Albor Debug afterwards:

- Titles: every row now 80% white and regular weight, as Zen (folders too). Measured: every title peaks at 210 of 255, where before it was 102, 170 or 255. Sleeping tabs fade their icon only.
- Sidebar tone: the darkest tone is now lightness 0.17 instead of 0.12. The Home space (tone 0) measures 21 of 255, where before it was 7; the page is 41.
- Selected favourite: 30% white in dark with a faint 0.8 pt lift. This only shows with the Liquid Glass tab off; with it on, the selected tile is glass.

## Done: the second pass (19 Dec 2026)

- Toolbar: the bookmarks bar shows on a new tab only (item 5); the address shows the site alone, the path on hover.
- Sidebar: Clear shows only while the divider row is hovered.
- Site icons: each page keeps its own icon (Docs and Slides no longer share one), chosen by real pixel size and drawn at exactly the pixels its place needs.
- New tab (item 3): a fresh new tab is the field and the clock; every widget is opt-in from Customize.
- Icon motion (item 6): hovering no longer moves an icon; its motion plays once when clicked, as Apple asks for frequent interactions.
- Light weights (item 9): numbers at 40 pt and under use Regular; the big clocks stay light.

<!--viz:shot:corners-zoom|The page card's corner at 12, 14 and 16 pt, drawn on 19 Dec while choosing (the app now uses 11), with continuous corners on a real Albor capture.-->

## Done: since then (19–22 Dec 2026)

- **Corners:** the page card and the floating sidebar went from 20 to 11, concentric with the window's own corner.
- **Icons (item 8):** drawn SF Symbols went from 137 to 91, and `AlborIcon` from 69 uses to 167.
- **Edge chip:** it comes out only at the middle of the edge, after a short rest.
- **Floating sidebar:** its glass frosts the page under it, and its titles wear a stronger ink.

## Matches that need nothing

- Tab row height: Albor 38 pt, Zen 40 pt.
- Card inset 6 pt, toolbar 40 pt, favourite tiles 41 pt, field 600 × 44: all measured and consistent with the tokens.
- Continuous (G2) corners and concentric radii, as Apple asks for toolbars.

## Still open

1. Item 7: fewer motion curves. Small panels now have one rule; and the code follows it.
2. Item 8: the last 91 symbols.
3. Item 10: the intro can't be skipped. That was the owner's choice; Apple advises letting people cancel motion.
