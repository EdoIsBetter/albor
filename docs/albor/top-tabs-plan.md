# Tabs on top: the redo

Planned with the owner, 22 Dec 2026. Parts 1 to 4 are built and approved; part 5 is built and waits for approval. "Owner" marks a decision made by the owner; "default" marks a detail filled in for the plan, open to change.

## Why

Today's top layout (`App/Albor/AlborTopTabs.swift`) is a separate copy of the toolbar and tabs. Improvements to the side layout never reached it. The redo shares the side layout's toolbar and tab styles so the two can't drift apart.

## Principles

1. **Same tabs, turned sideways.** Same shape, fill, glass, menus and gestures as the side layout.
2. **Always clear which tab is open**, also with only two tabs. Safari 15 and Firefox (2021) were criticised for this.
3. **Tabs stay where you put them.** Nothing reorders by itself; pins stay at the left.
4. **Closing several in a row is easy.** Widths hold until the pointer leaves the row (Chrome).
5. **Easy to hit, easy to drag.** Mute and close are separate targets of at least 24 pt; some empty space always remains for moving the window.

No measured study comparing shrink, scroll and list was found; the full-row choice is judgement.

## The design

| Part | Decision | By |
|---|---|---|
| Shape | Two rows: tabs on the window backdrop, then the same toolbar and page card as the side layout | Owner |
| Features | Everything the side layout's tabs do | Owner |
| Open tab | Floating, the side layout's tab surface, Liquid Glass included | Owner |
| Full row | Tabs shrink to about 76 pt, then the row scrolls; the open tab stays in view; a small button lists every tab, with search | Owner |
| Spaces | The current space's icon after the window buttons: click for the list, then Edit Space (Settings) and New Space (the sidebar's own form, in a panel). Swipe sideways anywhere in the row to change space: the window's colour follows the fingers and the tabs melt when they let go; half way or a flick changes it. Tabs that don't all fit take the swipe and scroll instead; the icon always changes space. The Agent space is listed only while it holds tabs | Owner, 22 Dec (swipe, menu); default (Agent) |
| Empty part of the row | Right-click: New Tab, New Folder, New Live Folder, Clear Tabs | Owner, 22 Dec |
| Folders | The icon and name, as wide as the name. Open, a faint tray in the folder's colour runs behind it and its tabs, with 12 pt after it. If the open tab is in a closed folder, it stays visible beside it. Pinned folders come first among the open tabs. A tab dropped on the folder's middle third goes in (it opens, with the tab first); nearer its edges, beside it. Folders can be dragged, with their tabs, but not onto the favourites; no loose tab fits between two pinned folders | Owner, 22 Dec |
| Split tabs | One tab with two halves, two tabs wide, so splitting neighbours moves nothing. Dragging either half moves the pair; over the favourites, only that half goes | Owner, 22 Dec (width); default (dragging) |
| Favourites | One group at the left, called Favorites, with plain icons (the open one carries its site's colour, as in the sidebar) and a wider gap before the open tabs; it doesn't scroll with the tabs. Tabs pinned in the sidebar show in it too; the menus here only add to and remove from Favorites. The sidebar keeps both groups, unchanged | Owner, 22 Dec ("only favourites no pinned"; "leave the sidebar alone") |
| Downloads, music, update | In the toolbar, beside the menu button | Owner |
| ⌘S | Hides the row and the page moves up; the top edge brings it back as a floating card, frosted or glass like the sidebar. The window buttons go and come with it. The pointer has to rest there 0.1 s, from 10 pt below the window's top edge up through the menu bar when that is right above. The card's frosted glass shows the desktop, with a thinner veil than the row's (0.35, not 0.6). The card is 46 tall, 6 from the window's edges, over the toolbar, whose controls fade meanwhile; it stays while a tab is dragged or one of its panels is open | Owner; default (card details) |
| Open tab, click | One click does nothing; double-click renames | Owner |
| Settings | "Shorter tab bar" and "Address width" are removed; "Roomier tabs" sets the height | Owner |
| Tab list | Button at the right end, only when the tabs no longer fit. A searchable list of this space's tabs; search also finds other spaces' tabs, with the space's name. Resting on a row shows the page's picture beside it. The search sits straight on the panel with a hairline under it, as in Smart Search; the picked row has the tabs' highlight | Owner, 22 Dec |
| Dragging | The tab lifts and follows the pointer; the others make room live. Over the favourites it becomes an icon, and dropped there a favourite; a sidebar pin dragged there does too, except right after another pin, where it stays (or becomes) a pin so it lands where it was dropped. With no favourites, pull a tab past the row's start. Near the edge of a full row, the row scrolls. On the page it splits, as from the sidebar | Owner, 22 Dec ("make room as you drag"; "it becomes a favourite") |
| New Tab | The + sits right after the last tab, and stays in view when the row scrolls | Default |
| Many favourites | At most 40% of the row, then they scroll among themselves | Default |
| Music | Moving bars in the toolbar while another tab plays; a click opens the sidebar's What's playing card | Owner, 22 Dec |
| Docked video | No sidebar to dock in, so a video left playing goes to macOS's own floating window | Default |
| Sidebar settings | Hidden from Settings and its search with tabs on top, values kept. The AI panel is then always on the right | Owner, 22 Dec |
| Downloads, music, update | Shown only while there is something to show | Default |
| Private windows | No favourites and no space switcher, as in the sidebar | Default |
| Address field (both layouts) | The tabs' shape: 32 tall, r12, 4 pt gaps, full width; buttons inside r10. Its fill shows only under the pointer | Owner, 22 Dec |
| Switching space | "Melt": tabs reshape into the new space's tabs, spring 0.32 without bounce; old names out in 0.07 s before new ones come in; Reduce Motion fades | Owner picked it from three, 22 Dec 2026 (replaces the slide) |

## Geometry (pt, default)

| Element | Value | Reason |
|---|---|---|
| Tab | 36 tall (Roomier 38), r12 | `Tab.height`, `Tab.radius` |
| Row top | 8 | Centres the tab on the window buttons (19 + 7 = 26) |
| Row to card | 6 | The window gap |
| Card top | 50 | 8 + 36 + 6. The side layout's is 6, so pages lose 44 |
| Between tabs | 2 | As in the sidebar |
| Before open tabs | 12 | Sets favourites apart without a line |
| Tab width | 76 to 200 | About Firefox's floor; today's maximum |
| Favourite | 36 × 36, icon 16 | Square of the tab height |
| Close, mute | 20 glyph button in a 24 target | WCAG 2.5.8 |
| Kept empty at the right | 40 | Moving the window |

## Accessibility (default)

Tabs announce as tabs with name and position; left and right arrows move between them; favourites carry their names. Anything done by dragging can also be done from the menu. Reduce Motion replaces slides with fades.

## Build order (owner: five parts, each tried in Albor Debug and shown before the next)

1. **The row.** Two rows, tab look, shared toolbar (`TopBarView(inCard: true)`), selection, close, middle-click, mute, menus, double-click rename, window dragging. Remove the two settings.
2. **Full row.** Shrinking and scrolling, widths held while closing (Yab's `heldWidths`), the tab list, favourites. Yab's `StripWidths` is about folders, so it waits for part 4.
3. **Dragging.** A sideways case in `NookDragSessionManager`: reorder, pin and unpin, favourites, several tabs at once, drop on the page to split.
4. **Folders and split tabs.**
5. **Spaces, hiding and the rest of the window.** Space switcher and swipe, ⌘S, and what still expects a sidebar: Library width, toasts, the download animation, docked video, private windows, sidebar on the right.

## Later (owner, 22 Dec 2026)

- The lock in the address field becomes a button that opens the site's permissions and settings, as in most browsers. `SiteSettingsButton` and `SiteSettingsPopover` (Nook/Components/Sidebar/SiteSettingsButton.swift) already hold a per-site panel to start from.

Motion, glass and trackpad swipes can't be confirmed from captures: the owner judges those live.

## Sources

- Tab widths, closing: chromium.org tab strip design doc; Chromium `tab_style.cc`, `tab.cc`; Firefox `firefox.js`
- Open-tab clarity: nngroup.com "Tabs, Used Right"; daringfireball.net on Safari 15; Mozilla bugs 1704347 and 1706400 (user reports)
- Tab use: Dubroy and Balakrishnan, CHI 2010 (21 Firefox users)
- Target size: WCAG 2.2, 2.5.8

## Decisions, 23 Dec 2026

- **The row runs across the whole window**, in both page layouts. Notes, the library panel and the AI column start below it, level with the toolbar. The ⌘S card spans the window too. The row starts 6 pt from the window's edge edge to edge as well, so the window buttons keep their 12 pt.
- **Full screen, tabs hidden:** the Mac's menu bar shows in the black strip by the camera and the tabs come out right below it, clear of each other. Built and checked on the real screen 23 Dec 2026. What covered the tabs was AppKit's own title bar (a separate 32 pt window with a second set of buttons, sliding down with the menu bar); it stays empty while Albor shows its own buttons (`AlborWindowButtonsProxy.updateBand`), in every layout. On a display without a camera housing the menu bar slides over the window, so the card comes out lower by its height (`AlborLayout.menuBarDrop`); not tested on such a display.
- **Words:** "Favourites" and "Sleep" ("Add to Favourites", "Put Tab to Sleep").
