# New tab widgets: research and plan (draft, 6 Dec 2026)

The owner wants widgets on the blank new tab page (weather, time and other useful things).
Nothing is built yet; the open questions at the end need the owner's answers first.

## What the page has today (`App/Albor/AlborNewTabPage.swift`)

Dawn mark, greeting with name, clock (a big time over the greeting), search field, shortcut tiles
(the space's favourites), a sticky note, the faint watermark, and a background (paper, colour,
photo, plain). All switched on and off in the Customize popover (bottom-right chip).

## What others offer

- **Vivaldi Dashboard** (closest to this request): date and time, sticky notes, speed dial,
  calendar agenda, latest emails, bookmarks, tasks, tip of the day, feeds, top sites, privacy
  stats, a webpage widget, and since 7.1 weather (24 hours + 7 days). Some widgets resize.
- **Edge**: three presets (Focused, Inspirational, Informational), quick links, weather, news feed.
- **Start-page extensions** (Bonjourr, Tabliss, Momentum, start.me): clock, weather, greeting,
  quote, to-do, focus timer, search; start.me lists thousands of widgets; Torii drags and resizes
  on a grid. The minimal ones (Bonjourr) are the closest to Albor's "immersion first" brand.

## Candidates for Albor

Ranked by usefulness against what it costs the page (brand: anything new must stay faint and
earn its place).

| Widget | What it shows | Data | Privacy / permission |
|---|---|---|---|
| Weather | Now + today's high/low, tap for the week | Open-Meteo (no key) | City typed in, or Location permission |
| Clock & date | Exists; add date and world clocks | Local | None |
| Calendar agenda | Next 3 events today | EventKit (Calendar app) | Calendar permission |
| Reminders / to-do | Due today, tick to complete | EventKit (Reminders app) | Reminders permission |
| Continue reading | Recently closed tabs, tabs from other spaces | Albor's own | None |
| Notes | Exists (sticky note); could show recent Albor Notes | Albor's own | None |
| Focus timer | 25-minute timer with a ring | Local | None |
| Countdown | Days to a date you set | Local | None |
| Recent downloads | Last 3 files, drag out | Albor's own | None |
| Quote / tip of the day | One line | Bundled list | None |
| News / feeds (RSS) | Headlines from feeds you add | The feeds | Network to those sites |

Left out for now: email (no mail client in Albor), stocks and crypto (financial data and live
feeds), a webpage widget (heavy, breaks the calm).

## Data notes

- **Open-Meteo**: no key; the free API is for non-commercial use (10,000 calls a day). Albor is
  free and GPL, which fits; if Albor ever charges or shows ads it needs their commercial plan.
- **Apple WeatherKit** needs a paid Apple Developer membership and the Apple Weather mark with a
  legal link. Albor is signed with its own certificate, so it isn't available today.
- Calendar and Reminders read through EventKit on the Mac, nothing leaves it; each asks once.
- Weather by Location asks for Location permission; a typed city avoids that.

## Decided (owner, 6 Dec 2026)

- **First widgets:** weather, today (calendar + reminders), continue reading, focus timer
  (pomodoro), countdown.
- **Layout:** offer every preset layout as a choice in Customize, plus a free grid to arrange.
  Sketch: `docs/albor/sketches/widgets.html` (A row, B side columns, C corners, D free grid).
- **Weather location:** a typed city; "Use my location" optional, asking once.
  Built 24 Dec 2026 (`AlborLocation.swift`): a switch under the city; the position is rounded to about 1 km.
- **Look:** to be nailed over several rounds so the widgets belong to the brand; the sketch's
  cards are a first pass only.

## Round 2 (owner, 6 Dec 2026)

