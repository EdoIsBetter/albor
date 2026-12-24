---
title: Layout & shape
kicker: Chapter 8
lede: One card, six points from everything. Dia's measurements, Apple's corners, and a plan for every element before it is built.
summary: The frame, sidebar, toolbar, new tab layouts, the spacing scale, sizes, radii and concentric corners.
---

## The frame

<!--viz:frame-->

<!--viz:shot:newtab-dark|Albor Debug, 19 Dec 2026, dark, quiet layout. Measured from the capture: card 6 pt from every window edge; toolbar 40; field 600 × 44 with its centre at 0.47 of the page; favourite tiles 41 tall. The page card's corner has since gone from 20 to 11.-->

| Name | Value | Meaning | Code |
|---|---|---|---|
| G, window gap | **6** | Every first-level card sits 6 from the window's edge and 6 from its neighbour | `Chrome.pageInset` (plan §9, 4 Dec; was 12) |
| Card radius | **11** | The page card, split panes and the floating sidebar. Concentric with the window: its corner measures 17, the card sits 6 inside it, 17 − 6 = 11 (owner, 19 Dec 2026; was 20) | `Radius.card` |
| Panel radius | **20** | Extension popups, the update prompt, password cards, space cards in the Library | `Radius.page` |
| Toolbar | 40 tall, the top of the page card; 32 pt controls with the tabs' shape, r12, 4 from every edge and 4 apart; buttons inside the field 28, r10 | Dia's height (owner, 12 Dec); one shape for tabs and controls (owner, 22 Dec 2026) | `TopBarMetrics` |
| Split view | No shared toolbar. A row of 44 on the backdrop (32 controls, the cards start 50 from the window's top): the split's name, then its minimised panes, then **Add**. A minimised pane is its page's picture (52 × 28, r8) with the site's icon (16) over the top left corner, 6 past it, a soft shadow and no line; the last ends 8 before Add. The name, Add and ⋯ are bare, as the toolbar's buttons: a soft fill under the pointer only, never a line (owner, 24 Dec 2026). Under it each page is a card of its own, 6 apart, r11, with a whole toolbar: handle, back, forward, reload, address, minimise, close. The toolbar of a pane not in use is at 70% | Every page keeps its own controls and nothing covers a page (owner, 23 Dec 2026, after Dia's Splits) | `AlborSplitView` |
| A split's colour | One of seven colourways, or none (as designed). It fills the name and Add, the one fill they have at rest, and tints one card round the row and the pages at the strength chosen (half, to begin with). That card is r11 and keeps the usual 6 from the window on every side, as a page does; its pages lie 6 inside it, r5 (11 − 6). Edge to edge, it is flush and square | The frame says which split this is, and the gap round a card is always there (owner, 23 Dec 2026) | `AlborSplitTint`, `AlborSplitMetrics.inset`, `SplitRecord.color`, `.strength` |
| Split pane, least width | 220. Another pane that would leave less minimises the one used longest ago. If the window itself gets narrower, a toolbar drops its extensions under 480, the field's own buttons under 380, back, forward and reload under 180, and minimise under 150. Close always stays | A page narrower than that can't be read | `SplitViewManager.paneMinimum`, `AlborSplitMetrics` |
| Bookmarks bar | 28, directly under the toolbar, in the same card | On a new tab only (owner, 19 Dec 2026) | |
| Address | The site alone at rest, the path under the pointer | As Safari shows it (owner, 19 Dec 2026) | `TopBarView` |
| Page top | 6 + 40 (+ 28) | | `AlborLayout.pageTop` |
| Window buttons | 14 pt lights, top 19, 18 from the left, centred on the toolbar's line | Dia's (owner, 12 Dec). At the window's top left even with the sidebar on the right, as on every Mac window (owner, 23 Dec 2026) | `AlborTray` |
| Edge to edge | Toolbar, bookmarks bar and page join with no gap between them. The toolbar is 46 tall with its controls in the middle; the window buttons and everything else on that line sit 3 higher than beside a card (centre 23, not 26) | Settings › Appearance › Page edges (owner, 23 Dec 2026) | `WindowView` |

## Sidebar

