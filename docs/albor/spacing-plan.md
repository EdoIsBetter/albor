# Albor spacing plan

Written before any UI code. Every element is built to these numbers, then measured in the
running app (2× screenshot → pixel edges ÷ 2) and ticked off here. No fix-up edits by eye.

Source of truth: EBrowse's audited CSS (`~/ebrowse/src/ui/layout.css`, "spacing audit" block),
checked against an EBrowse screenshot from 2026-11-27 (1440 × 900 pt window).
Units are points. "Nook:" names the token or file that carries the value in this fork.

## The system

| Name | Value | Meaning |
|---|---|---|
| G | 12 | Window gap. Every first-level card sits 12 in from the window edge and 12 from its neighbour. |
| R | 20 | First-level card radius (toolbar, page, notes, auto-hide sidebar card). |
| Nested radius | R − inset | Concentric. 8 inset → 12; 4 inset → 16; 8 inset in a 16 → 8. |
| Corners | continuous (G2) | Rounded rects use `.continuous`; circles and capsules are G1. |

## 1. Window frame

| Element | Value | Nook |
|---|---|---|
| Page card, left (sidebar pinned) | sidebar column right edge + 12 | WindowView `SpacesSidebar` trailing padding 12 |
| Page card, left (sidebar hidden/auto) | 12 | `Chrome.pageInset` 10 → **12** |
| Page card, right (no notes) | 12 | `Chrome.pageInset` |
| Page card, right (notes open) | notes width + 24 | notes column, see §5 |
| Page card, bottom | 12 | `Chrome.pageInset` |
| Page card, top | 12 + 44 + 8 = **64** | toolbar card + 8 gap (§2) |
| Page card radius | 20, all four corners | `Radius.page` 14 → **20** |
| Split view gap | 12 | `Chrome.splitGap` = pageInset (follows) |

## 2. Toolbar card (Nook's `TopBarView`, detached from the page)

| Element | Value | Nook |
|---|---|---|
| Position | top 12, left/right = page card's left/right | WebContent: top bar above page with 8 spacing |
| Height | 44 | `TopBarMetrics.height` 40 → **44** |
| Radius | 20, all corners (it's its own card, not the page's top edge) | TopBarView clip shape |
| Inner padding | 4 all round → controls are 36 tall | `horizontalPadding` 6 → **4**, `verticalPadding` 5 → **4** |
| Gap to page card | 8 | VStack spacing 8; drop the 1pt bottom border |
| Nav group (sidebar toggle, back, forward, reload) | one capsule-ish group, 36 tall, radius 16, padding 4 | navigationControls container |
| Buttons inside the group | 32 × 28, radius 12 (16 − 4), no gap between | nav buttons |
| Group → address field | 8 | HStack spacing 8 |
| Address field | 36 tall, radius 16 (20 − 4), fills the width | urlBar |
| Trailing buttons (focus, notes, extensions) | 28 × 28, radius 12, centre-to-centre 40 (gap 12) | trailing HStack |
| Last button → card right edge | 8 (4 padding + 4 margin) | trailing padding 4 |

Concentric check: card R20 → 4 inset → group/field R16 → 4 inset → buttons R12. ✔

## 3. Sidebar (pinned)

Column: x 12 → sidebar width − 12 from the window's left edge; content inset 8 inside it, so
rows and tiles start at **x 20**.

Revised 2026-11-27 before building, after measuring the native lights on macOS 27: they sit at
x 19–79, y 19–33 (14pt, 23 apart). They stay where AppKit puts them (moving them is what makes
lights jitter on resize/full screen); the tray is drawn around them instead. Nook's space title
row stays between tiles and tabs: it also folds pinned tabs and is the pin drop target (confirmed by the user 2026-11-27).