- Offer both layouts and a card / no-card style in Customize.
- Cards need more illustration (weather as an animated scene), with a polished, precise feel.
- The round-1 timer ring is out; the clock gets several styles, some bold and some low-key.
- Sketch: `docs/albor/sketches/widgets-2.html`: one card anatomy (280 × 180, r20, 92 pt band inset
  6 at r14), six weather scenes, illustrated bands for the other four, the no-card style, a
  Customize mock that switches layout and style, six clock styles and four timer styles.

## Round 3 (owner, 6 Dec 2026)

- The look comes from the owner's references (soft glowing weather icons, nested concentric panels,
  tick dials, rain as water in day capsules, a digital pill on the clock), with more Liquid Glass.
- Sketch: `docs/albor/sketches/widgets-3.html`: weather wide, large and gauge; clock dial, digital and
  pill; today (week strip and rows); continue reading; focus dial and pill; countdown. Radii 28 → 20 → 14,
  one accent (the space colour), shown over colour, photo and paper backgrounds.
- In the app, the glass is the system's Liquid Glass (`glassEffect`), not the sketch's CSS stand-in.

## Round 4 (owner, 6 Dec 2026)

- Polish the round-3 look; icons must be our own (not SF Symbols, not Meteocons).
- Sketch: `docs/albor/sketches/widgets-4.html`. System:
  - Sizes small 164 × 164, medium 344 × 164, large 344 × 344, 16 between widgets (2 small + 16 = 1 medium).
  - 4 pt grid. Widget padding 16; panels inset 8, padding 12; rows inset 6. Gaps 4 / 8 / 12 / 16 only.
  - Corners concentric: 28 → 20 → 14; capsules fully round.
  - Type: caption 11/600 caps, secondary 12/500, body 13/600, title 15/600; light tabular numerals 34 / 44 / 56; the clock pill in SF Mono.
  - Icon set (sun, partly, cloud, rain, storm, snow, fog, moon, night cloud): one light from the top left, soft core and glow, frosted cloud with a soft shadow, small idle motion; still under Reduce Motion.
- A Guides toggle shows the grid, padding and panel insets.

## Round 5 (owner, 6 Dec 2026)

