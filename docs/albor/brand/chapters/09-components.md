---
title: Components
kicker: Chapter 9
lede: Every recurring part of Albor in every state, with its numbers and the file it lives in.
summary: Tabs, favourites, buttons, toolbar, overlays, the edge chip, the extension popup and paper widgets, state by state.
---

## Tabs

<!--viz:comp-tabs-->

| State | Recipe |
|---|---|
| Rest | clear |
| Hover | `fill` (4.5%) |
| Selected | `selection` (white 72% light, 14% dark), or interactive Liquid Glass when the Liquid Glass tab is on |
| Pressed | scale 0.985 |
| Dragged | scale 1.025 at 96%, shadow black 20% radius 8 y 3 |
| Asleep | the icon at 55%; the title unchanged (owner, 19 Dec 2026) |
| Title | every title 13 regular; dark: white 80%, light: the space ink; the selected tab differs only by its fill (owner, 19 Dec 2026, Zen's way) |
| Renaming | the field blurs in on the spring |

Code: `nookTabSurface`, `AlborTabSurface`, `Tab`.

## Favourites

<!--viz:comp-favs-->

<!--viz:shot:sidebar-top|Albor Debug, 19 Dec 2026: three favourite tiles 41 tall, 6 apart; the selected tab below is a filled row.-->

The selected tile is white 80% (light) or 30% (dark, with a faint 0.8 pt lift at 5% black; owner, 19 Dec 2026, was 45%), halved in an inactive window. With the Liquid Glass tab on, the selected tile is glass instead. Only the open tile carries its site's colour: the page's own icon, blurred, as a glow behind it and as a 2 pt edge. The others are plain grey, as in Dia (owner, 4 Dec 2026). Code: `Surface.favorite*`, `PinnedTabView`.

## Buttons and controls

<!--viz:comp-buttons-->

| Component | Spec | Code |
|---|---|---|
| Main action | 36 tall, r14, 16 side padding, 13 semibold; `action` with `onAction`; pressed 85% at 0.98; disabled 45% | `AlborPrimaryButtonStyle` |
| Secondary | the same size, the button fill, `AlborButtonFill` (primary at 14% in dark, 9% in light), 13 medium; hover `fill`, pressed `fillPressed`. No button wears an outline: where a faint fill would not read, use a stronger one. On a page Albor draws, such as the error pages, it is frosted glass instead (owner, 24 Dec 2026) | `AlborSecondaryButtonStyle` |
| Soft control | `control` fill + `controlEdge` hairline, in the given shape | `nookControlSurface`, `AlborControlSurface` |
| Switch | the action colour; knob 18 with a black 18% shadow, radius 1, y 0.5 | `NookSwitch` |
| Well | see [Glass & materials](glass.html) | `AlborWell` |

## Toolbar

<!--viz:comp-toolbar-->

<!--viz:shot:toolbar|In the app on a new tab: reload only (no back or forward yet), the address as text at rest, the bookmarks bar under it. Left part shown.-->

| Part | Spec | Code |
|---|---|---|
| Bar | the top 40 of the page card; its 32 controls r12, the tabs' shape, 4 from every edge and 4 apart | `TopBarMetrics` |
| Window buttons | the traffic lights; in a well only when they sit on the toolbar | `AlborWindowButtonTray` |
| Back, forward, reload | plain buttons, no well; the soft fill shows under the pointer; back and forward appear only when usable | `TopBarView`, `AlborTabHistory` |
| Address | text on the bar at rest (the site alone, the path under the pointer), a field when focused | `URLBarView` |
| Lock | a 14 pt icon in the address, 24 to click, with the soft fill under the pointer. On an unencrypted page, a triangle and "Not secure" in `caution` beside the address; it opens the site panel | `AlborSiteLockButton` |
| Update chip | frosted glass (owner, 24 Dec 2026); its Restart and Update button is the space colour with moving light bands | `SidebarUpdateNotification`, `AlborUpdateChip` |
| Notes, AI | filled icon on frosted glass while their panel is open (owner, 24 Dec 2026) | `TopBarView` |
| Extensions | the edge chip at the page's right edge | `AlborEdgeChip` |

## Notes

Notes is the AI panel's sibling: the same head, buttons, widths and cards, on one card that all open panels share, with no outline and a line between two (owner, 24 Dec 2026).

| Part | Spec | Code |
|---|---|---|
| Head | 60 tall, 6 from the top; title 16 semibold, the scope under it at 12; Aa, microphone, clock and ⋯ on one glass, close on its own | `AlborNotesPanel` |
| Text | body 14, heading 16, title 20, 16 from the sides; the size goes from 70 to 250% | `AlborNotesEditor` |
| Aa panel | a toolbar panel, 264 wide: kind of line, bold and the rest, lists and quote, text size | `AlborNoteFormatPanel` |
| Your notes | two cards to a row, 10 apart; folders first, then pinned, then newest | `AlborNotesList` |
| Width line | the sidebar's own line, shown under the pointer on the panel card's own edge, not the page's (owner, 24 Dec 2026) | `AlborWidthLine` |

- **A note is open where it belongs.** One kept for a tab, a site or a space closes when you leave it and is there when you come back.
- **Typing is enough:** "- ", "1. ", "[] ", "# " and "> " become a list, a tick box, a title or a quote.

## Floating surfaces

<!--viz:comp-overlays-->

| Component | Spec | Code |
|---|---|---|
| Toast | top centre, 8 below the page's top; 44 tall, r16, 12 leading, a 16 pt icon 8 from the text, action 28 tall r8; at most 3, newest on top, 6 apart; 4 s with an action, 2.5 s without; hover pauses | `AlborToasts`, `AlborToastStyle` |
| Tooltip | 28 tall with keys, 10 side padding, the shortcut on key plates, 8 under the control (under the pointer for rows and cards); dark Liquid Glass; 0.8 s delay, warm for 0.8 s | `AlborHelp`, `YabKeyTip` |
| Toolbar panel | regular Liquid Glass, r16, 300 wide, the Mac's own popover arrow (32 × 10.65, its tip 2 below the button), 13 below the button, 10 from the window's edges. A button too close to the edge for the arrow to clear the rounded corner gets a panel without one, 8 below it, as a menu (owner, 25 Dec 2026) | `AlborPanelSurface` |
| Tab card | regular Liquid Glass; keeps an auto-open sidebar out while it is up; 260 wide, r16, an 8 inset to a 244 × 150 thumbnail (r8), a two-line title, the host, four 32 buttons (r8). Split view opens the split's Add list under its button, to pick the tab this one goes beside; the card stays while the list is open (owner, 24 Dec 2026) | `AlborTabCard`, `AlborTabList` |
| Split pill and panel | The pill holds the split's icon, name and its pages' logos, which move apart under the pointer, never tilted: the pill widens for them and the title, 264 at most, holds still. Logos lie bare, 5 over one another at rest, each cut clear of the next by 1.5. The panel follows the Add list: a plain search field, a hairline from side to side, rows clear until pointed at, page pictures with a soft shadow and no line (owner, 24 Dec 2026). A click opens its panel: rename, colour, icon, add, a search, and a row for each page. The colours unfold in the panel's first line, each dot in its own place, and a click anywhere else folds them. The space picker's own Transparency slider floats under them and sets the strength. A minimised pane opens with a click, or is dragged in where the open panes part for it; an open one is picked up by its dots and dropped in another place or in the row. Over the row it shrinks to a thumbnail's size. A page in the list that is not on screen shows as a preview first, and joins from there. Add finds this space's tabs, and on a search bookmarks and history (never history in a private window) | `AlborSplitPanel`, `AlborTransparencySlider`, `AlborTabList` |
| Edge chip | regular Liquid Glass, r16, 6 padding; 28 buttons, the top one r10 (16 − 6); holds the extensions, Notes and AI. Both stay while their panel is open; a second click closes it (owner, 21 Dec 2026) | `AlborEdgeChip` |
| Extension popup | its own panel: the extension's page edge to edge, r20, a 0.5 hairline (white or black 12%), the popup shadow; 8 from the button, inside the window | `AlborExtensionPanel` |
| Command palette | r24, floating elevation | `CommandPalette` |
| Bookmark card (⌘D) | a toolbar panel. One title; the fields' names beside them in the quieter ink, on one column of 44; no line over the buttons (owner, 25 Dec 2026) | `AlborBookmarkCard` |
| Translate button and card | The button is last in the address field: 28 tall, r10, icon 14. It says "Translate" for 4 s the first time on a site, then only its icon stays; on a translated page it is frosted and names the language. The card is a toolbar panel: the detected language as plain text, the one to translate into as a menu. It closes itself 2 s after the page is done, unless the pointer is on it. No card opens for a page translated by itself (owner, 25 Dec 2026) | `AlborTranslateButton` |
| Floating sidebar | r11, `glassEdge` hairline, floating elevation; frosts the page when the space's chrome is glass | `SidebarHoverOverlayView` |

The AI panel, its bubbles and its approval cards are in [AI & the orb](ai.html).

### The site panel

It opens from the lock: the toolbar panel's glass, with the arrow at the lock, on two pages.

| Page | What it holds |
|---|---|
| First | The connection, camera and microphone, block ads and trackers, clear cookies and site data |
| All settings for this site | Videos that start by themselves, video in the sidebar, fingerprinting protection, zoom, location and notifications, saved copies, reset |

- **Describe the connection, never the site.** "Connection is encrypted", never "This site is safe": a fake shop can have a lock too.
- **Say what to do when it matters:** "Don't enter passwords or card details here".
- **The site controls menu holds only tools:** share, Boost, capture, sound, extensions and Developer Mode.

## Settings

Settings is a page in a tab, finished to the level of the Mac's own System Settings. Search and ten sections sit in a glass list on the left; the settings stand in cards beside it and use the width of the window (owner, 23 Dec 2026).

| Part | Value |
|---|---|
| Page and cards | Plain grey in every space (`#F2F2F2`, dark `#1C1C1C`), the cards a step lighter (white, dark `#2B2B2B`). The space's colour is only in the list's glass and the switches (owner, 22 Dec 2026) |
| List | 216 wide, flush with the page's left, top and bottom in every window layout, one hairline on its right, and one on its left where it meets the sidebar edge to edge (owner, 23 Dec 2026); 10 inside at the sides, 18 at the top, level with the first card: search 34, rows 34 with radius 12, 2 apart. It is the window's own glass, a little darker in dark (black 18%) and a little lighter in light (white 40%) than the sidebar; the grey page starts beside it |
| Columns | Two from 1060 of room, 20 apart, 1300 at most in all. Groups read down the first and then the second, split where the two come out most even. Below that one, 760 at most. 28 margins |
| Header | Each section opens with a card that says something true: the version, how many spaces, whether blocking is on |
| Controls | Buttons, pop-ups and the chosen segment are Liquid Glass; cards and rows never are |
| Row | 44 at least, 14 from the card's edge, 9 above and below, a hairline between rows |
| Groups | 28 apart, the heading 8 above its card |
| Narrow page | Under 760 wide the list becomes a row of icons along the top, with the open one's name |

- **A name says what the setting does**, in words a Safari user knows. Add a second line only when the name isn't enough.
- **Rows stay plain.** The header card carries the character. No icons, no colours. Pictures only where a look is being chosen.
- **Albor shows itself twice:** the still orb over the AI section, and the gold mark at the foot of General.
- **Search shows the settings themselves**, working, under where they live. The old names still find them.
- **A long list gets its own page** behind a button, with the way back at the top.

## The space picker

Yab's way of picking a colour, made Albor's own (owner, 22 Dec 2026). 276 wide, 12 of padding, 12 between groups, 8 round the field. From the top:

| Part | What it does |
|---|---|
| Containers | Light or dark with your Mac, always light, always dark; − and + for fewer or more colours, five at most (owner, 22 Dec 2026), each with its own dot (the main one 36, the others 24): + adds one a step round the wheel from the last, − takes the last away; ⋯ for Glass and Reset. 28 tall, r8: 24 buttons (r6) with 2 round them, primary 6%, the chosen one 14%. No symbol stands loose, and none over the field |
| Direction | A 28 disc showing the gradient, with an 8 knob where it ends: drag it round. It catches within 6° of the straight and diagonal ways. The knob is dark on a pale colour, white on a deep one; faded with one colour, which has no direction |
| Field | 172 tall, r12. An even grid of dots, one every 10, each in the colour it stands for, swelling near the handle (a sunflower layout was tried; the owner liked it less). Drag the handle (36, a white ring) for a colour of your own; the second colour's is 24 |
| Colour row | The 21 colourways, a family to a page. 28 dots, 12 apart, or 6 in Rich, which has six; the arrows in containers |
| Shades | Five shades of the colour, 24 high, 8 apart. The chosen one is ringed and named |
| Transparency | A wave that flattens past the pill |
| Texture | The track (24 tall, r6) is the space's colour wearing the texture, bare on the left and at its strongest on the right. ‹ Linen › beside the name steps through the ten; in twentieths |

Every group has its name on the left and its value on the right. A double click puts a slider back. The mouse is taken natively (`AlborPadInput`), so a drag never moves the window. First-run setup shows the same parts in two columns. Code: `AlborSpacePicker`, `AlborLookSlider`.

## Widgets

<!--viz:comp-widgets-->

| Kind | Spec | Code |
|---|---|---|
| Paper widgets (the new tab) | no card; type and line art in the page's ink; the space colour only for what is live; time and temperature 46 Light, timers 28 Regular; ring 40 with a 3 pt line; meeting bar 3 × 30 | `AlborPaperWidgets` |
| Card widgets (Customize) | small 164, wide 344; corners 20 / 14 / 8; Liquid Glass, the Albor surface or none | `AlborWidgets` |
| Floating focus timer | 248 × 72, 16 from the screen's corner, glass | `AlborFocusFloat` |
| Weather | the approved set (see [Type & icons](type-icons.html#weather)) | `AlborWeatherIcon` |