| Element | Value | Nook |
|---|---|---|
| Column outer padding | leading 12 (window gap), trailing 12 (gap to page) | WindowView `SpacesSidebar` |
| Content inset | 8 | `Spacing.sidebarInset` 8 ✔ |
| Window-button tray | x 12, y 12, **76 × 30**, radius 15 (capsule), a *well* (see Materials) | `AlborWindowButtonTray`, drawn at window level so it never moves with a card |
| Traffic lights | moved to x 20 / 43 / 66, y 20 (14pt): 8 clear inside the tray on every side | `AlborWindowButtons`: re-applied whenever AppKit lays them out again; left alone in full screen |
| Duplicate sidebar toggle | removed from the sidebar (it lives in the toolbar's nav group) | `titleRow`, left position only |
| Tray → pinned tiles | 12 (window gap): tiles top = 12 + 30 + 12 = **54** | `Spacing.sidebarTop` 52 → **54** |
| Pinned tiles | 44 tall, radius 12, gap 8 | `Size.favoriteTile` 48 → **44**, `favoriteGap` 8 ✔ |
| Tiles → space title row | 12 | `Spacing.sectionGap` 10 → **12** |
| Space title row | 32 tall (same box as a tab row), radius 12 | uses `Tab.height` |
| Space title → first tab | 12 | `sectionGap` |
| Tab rows | 32 tall, radius 12, 2 apart | `Tab.height` 36 → **32**, `Tab.verticalInset` 2 → **1** (stride 34) |
| Row icon → title | icon 16 at x 28, gap 8 → title x 52 | `rowPadding` 8, `Spacing.md` 8 ✔ |
| Footer buttons | 28 × 28, bottom edge 12 from the window, first at x 20 | `SidebarChrome.button` 30 → **28**, `Size.bottomBar` 40 → **28**, sidebar bottom padding 8 → **12** |

## 4. Auto-hide sidebar card

Nook's auto-hide mechanics (hover edge, timing, motion) stay. Only the look changes. No notch
(the user turned it down, 2026-11-27): the window buttons move into the card instead.

| Element | Value |
|---|---|
| Card | x 12 → 12 + sidebar width (the pinned sidebar's column), y 12 → bottom 12; radius 20 |
| Material | raised surface, hairline edge, floating shadow (Nook's `nookFloatingSurface`) |
| Tray in the card | 8 from the card's corner → window (20, 20), 76 × 30 |
| Traffic lights | 8 inside the tray → close button at window (28, 28); back to (20, 20) when the card goes |
| Rows and tiles | same x as pinned (20 → width − 8); first tiles 12 below the tray → window y **62** (card y 50) |
| Footer | 8 from the card's bottom (window 700) |
| Page card | left 12 (window gap) while the sidebar is hidden |
| Full screen | no tray (AppKit shows its own lights in the hover band) |

## Materials (from the EBrowse wireframe, "Materials and the well")

| Material | Meaning | Look |
|---|---|---|
| Well | fixed home for a group of 2+ chrome controls (window buttons, toolbar nav group) | darker than its surface, pressed in: dark fill black 28%, inner shadow 0/1/2 black 45%, 0.5 inner hairline black 30%, 0.5 bottom highlight white 7%; light fill black 7%, shadow 14%, hairline 8%, highlight white 80% |
| Glass | temporary, floats above (menus, suggestions, hover cards) | Nook's existing popover materials |
| Flat | content (page card, active row, notes) | plain surface, hairline edge |

No well inside a well or inside glass; a single button never sits in a well.

## 2b. Thin top bar (revised 2026-11-27: "more standard page size"; padding stays, contents shrink)

| Element | Value |
|---|---|
| Bar | top **7**, height **40**, gap to page **7** → page top **54** (was 12 / 44 / 8 → 64) |
| Why 7 | the bar's centre lands on y 27, the window buttons' centre, so lights and controls share a line |
| Inner padding | **4** (unchanged, user) → controls **32** tall |
| Bar radius | **18**; controls **14** (18 − 4); buttons in the nav well **12** (14 − 2) |
| Nav group | 32 tall, inset 2 → buttons 32 × 28 (unchanged size and radius). **No well since 12 Dec 2026** (owner: extra noise; bare, as in Zen) |
| Address field | 32 tall, r14, text at 10 |
| Trailing buttons | 28 × 28, r12 (18 − 6); last one 6 from the bar's edge (4 padding + 2) |
| Page sides / bottom | unchanged, 12 |

## 5. Notes panel (redone 23 Dec 2026: the AI panel's look, without its box)

| Element | Value |
|---|---|
| Column | no card: straight on the window background (the space colour); full window height. Edge to edge it takes the toolbar's colour (`AlborSidePanelGround`) |
| Width | **320** default, 320–620, the AI panel's own (`AlborNotesMetrics`). A 12 pt grip on the page's edge shows the sidebar's line; a double click goes back to 320 |
| Head | 6 from the top, **60** tall: title 16 semibold (20 high) over the scope at 12 (16 high), 16 from the left. Aa, microphone, clock and ⋯ are 36 round on one shared glass; close is 36 on its own glass, 8 after it, 12 from the right |
| Text | 16 from the column's edges. Body 14, heading 16 semibold, title 20 bold, all times the note's zoom (70–250%); a list level is 22 in; the tick box 15 |
| Aa panel | the toolbar panel's glass with its notch, 264 wide, 8 from the column's edges at least. Title, Heading, Body / B I U S / bullets, numbers, tick boxes, quote / text size |
| Your notes | the AI panel's list of chats: two cards to a row, 10 apart, 136 tall at least, 12 inside; folders first, then pinned, then newest |
| Opens and closes | with its scope: a note for a tab, a site or a space is open there and closed elsewhere, and open again when you come back |
| Storage | `AlborNotes.json` in Application Support: notes with a place (space, site or page) and, apart from it, a folder. The old `notes.json` is read once and left as it was |
| Toolbar notes button | 28 × 28 r12 on the bar; "on" = a raised chip that follows the bar's light/dark, never colour |

## 5b. Space bar well (wireframe item 6)

| Element | Value |
|---|---|
| Well | capsule, **30** tall (r15), x 20 → sidebar width − 8 (same as rows), bottom 12 from the window |
| Inside | inset 1 → 28pt circular buttons (r14, concentric with the capsule) |
| Contents | library left, space dots centred, new space right; nothing else (settings live in the app menu and ⌘,) |

## 5c. New tab page (wireframe "New tab")

| Element | Value |
|---|---|
| Where | inside the page card whenever the space has no tab showing |
| Mark | Dawn mark, 76 pt, gold #EEB048: the only gold in the window |
| Greeting | 24 pt semibold, 24 below the mark ("Good morning / afternoon / evening") |
| Search field | 44 tall, radius 16, 480 wide (narrower on small pages: page width − 96), 20 below the greeting, focused on open; Return opens it like the address bar |
| Group | mark + greeting + field centred, nudged up by 1/10 of the page height |
| Watermark | the mark at 6% opacity, 420 pt, bottom-right, bleeding 25% off the card |
| Grain | Nook's film grain, faint |
| Shortcuts | not yet (the wireframe leaves it open) |

## 6. Hover card, focus mode

| Element | Value |
|---|---|
| Hover card | radius 16, padding 8, preview radius 8 (16 − 8), 8 from the row |
| Focus mode | page card inset 12 on all sides; toolbar slides down from the top edge on hover, same 44 card |

## Measuring

Per element: build → `scripts/albor/measure` screenshot at 2× → read edges → tick here with
the measured numbers. Nothing ships with an unticked row.

Tools: `scripts/albor/run` (build + launch with snapshots), `scripts/albor/snap` (window → 2× PNG +
traffic-light frames), `scripts/albor/edges.py IMAGE row|col AT [FROM TO]` (colour edges in pt).

### Layout (§1–2), 2026-11-27, 1200 × 720 window, sidebar pinned at width 260

| Element | Planned | Measured | ✔ |
|---|---|---|---|
| Toolbar card top / bottom | 12 / 56 | 12 / 56 | ✔ |
| Toolbar → page gap | 8 | 8 (page top 64) | ✔ |
| Page card left | 12 + 260 + 12 = 284 | 284 | ✔ |
| Page card right | 1200 − 12 = 1188 | 1188 | ✔ |
| Page card bottom | 720 − 12 = 708 | 708 | ✔ |
| Toolbar left / right | = page (284 / 1188) | 284 / 1188 | ✔ |
| Nav group inset | 4 (x 288, y 16–52) | x 288, y 16.5–51.5 (anti-aliased) | ✔ |
| Nav group width | 4 + 4 × 32 + 4 = 136 → ends 424 | ends 424 | ✔ |
| Group → address text | 8 + 10 = 18 → x 442 | 442.5 | ✔ |
| Trailing button | 28 tall (y 20–48), right edge 8 from card (1180) | y 20–48, 1179.5 | ✔ |
| Sidebar rows left / right | 12 + 8 = 20 / 272 − 8 = 264 | 20 / 264 | ✔ |
| Sidebar row → page | 8 + 12 = 20 | 20 | ✔ |

### Sidebar (§3), 2026-11-27, 1200 × 720 window, sidebar width 260, no favorites or pinned tabs yet

Found while measuring, fixed at the cause (not nudged): the space pager's hosting views took the
title bar's safe area and pushed every page down 14 (`PlatformPageView+macOS` → `safeAreaRegions = []`);
the separator is a 15pt band with its hairline 7 down, so the gaps around it are cut by
`AlborLayout.separatorLead`; New Tab now sits on the row stride (it reads as the list's first row).

| Element | Planned | Measured | ✔ |
|---|---|---|---|
| Tray | x 12–86, y 12–40 | x 12–86, y 12–40 | ✔ |
| Tray clearance round the lights (19–79 × 19–33) | 7 every side | 7 / 7 / 7 / 7 | ✔ |
| Favorites top | 52 | 52 | ✔ |
| Favorites → space title row | 12 | 12 (box ends 160, row 172–204) | ✔ |
| Title row → separator hairline | 12 | 12 (hairline 216–217) | ✔ |
| Hairline → New Tab row | 12 | 12 (row 229–261) | ✔ |
| New Tab → first tab | 2 | 2 (tab 263–295) | ✔ |
| Tab row height / sides | 32, x 20–264 | 32, x 20–264 | ✔ |
| Row favicon / title | x 28 / 52 | 28 / 52.5 (text anti-aliasing) | ✔ |
| Footer buttons | 28, bottom 708, first at x 20 | glyphs centred at y 694, x 34 → 680–708, 20–48 (button fill only shows on hover) | ✔ |
| Pinned tiles 44, gap 8 | 44 / 8 | not measured: the test profile has no favorites | — |
| Pinned rows (title → pinned, pinned → hairline 12) | 12 / 12 | not measured: no pinned tabs | — |

### Window buttons, tray and auto-hide card (§3–4), 2026-11-27, 1512 × 902 window

Lights are moved the Electron/Tauri way (frames shifted inside AppKit's own title bar view, each
button re-applied on every AppKit layout; never reparented). Debug commands drove the states:
`scripts/albor/cmd sidebar-show | sidebar-hide | overlay-show | fullscreen`.

| Element | Planned | Measured | ✔ |
|---|---|---|---|
| Lights, pinned | x 20 / 43 / 66, y 20 | 20 / 43 / 66, y 20 | ✔ |
| Tray, pinned | 12–88 × 12–42 | 12–88 × 12–42 (+0.5 lit lip) | ✔ |
| Favorites top, pinned | 54 | 54 | ✔ |
| Card | x 12–272, top 12, bottom 12 | 12–272, 12, 890 of 902 | ✔ |
| Tray in card | 20–96 × 20–50 | 20–96 × 20–50 | ✔ |
| Lights in card | x 28 / 51 / 74, y 28 | 28 / 51 / 74, y 28 | ✔ |
| Favorites top in card | 62 | 62 | ✔ |
| Footer in card | 8 from the card's bottom | buttons 854–882, card ends 890 | ✔ |
| Full screen | no tray, AppKit's lights | no tray; lights in AppKit's band | ✔ |
| After leaving full screen | lights back at 20, tray back | 20 / 43 / 66 · tray 12–88 | ✔ |

### Fixes 2026-11-27 (after user testing)

- Full screen: AppKit moves the real buttons into its hover band, so the tray stays and draws
  its own lights (`AlborFullScreenLights`): red closes, minimise is disabled (as macOS does in
  full screen), green leaves full screen. Measured: red x 20–34, green x 66–80 at y 20–34. ✔
- The window-button helper view no longer takes clicks (it sat over the toolbar's sidebar toggle
  whenever the sidebar was hidden).
- The auto-hide card resizes from its edge (Nook's handle, in a floating mode that stops at the
  narrowest width instead of hiding the sidebar).
- Space colour follows the swipe live: the pager runs its own event loop, where SwiftUI doesn't
  redraw, so the neighbouring fills are layers whose opacity the pager sets directly
  (`AlborSwipeCenter`). Fake swipe: grey 51,51,53 → ¼ 48,52,63 → ½ 45,53,72 → back on release. ✔

### Top bar, notes, space bar, new tab (§2b, 5, 5b, 5c), 2026-11-27, 1512 × 902 window

| Element | Planned | Measured | ✔ |
|---|---|---|---|
| Bar top / bottom | 7 / 47 | 7 / 47 | ✔ |
| Page top | 54 | 54 | ✔ |
| Nav well | 4 in: y 11–43, x bar + 4 | 11–43, 202 (bar 198) | ✔ |
| Notes chip | 28 × 28, y 13–41 | 1137–1165 × 13–41 | ✔ |
| Notes column (before 23 Dec 2026) | 238 wide, 12 from page and window | page ends 1250, text 1271 (column 1262 + 8), window 1512 | ✔ |
| Notes header (before 23 Dec 2026) | centred on y 27 | title glyphs 24.5–32 | ✔ |
| Space bar well | 30 tall, bottom 12 | 860–890 of 902 | ✔ |
| New tab mark | glyph 76 wide | 811–887 | ✔ |

### New tab and glass, 2026-11-27 (after user feedback)

- New tab page opens from New Tab, ⌘T and the sidebar's New Tab row (`AlborWindowUI.newTabOpen`), closes on
  opening something, picking a tab, or Esc. The web view under it is hidden, so its circular-cornered fill no
  longer fringes the card's continuous corner.
- Wireframe values: mark 76 on the glyph, greeting 14 below it, field 18 below (radius 14, 44 tall). Placement
  from the user's reference (Dia): field ≈ half the page wide (400–600) with its centre at 42% of the card.
  Measured: field ≈ 598 wide, centred, centre at 41.7%. ✔
- Watermark: 520 on the glyph, 150 / 210 past the card's right / bottom; dark: black 22% (darker than the card,
  recedes), light: #888 at 6% (wireframe).
- Paper: seamless tile generated by `scripts/albor/paper.py` (fine fibre, emboss 1.2, alpha .30), shown at 16% in
  dark / 30% in light. Measured contrast in dark: ±6 levels.
- Glass: every `nookFloatingSurface` is now material glass with a 12% edge; centred pop-ups (palette, tab
  switcher, dialogs) are thick glass (the palette is Liquid Glass since 24 Dec 2026); the palette has a light scrim and sizes from its own window.

### Brand pass and address panel, 2026-11-27

- New Tab / ⌘T opens a real tab ("New Tab", about:blank#albor-new-tab) that shows the new tab page; typing there
  loads in that tab. The bar shows "Search or enter address" and takes the page's colour on a new tab.
- Address panel (Dia-style): clicking the address field opens the palette anchored on the field (top = bar top,
  left = field − 4, width = field + 8, radius 18), thick glass. Footer: "Ask Albor AI" toggle (raised when on;
  Return then asks the assistant in the side panel, or leaves the question in its field without an API key) and
  Go, the panel's one gold element (gold ink on gold).
- Glass window background: Nook's translucency setting, now on by default, renamed "Glass window background",
  covering plain spaces too (space colour at 62% over the blurred desktop); solid in full screen. Not visible in
  the in-app snapshot (WindowServer draws the blur), so unmeasured.
- Icons: the brand's 21 line icons (16 grid, 1.5 stroke, round) as template assets `AlborIcons/*`; used in the
  toolbar, notes, footer and New Tab row.
- Dawn (#EEB048 / #F2B95A dark) as `NookDesign.Surface.dawn`: the loading light, the active space's icon/dot.
  One gold per region: the new tab page's gold is the mark, the address panel's is Go.
- Wordmark: "albor" in Comfortaa (brand direction D, OFL, Nook/Fonts) in the first-run hello and the About window.

## Pass: bar contrast, library, settings, warm neutrals (2026-11-27)

Decisions: field icons and placeholder follow the bar's darkness, not the system theme; hover
is a tint over the bar (white 8% on dark, black 4% on light), never a new colour. Warm brand
neutrals replace Nook's cool greys: window #F3EFE8 / #1B1916, raised #FFFDF9 / #252220
(`NookDesign.Surface.alborWin` / `alborSurface`). Toggles keep the macOS accent (brand rule).

| Element | Plan | Measured |
|---|---|---|
| Library column | 148 wide, hairline on its edge | hairline at x 147–148 |
| Library header | top 54, 32 tall; back icon centred on the rows' icon column | chevron moved +2 to x 21–23.5 (glyph sits left of its 16 box, same as rows' icons) |
| Library labels | text line x 40 for header and rows | "Library" and "History" both start at x 41 |
| Library rows | 32 tall, 2 gap, chosen row raised | Downloads fill 195–225 (Tab 32 with 1 inset) |
| Download x | 24 round, right edge on the row's 4 inset | layout only (hover-only, not snapped) |
| Settings | brand line icons in 20 boxes, no tiles; About row at the foot, row metrics | snapped; title bar on the page surface, no seam |
| Spaces "+" | 32 gold circle, gold ink plus (the page's one gold) | snapped |

## Pass: sidebar brand + spaces cards (2026-11-27, later)

Radius: rows (`Radius.md`) 8 → 12, matching the tab row and the nested rule (card 20 − inset 8).

| Element | Plan | Measured |
|---|---|---|
| Favorites empty | 3 ghost tiles 44 tall r12, 8 apart, caption 6 below; drop wells while dragging | snapped: tiles at the sidebar top, caption one line |
| Space header | 20 logo tile centred on the favicon column (x 16), name on the tab-title line (x 32): 6 + 20 + 6; ⌄ menu after the name | name and tab titles start on the same x; tile centre = favicon centre |
| Favicon fallback | site initial on a warm tile r 25% of side; new tab shows the mark | snapped (data: URL shows "D") |
| Spaces cards | flat warm surface r20, hairline; glow 160 tall at ≤35%; current raised | both card tops y 12, header glyphs y 28.5 |
| Library hint | "View Library" on glass capsule, 28 tall | layout only (hover) |

## Pass: brand v2 adopted (2026-11-27)

See docs/albor/brand-v2.md. Chrome = space colour 16% / 22% over the window neutral; soft controls
9% / 12% over the surface with a 22% hairline, r14; panel rows 40; main action = space colour muted.

| Element | Plan | Measured |
|---|---|---|
| Create a Space rows | 40 tall, 12 apart, r14 | rows 40, gaps 12–13 (snapped) |
| Create a Space title | one centred line, scales to 75% | one line at sidebar width |
| New tab shortcuts | 44 tiles r14, 56 wide with caption, 10 apart, 18 under the field | layout only (no favorites in test space) |
| Toolbar nav group | soft control r14 in the space colour | snapped (blue on School) |
| Go button | space colour muted, white text | snapped (muted blue) |

## §9 Immersive layout, option 1 "the space is the frame" (owner's pick, 4 Dec 2026)

Sketch: docs/albor/sketches/immersive-character.html (option 1). Sidebar layout.

| Element | Before | After |
|---|---|---|
| Window gap G (`NookDesign.Chrome.pageInset`): card top/right/bottom, sidebar sides | 12 | **6** |
| Toolbar | its own card, r18 | the **top of the page card**: no own corners, full card width |
| Toolbar → bookmarks bar → page | 7 / 7 gaps | **0**: one surface |
| Page card | r20 (`Radius.page`) | **one card** holding toolbar (40) + bookmarks bar (28, when shown) + page; r20 outside, square inside |
| Page top (with bookmarks bar) | 12 + 40 + 7 + 28 + 7 = 94 | 6 + 40 + 28 = **74** |
| Default sidebar width (`SidebarWidth.standard`) | 260 | **224** (three favourite columns: 8 + 3 × 64 + 2 × 8 + 8) |
| Window buttons tray | x 12 | **x 12 kept** (`AlborTray.origin` stays 12, clear of the window's rounded corner); y follows the toolbar centre (6 + 20 − 15 = 11) |
| Frame colour (space without a theme) | space colour 16% / 22% | **28% / 34%**: deeper, so the frame carries the identity |

Measure after building: card edges at 6 from the window, toolbar and page flush, page top 74.

**Built and measured (4 Dec 2026):** card at 6 from the window top, right and bottom; toolbar 40 + bookmarks bar 28, page directly under them; nav well 4 from the card's left and top edges.
**Albor AI button:** 32 high like the nav well and address field, `Surface.control(tint)` at 70% (100% on hover), 4 from the card's top and right edges, radius concentric with the corner (20 − 4 = 16 in the card, 18 − 4 = 14 otherwise).
**Not changed yet:** the frame colour. A plain space's frame is the Settings › Appearance › Glass surface (Transparency and Grain sliders), not `Surface.chrome`.
**One top line (owner, 12 Dec 2026, after Dia and Zen):** with the sidebar open, the window buttons sit 11 from the left and 21 from the top (14 pt lights, centre 28), the toolbar's centre line (6 + 44 / 2). The sidebar button beside them shares it. The sidebar's content starts at 49 (`Spacing.sidebarTop`).
**Edge to edge (owner, 23 Dec 2026):** the same one piece (toolbar, bookmarks bar, page) without corners, shadow or window gap. The toolbar takes the 6 pt above it too, so it is 46 tall (page top 46), with its controls in the middle: centre 23. Everything on that line moves up 3 with them: window buttons, sidebar button, and the Notes and library headers (`AlborLayout.lineLift`). As a card, or under a row of tabs, the line stays at 26. Every page corner follows `AlborLayout.pageIsCard`, never the setting alone.

**Panels edge to edge (owner, 23 Dec 2026, option A):** Notes, the library panel and the AI column lose their box, corners and 6 pt gap. They take the toolbar's colour and its light or dark, with one hairline (1 pt, `Surface.hairline`) towards the page. Their contents keep their places. The sidebar keeps the space's colour. One modifier does it (`AlborSidePanelGround`), and the chat's own box is off in every layout (below).

**Panels as a card (owner, 24 Dec 2026):** all panels open beside the page share one card, with no outline: white at 5.5% in dark and 50% in light over the space's colour, the page card's corners (11) and 6 pt gap. A single panel has it too, so nothing changes under it when a second opens. Between two panels there is one line, `AlborPanelLine`: 1 pt, primary at 16%, 12 short of the card's ends. Each column draws its own part of the card (`AlborSidePanelGround`: `joined`, `line`). With the sidebar on the right the AI panel is on the other side of the page, so there are two cards.

**Room for them:** the page keeps 280 while the window has it; Notes' width counts, so two AI panels stack when it is open and three don't fit. When Notes and AI side by side would leave the page under 180 (a window under about 840, plus the sidebar), Notes stacks over the AI panel in one column (`AlborPanelLayout.stacks`).

**No outlines round cards (owner, 24 Dec 2026: "that shouldn't be a part of Albor"):** the panels' card and split view's pages have none; the pages keep their shadow.

**Sidebar on the right (owner, 23 Dec 2026):** the window buttons stay at the window's top left (18 / 19): on the toolbar, whose first control starts at 90, or in a 44 pt band above the AI column while that is open. The sidebar has its own button (centre 26); the toolbar shows one only while the sidebar is hidden. "Address bar over the page" is gone: the toolbar is always there.

**Dia's spacing (owner, 12 Dec 2026, measured from Dia):** toolbar 40 tall (`TopBarMetrics.height`, was 44), its 32 controls 4 from every edge, radii 20 / 16 / 14; window buttons' top 19, centre 26 on the toolbar's line. Docked sidebar column runs to the window's edge and the page; its content inset is 6 (`Spacing.sidebarInset`, was 8, plus the column's old 6). Favourite tiles 41 tall (was 44), 6 apart (was 8), 6 above the space title (was 12). Tab rows 36 (was 32; Roomier stays 38).

## §10 Toasts (owner, 5 Dec 2026)

Clear Liquid Glass with a soft scrim (style A), top centre of the page, G2 (continuous) rounded
rectangle, not a pill. Code: `Packages/NookUI/Sources/NookUI/Toasts/AlborToastStyle.swift` (look,
motion, metrics) and `App/Albor/AlborToasts.swift` (queue, kinds, row).

| Element | Plan | Measured (Debug, 5 Dec 2026) |
|---|---|---|
| Across the edge between the toolbar and the page, as Chrome (owner, 24 Dec 2026; was 8 below it) | 22 above the page's top (half of 44) | 24 from the window's top; 68 in split view and with tabs on top; 24 edge to edge and in full screen |
| With no toolbar above (a page's own full screen) | 8 below the page's top | not photographed |
| Split view | centred on the pane in use | centred |
| Swipe away (`AlborToastSwipe`) | past 45, or a flick heading past 90; left, right, up | as planned |
| Between stacked toasts (newest on top, at most 3) | 6 | 6 |
| Height, one line | 44 (28 action + 2 × 8) | 44 |
| Height, title + detail | 44 | **46** (13 + 11 pt lines are 30 tall), action inset 9 vertically |
| Leading padding to the 16 pt icon / favicon | 12 | 12 |
| Icon → text | 8 | 8 |
| Action (owner, 6 Dec: light grey container, primary text; primary 7% rest, 12% hover, 16% pressed) | 28 tall, r8, 8 from the trailing edge | 28, 8 trailing |
| Corner | r16; action r8 = 16 − 8 (concentric) | r16 / r8 |
| Max width | 380, text truncates | — |
| Scrim | white 62% (Light), black 60% (Dark) under the words | — |

Contrast, worst cases without the glass (snapshots can't draw it): Light over a black page, title
7.8:1, detail (primary 85%) 6.1:1. Action label (primary on its grey) ~13:1 Light, ~7:1 Dark. Dark over a dark page 13.8:1 / 10.2:1.
Dark over a white page (computed): title 5.7:1, detail 4.7:1. The `bad` colour is only on the
icon: as text on the scrim over a dark page it fell to 1.8:1.
Timing: actions 4 s, notices 2.5 s, hover pauses. Motion: rise 14, blur 6, scale 0.96 → 1 on a
0.32 / 0.86 spring (the Library downloads list's spring); leaving 0.26 / 0.96.

## §11 Tab hover card and field buttons (owner, 5 Dec 2026)

Dia's tab card plus a thumbnail on top: title, host, then Pin · Bookmark · Split view · Ask Albor
AI. Beside the sidebar row (sidebar layout) or under the tab (top tabs). Code:
`App/Albor/AlborTabCard.swift`. Opens after 600 ms of hover, stays while the pointer moves onto it.

| Element | Plan | Measured (Debug, 6 Dec 2026) |
|---|---|---|
| Width | 260 | 258 + hairline |
| Gap from the page card's edge (sidebar layout) | 6 | ~6.5 (was ~1.5, fixed) |
| Top, beside a row | row top − 8, so the thumbnail lines up with the row | ok, clamped 8 from edges |
| Under a top tab | 6 below the tab, centred | not snapped |
| Inset to the thumbnail | 8 | 8 (7.5 + hairline) |
| Thumbnail | 244 × 150, r8 = 16 − 8 (concentric), hairline | 244 × 150, r8 |
| Thumbnail → title | 8 | 8 |
| Title / host from the card edge | 12 (8 + 4) | 11–12 (text side bearing) |
| Title | body, 2 lines; host caption, no `www.` | ok |
| Buttons | 4 × 32 squares, r8, spread across the width | ok |
| Corner | r16 | r16 |

The thumbnail is the tab's last switcher snapshot, taken when the window leaves a tab, so a tab not
seen since launch shows no thumbnail (card falls back to text and buttons).

Address field (TopBarView): the whole grey field is the click target and opens the address panel.
Copy link, Split view and the star fade in on hover (with site controls); pinned extensions stay.
Buttons keep the star's size and spacing (round, hover fill, r = size / 2 − 2).

Pinned extensions (owner, 6 Dec 2026) sit outside the field, 8 to its right, like the other tools
on the bar; site controls stays the field's fourth hover button. Notes starts 16 after them
(8 more than the bar's spacing), so Notes and Albor AI read as the bar's own tools.

Tooltips (owner, 24 Dec 2026: the AI panel's, everywhere; `YabKeyTip` in `vendor/YabAIPanel/Adapters`):
dark Liquid Glass in light and dark, 12 medium, 10 side padding, the shortcut on key plates. 28 tall
with keys; 8 under the control, centred, above it when there's no room below; under the pointer for
anything over 140 × 60 (rows, cards). 0.8 s first time (owner: 0.5 felt quick), at once for 0.8 s
after one. Plain `.help` is routed there too (`AlborHelp.swift` in the app and in NookUI).

## §12 Toolbar panels: site menu and ⌘D card (owner, 6 Dec 2026)

One container for both (`App/Albor/AlborPanelSurface.swift`): regular Liquid Glass, r16, 300
wide, the 18 × 8 notch part of the same outline, 10 below the button, centred on it and clamped
10 from the window edges; grows from the notch on the 0.3 / 0.86 spring. Reduce Transparency: the
solid raised surface.

The ⌘D card takes the site menu's look: 12 padding and 12 between sections, section titles
(Name, Folder) in the title font with 6 to their tile, 32 pt tiles r12 (`Surface.fill`, darker on
hover), a hairline over the footer, Remove (soft tile) and Done (space colour) as 32 pt r12
buttons, 6 apart. It is now an in-window panel like the site menu, not a system popover.