- Round 4 rejected: the icons, the water, and spacing and type that didn't feel like Albor.
- Choices sheet: `docs/albor/sketches/widgets-5-options.html`. Owner's picks:
  - **Icons:** C, solid. Lucide shapes filled solid with one light from the top left. Clouds take the space colour.
  - **Rain:** keep the water, refined. It is a still pool with a faint gradient and a 1 pt surface line that drifts slowly, shown from 20% up; hovering a day shows the number.
  - **Card:** Liquid Glass by default, with the Albor surface (the new tab note's control surface) as the other card style, plus no card.
- Sketch: `docs/albor/sketches/widgets-5.html`. It uses Albor's tokens, nothing new:
  - **Type:** NookDesign type: 11 semibold sentence-case headers with a 14 Lucide icon, like the new tab note; 12 secondary; 13 body and label; 15 title. Numbers in SF Pro Rounded Light, like the new tab clock: 40 small, 44 and 56 larger.
  - **Corners:** 20 for the widget, 14 for an inner panel (20 − 6), 8 for a nested chip (14 − 6).
  - **Spacing:** 16 padding, panels inset 6, two-line rows 44 tall.
  - **Accent:** the space colour, with the main action muted as in brand v2. Gold is not used.
- Skills used for this round:
  - Installed: premium-ui-ux.
  - Read online, not installed: tryopendata svg-design (icon grid and stroke rules), rshankras liquid-glass and typography (glass guidance; SF Rounded for widgets), apple-hig-expert (contrast).

## Round 6 (owner, 6 Dec 2026): weather first

- Round 5's icons were rejected. New icons were built step by step:
  - Reference board: `docs/albor/sketches/icon-references.html`. Owner picked Dribbble A, B and C.
  - One icon, `icon-step3.html`: sun lighting B, a flat diagonal gradient #EC7446 → #F4B04B.
  - Full set, `icon-set.html`: nine icons. Snow uses snowflakes. Cloudy night is option C, the clear-night crescent raised above the cloud.
- Owner's picks for the widgets:
  - **Reach:** "icons and just style". No frosted cards; the cards stay Liquid Glass.
  - **Accent:** the icon palette. Water and rain are the icon blue (#2F84E6 / #7CC4FA). Temperature scales run from blue to the sun's coral (#EC7446). This departs from brand v2's "space colour tints things" for the widgets; note it there when the widgets ship.
  - **Scope:** weather widgets first, then the rest.
- Sketch: `docs/albor/sketches/widgets-6.html`. Round 5's cards, type, spacing and corners, unchanged, with the new icons and the icon palette.
  - Fix: round 5's grid placement dropped each widget's own style, so the small widgets lost `justify-content: space-between`.

## Round 7 (owner, 6 Dec 2026): every widget

- Owner: weather approved ("next"); leave the water as it is, even where it crosses the day name.
- Header icons stay Lucide lines. Colours split: blue #2F84E6 (dark #4C9BEF) for calendar and clock (today, event dots and tags, the second hand, lit hour ticks); coral → gold for time running out (focus ring, countdown dots, play/pause).
- Small weather widgets: the icon is 64 (was 32), tucked 6 into the top-right corner (owner: "the icons can be much bigger").
- Sketch: `docs/albor/sketches/widgets-7.html`, round 5's board layout with round 6's weather.

- Clock and focus options: `docs/albor/sketches/widgets-clock-focus.html`. The square clock loses its digital corner; a new square digital clock; the focus timer redone. Owner: offer them all as styles in Customize:
  - **Square clock:** A (no numbers, ticks only) and C (all twelve numerals). B (12 · 3 · 6 · 9) dropped.
  - **Square digital clock:** A (stacked, blue minutes, date), B (one line plus a seconds ruler), C (poster: bold hours, light minutes).
  - **Focus timer:** A (full draining ring), B (big number and bar, sessions as dots), C (sunset: the icon sun sets as the session runs out).
  - In widgets-7.html the square digital clock takes the old small digital clock's place (row 4). Defaults: A for all three (owner).

## While browsing (owner, 6 Dec 2026)

- Ask: make the widgets useful in the actual experience, e.g. see the pomodoro timer while on other tabs.
- Owner's answers:
  - Focus: "a small icon that shows the timer and when you click on it you can have more control plus a picture in picture button".
  - Session end: chip pulse + sound, macOS notification, auto-start the next, quiet sites, plus a full-screen edge glow ("refine the idea").
  - Other widgets reach out too (up next, continue reading, countdown, weather), all customizable.
- Sketch: `docs/albor/sketches/widgets-reach.html`:
  1. Toolbar timer: 28-tall icon before the library button; 18 ring (coral → gold) plus the time. States: running, paused, break (blue), ended (glows until clicked).
  2. Popover (288, r20): big ring, reset / pause / skip, auto-start and quiet-sites switches, Float (picture in picture) and Stop.
  3. Picture in picture: 248 × 72 Liquid Glass panel above all apps and desktops; snaps to corners; blue during breaks.
  4. Edge glow: coral (focus done) or blue (break over) from all screen edges, two 1.6 s breaths then a fade; click-through; Screen / Window / Off; never while sharing the screen; one slow fade under Reduce Motion. Comes with a chime and a notification.
  5. Quiet sites: a calm "You're focusing" page with Back and Open anyway.
  6. Other chips, one at a time beside the timer (meeting > rain > countdown): Up next with Join, Rain in 20 min, Holiday today; Continue reading first in Smart Search.
  7. Customize gets a "While browsing" section, everything on by default.
- Native pass (owner: "make them feel more native", with the site popover as the reference): copied the app's own grammar instead of inventing one.
  - Focus popover = `ExtensionLibraryView` (300 wide, padding 12, four 44 tiles at r12, a Settings list of `SiteSettingRow`s with 32 round wells and On / Off text, a hairline, a footer pill and a "…" circle). No coral switches.
  - Customize = `AlborNewTabCustomize` (300, padding 16, 11 semibold labels, label left and a small system switch right, segmented picker): a "While browsing" group under "Show".
  - Toolbar timer is plain like "Albor AI" (no box). Picture in picture uses white system-style glyphs. Quiet page buttons are Albor's main action (space colour, muted) and a secondary.

## Built (6 Dec 2026, Debug, not committed)

- Focus timer end to end: `AlborFocus.swift`, `AlborFocusViews.swift` (toolbar timer, popover), `AlborFocusPanels.swift` (picture in picture, edge glow), quiet sites through `NookWeb/AlborFocusGate.swift`.
- Widgets: `AlborWidgets.swift` (weather small / medium / large, clock A / C, digital A / B / C, focus A / B / C, countdown, today and up next, continue reading), data in `AlborWidgetData.swift` (Open-Meteo, EventKit, history), icons in `AlborWeatherIcon.swift` (the SVG set ported to a Canvas), header glyphs in `NookUI/AlborLucideGlyph.swift`.
- Layouts: below the search (rows, centred) and at the sides (two columns, the field narrows to keep 32 clear). Corners and the free grid are not built.
- Cards: Glass / Albor / No card. Defaults: weather (medium), clock A and focus A on; the rest off.
- Customize: a Widgets group (switch per widget, its size or style, city, countdown) and a While browsing group.
- Toolbar glances (`AlborGlanceChip.swift`): meeting > rain > countdown day, beside the timer.
- Not built: continue reading in Smart Search (its files carry another session's uncommitted edits); the icons' idle motion.

## Open questions for the owner (original list)

1. Which widgets in the first version.
2. Layout: a row of small cards under the shortcuts; or a free grid you arrange; or two quiet
   columns either side of the search.
3. Weather location: a typed city, Location permission, or both.
4. Look: faint glass cards like the toolbar panels, or plain text on the background (Bonjourr).
5. Editing: toggles in the Customize popover, or an edit mode where widgets wiggle and you add,
   remove and drag them.

Then: a sketch of the chosen layout (docs/albor/sketches), spacing in spacing-plan.md, build.

## Changes (6 Dec 2026, owner)

- **Your own layout** (`AlborWidgetGrid.swift`): drag a widget anywhere; it snaps to a grid of 164 cells, 16 apart, centred, 48 from the sides, 24 from the top, 72 from the bottom; the others move aside, and nothing covers the mark, greeting, field or shortcuts (16 clear). Places are kept as column-from-centre and row (`albor.widgets.places`). Dragging from Below or Sides switches to Your own. Place in Customize: Below, Sides, Your own (Place and Card now each have their own row).
- **Softer glass**: widget cards use the clear glass variant (`.ultraThinMaterial` before macOS 26).
- **Accent**: widgets' accents and the focus timer use the space colour.

## Layouts (6 Dec 2026, later)

The new tab now has three layouts, chosen in Customize › Widgets › Layout (sketch: `sketches/newtab-layout.html`):

- **Quiet** (default): the mark and field alone in the middle; the time top left; widgets in the other corners.
- **Columns**: greeting, field and favourites on the left; widgets in a column on the right. Pages under 860 wide fall back to Quiet.
- **Lock screen**: date and time large at the top, the field under it, then every widget in one row (two when it doesn't fit), with the week's weather shown in full.

Favourites sit in a small bottom dock in Quiet and Lock screen. Widgets are drawn on the page (round 1's look, `AlborPaperWidgets.swift`), with no cards. Dragging a widget onto another swaps them (`albor.widgets.order`). Removed: the free grid (`AlborWidgetGrid.swift`), Below/Sides, the Card choice, the Clock and Digital widgets from the gallery, the look dots, and "At the top" (the time now has its own place in each layout).
