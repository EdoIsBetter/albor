# Albor bookmarks and Smart Search: spec (decided 2026-12-03)

The owner's answers, in order. Anything not listed here gets asked before it's built.

## Bookmarks

- **Scope:** per space, like pinned tabs. Settings › General has a switch to merge them. When
  merged, everything shows in one place with a top-level folder named after each space.
- **Where they show:**
  1. **Library page:** a "Bookmarks" tab beside History, Archive, Spaces and Downloads, with
     folders, search, and drag to reorder.
  2. **Bookmarks menu:** in the menu bar, listing folders and links, like Safari.
  3. **Bookmarks bar:** under the toolbar, in both layouts. It replaces the top-tabs favourites bar.
     Favourites stay as tiles.
  4. **Address field:** bookmarks appear in suggestions, ranked above plain history.
- **Adding:** ⌘D opens a small card to name the bookmark and pick its folder. A star in the
  address field is filled when the page is bookmarked; clicking it opens the same card.
- **Import:** Dia's bookmarks (Work 164, ISA 7) go into those spaces with their folders kept, and
  so do Chrome's. The bookmarks stay bookmarks: they don't become favourites or pinned folders.

## Safari-style Smart Search (address field)

- **Top Hit:** one confident result first (a bookmark or a frequently visited page).
- **Grouped suggestions:** Bookmarks & History, then search suggestions.
- **Quick website search:** "wiki cats" searches Wikipedia. Albor already has site search
  entries; this extends them so they're learned from sites you've searched on.
- **Answers (owner, 6 Dec 2026):** sums and unit conversions ("12*7", "5 km in miles") answered on
  the Mac, on top of the list as an answer, not a search (`App/Albor/AlborQuickAnswer.swift`).
  A click copies it; Return still searches. Google's own "= …" row is hidden under it.
- **Site links (owner, 6 Dec 2026):** with Google as the engine, the suggestion request asks for
  Google's richer format and its NAVIGATION rows ("youtu" → youtube.com) show as site rows.
- Safari's answers and Siri Suggestions come from Apple's own service, which other apps can't use.

## Decided after the sketch (docs/albor/sketches/bookmarks.html)

- **Storage:** a file of its own (`AlborBookmarks.json`, `NookWeb/AlborBookmarks.swift`), carried by
  folder sync.
- **⌘D card: A, classic.** Name field, folder menu, Remove / Done, anchored under the star.
- **Bar: 1, icon and title.** Site icon and name per bookmark, folders open a menu, overflow under
  ». 28 pt bar, 24 pt items (r10), 6 pt below the toolbar.
- **The bar shows once the space has bookmarks.** ⇧⌘B or Settings hides it.