| Name | Value | Code |
|---|---|---|
| Default width | 224 (three favourite columns) | `SidebarWidth.standard` |
| Content inset | 6 on both sides | `Spacing.sidebarInset` (owner, 12 Dec; Dia's) |
| Content top | 49 (16 below the lights) | `Spacing.sidebarTop` |
| Tab row | 36 tall (Roomier 38), 2 apart, r12 | `Tab.height`, `Tab.radius` |
| Favourite tile | 41 tall, 6 apart, 6 above the space title | `Size.favoriteTile`, `Spacing.favoriteGap` |
| Space bar | 13 pt icons on a 17 pt pitch (Zen's) | `AlborZenSpaceMark` |
| Footer buttons | 28, icons 15 | `SidebarChrome` |
| Floating sidebar | the same column as a card: r11, 6 from the window, its own shadow | `SidebarHoverOverlayView` |
| Resize line | 1.5 pt, on the floating card's edge, or 1 pt from the page beside the pinned sidebar; tapers over 18% at each end, fades over 12% | `SidebarResizeView` |

## Top tabs

With tabs on top, the tabs get a row of their own on the window's backdrop, and the same toolbar and page card sit under it (`AlborTopTabs`; owner, 22 Dec 2026). They are the sidebar's own tabs: 36 tall, r12, the same selection and Liquid Glass.

| Name | Value |
|---|---|
| Row | 44 from the window's top, tabs centred on the window buttons' line (26); the card starts at 50 |
| Tab width | 200 at most, 76 at least; past that the row scrolls sideways |
| Gaps | 2 between tabs, 12 between the favourites and the open tabs |
| Favourites | up to 40% of the row, then they scroll among themselves |
| Room to move the window | 40, always empty at the row's end |
| Hidden (⌘S) | the row comes out over the toolbar as a floating card, 46 tall |

## The new tab

A fresh new tab is **the field and the clock**. Every widget is added by the person, from Customize (owner, 19 Dec 2026). The mic shows on the resting field too (owner, 21 Dec 2026).

<!--viz:newtab-layouts-->

| Part | Value |
|---|---|
| Field | 14 radius, a soft control, 40 tall; shortcut chips 56 wide |
| Big mark | 520 pt on its glyph box, bleeding off the bottom right; `#888` at 6% light, black 22% dark |
| Favourites dock | tiles 34, 8 apart, 20 from the bottom |
| Quiet layout | corners 40 from the sides, 34 from the top, 64 from the bottom; field centre at 46% of the height |
| Columns | from 9% in and 22% down; widgets at 66%, 25% wide; below 860 wide, quiet instead |
| Lock | centred 4% above the middle of the space over the dock |
| Stack gap | 22 between greeting, field and favourites |

## Spacing

`2 · 4 · 6 · 8 · 12 · 16 · 20 · 24` (`Spacing.xxs` … `xxxl`). Most used: 8, 6, 4, 12, 2.

<!--viz:spacing-->

### Sizes

| Token | Value | Use |
|---|---|---|
| `row` | 32 | A list row |
| `panelRow` | 40 | A row in a panel (Create a Space, settings pop-ups) |
| `chromeControl` | 36 | Title row, URL bar, search field |
| `iconButton` | 28 | Icon buttons |
| `navRow` | 28 | Navigation rows |
| `favicon` | 16 | Favicons |
| `rowGlyph` | 13 | Inline glyphs in a row: audio, lock, chevron |
| `rowButton` | 20 | The hover-only close button in a row |
| Albor buttons | 36 tall, 16 side padding | `AlborButtonMetrics` |

### Rules

- **Plan, then measure.** Every element is planned in `spacing-plan.md`, built to the numbers, then measured in the running app (2× screenshot, pixel edges ÷ 2). No fixing by eye.
- **Equal gaps read as one system.** The window gap, the sidebar inset and the favourite gap are all 6.
- **Floating things stay inside the window**, 8 from its edges, and 6–10 from what opened them.

## Shape

### Corners

Continuous (G2) corners on every rounded rectangle: windows, cards, buttons, fields, chips, tiles. Circular (G1) only for circles and capsules. `Radius.shape(_:)` always makes a continuous shape (the owner's Apple corner rule).

<!--viz:radius-->

| Token | Value | Use |
|---|---|---|
| `xs` | 4 | Favicon |
| `sm` | 6 | Icon button, menu item, small chip |
| `card` | 11 | The page card, split panes, the floating sidebar |
| `md` / `lg` | 12 | Rows, tiles, cards, settings groups |
| `control` | 14 | Soft filled controls: fields, panel rows, buttons |
| `xl` | 16 | Dialogs, toasts, panels, the edge chip, the tab card |
| `page` | 20 | Floating panels, dialogs, widgets |
| `xxl` | 24 | Command palette |

### Concentric corners

<!--viz:concentric-->

**Kept on purpose:** sidebar rows and tiles at 12 inside the floating sidebar's 11. They sit away from the card's corners, so the curves never run side by side (owner, 22 Dec 2026). The toolbar's controls are 12 too: they match the tabs, not the card's corner.
