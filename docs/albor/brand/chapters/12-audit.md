---
title: Audit
kicker: Chapter 12
lede: Where the app, its comments and its older documents disagree with this system. What was decided, what has been changed in the app, and what is still open.
summary: Documents that disagree with the app, values written in place of tokens, and the full line-by-line list.
---

## At a glance

<!--viz:audit-counts-->

Release 0.4.25 (16 Dec 2026) against Albor Debug on 22 Dec, counted the same way in `App`, `Nook` and `Packages`. The AI panel's vendored code is not included.

The line-by-line lists use a wider count: `audit/mismatches.txt` for values is from 19 Dec, and its line numbers have moved since; `audit/motion-inventory.txt` for animations is from 25 Dec.

## Changed in the app

Made on 22 Dec 2026, not yet committed or released.

| # | Change | Where |
|---|---|---|
| 1 | Small panels share one spring, `Motion.panel`, 0.30 / 0.86: toasts, the downloads list and preview, the bookmark card, the extension library. It follows Reduce animations | `NookDesign.Motion` |
| 2 | "No API key" is gone from the Connect screens; "Prompt" is now "Instructions"; "provider" is now "AI" | `AlborYourAIViews`, `AlborSelectionSettings`, `AlborSelectionCard`, `AlborSelectionRun` |
| 3 | The chat's tab beside Console and Network is "AI", not "Agent"; "Send to Agent" is "Send to AI" | `DevPanelColumn`, `DevConsoleView`, `DevNetworkView`, `DevMCPServer` |
| 4 | The unread count's coral has a name, `Surface.unread`. It looks the same | `NookDesign.Surface`, `PinnedTabView` |
| 5 | 20 colourways in four families replace the 18 presets, with four new materials. On glass a colourway keeps most of its colour, and each one picks its glass, Frosted or Liquid. Spaces already coloured are unchanged | `AlborColorway`, `SpaceTheme`, `SpaceThemeBackground`, `FilmGrain`, `ZigzagPresets` |
| 6 | Settings is rebuilt: ten sections in a glass list on the left, cards in two columns when there is room, a header card per section, the colour picker opened out in Appearance, plainer names, a search that shows the working settings. Every setting is kept; some moved | `AlborSettingsPage`, `AlborSettingsPages`, `AlborSettingsKit` |
| 7 | Frosted glass follows Yab's recipe: a calmer blur, a veil, less colour and less grain, and it stays glass in an inactive window | `AlborFrost`, `SpaceThemeBackground`, `AlborColorway` |
| 8 | The space picker works as Yab's does with a look of its own (symbols in containers, a clear field, every part named), and each colour has five shades | `AlborSpacePicker`, `AlborLookSlider`, `AlborPadInput`, `AlborColorway`, `SpaceTheme.shade` |

Developer words that remain, not changed: "Antigravity CLI" when connecting Gemini (`AlborYourAI.swift:49`), and "provider" and "system prompt" in Settings › Advanced › Other AI services.

### Decided on 23 Dec 2026

| What | In the app when checked on 23 Dec |
|---|---|
| "Favourites" and "Sleep" everywhere, never "Favorites" or "Unload" | Done |
| The setting "Address bar over the page" goes | Done |
| Window buttons at the top left with the sidebar on the right | Not checked |
| Edge to edge joins toolbar, bookmarks bar and page with no gap | Not checked |

## Documents and comments that disagree with the app

| # | What | Where | The app now |
|---|---|---|---|
| 1 | "Warm neutrals" | `brand-v2.md` (Colour, Controls, Kept); comments in `View+Surface.swift` (`AlborControlSurface`, `alborSpaceTint`), `AlborPreviews.swift`, `NookDesign` (`raised` "warm") | Plain greys since 12 Dec 2026 |
| 2 | The paper intro is "the brand's warm neutrals (#F3EFE8 to #FFFDF9; dark #141210 …)" | `AlborIntro.swift:465` and the tones at `:487–488`; `scripts/albor/intro3d/build.py:9` | The live paper scene and the rendered film still use warm paper. The only warm neutrals left in Albor. **Decided: they stay warm** (owner, 22 Dec 2026) |
| 3 | Gold marks "the focused field, the loading light, the active space" | the `NookDesign.Surface.dawn` comment | Gold only where there is no space colour; the space colour does those jobs |
| 4 | "No bounce on working UI", ease `cubic-bezier(.2,.8,.2,1)`, 160 / 220 / 300 ms | the original system page | Springs with a small overshoot (`motion.md`) |
| 5 | Window gap G = 12 | the table at the top of `spacing-plan.md` | 6 since §9 (4 Dec) |
| 6 | "No literal radius, font size, shadow or animation duration outside this file" | the header of `NookDesign.swift` | 187 font sizes, 36 radii, 52 shadows and 135 animations are written in place (below) |
| 7 | "Nook draws no Liquid Glass" | the header of `View+Surface.swift` | Albor uses Liquid Glass in 6 places |
| 8 | "Selection, links and toggles follow the macOS accent colour" | the original system page | The space colour is the accent (6 Dec) |
| 9 | `brand-v2.md` was named in `CLAUDE.md` as the brand file | `CLAUDE.md` | **Done:** this book is the only brand source (owner, 22 Dec 2026) |
| 10 | The first brand system page said 147 Lucide icons | `brand-system.md` (19 Dec, superseded by this book) | 96 icons on 22 Dec (49 on 19 Dec) |
| 11 | "The mark that stands in the AI panel's header" | the header of `AlborOrb.swift` | The orb is in the conversation, not the header |

## Values written in place of tokens

The lists below are the 19 Dec scan. They name the files to look at first.

### Colour: 155 literal colours in 26 files

Many are fixed identities listed in [Colour](colour.html#fixed-identities): widgets, weather, focus, folders, intro, onboarding. Others to decide:
- `MiniWindowButtonStyle.swift`: Material Design blues, greens and reds (`#5FA8FF`, `#4CAF50`, `#F44336` …), outside the palette.
- `ToolExecutionGlowView.swift`: an Apple Intelligence-style glow (`#BC82F3`, `#FF6778` …).
- `AlborPaletteFooter.swift` and `AlborNewTabPage.swift` repeat Sunrise gold and gold ink as literals instead of `Surface.dawn`.
- `AlborFocusViews.swift` and `AlborWidgets.swift` each define the widget blue, coral and gold.
- `NookCornerScene.swift`, `LinkPreviewCard.swift`, `MediaControlsView.swift`, `AlborAgentConnect.swift`, `AlborNewTabCustomize.swift`: one-off colours.

### Type: 28 sizes off the scale in 15 files

14 (`AlborAskPage` ×4, `AlborSettingsKit`, `MediaControlsView`, Roomier tabs), 12.5, 13.5, 11.5 (`AlborSettingsKit`, `AlborAgentConnect`, `MediaControlsView`, `Appearance`), 10 (`SidebarMenuBookmarksTab`, `AlborNewTabCustomize`, `AlborBookmarkCard`), 9.5 (`PinnedTabView`), 8 bold (`AlborFocusViews`, `AlborNewTabCustomize`, `AlborTopTabs`, `AlborBookmarkCard`), 16 (`URLBarView`), 34 (`AlborNewTabPage`), 40 and 76 (widgets). **159 more** use a size on the scale but type it in (`AlborWidgets` ×40, `AlborNewTabCustomize` ×15).

### Radius: 36 literal radii in 16 files

Among them 7, 9, 13, 15 and 2.3, which are not on the scale (`URLBarView`, `NookCornerScene`, `AlborPreviews`, `AlborSettingsKit`). `Radius.md` and `Radius.lg` are two names for 12.

### Motion

135 literal animations in 38 files on 19 Dec. The icon specs' springs (41) are lucide-animated's own, as intended. Others still use ease curves where the system now uses springs: `BrowserManager` (ease-in-out 0.1 / 0.2), `SearchManager`, `AlborZenSpaceMark`, `HoverSidebarManager` and `AlborEdgeChip` (ease-in-out 0.15, the sidebar's timing by the owner's choice), `AlborFocusPanels`, `AlborBrandViews`, `DownloadManager` (smooth 0.45), `WindowView`. `AlborZenSpaceMark` has since moved to the `quick` token. "A panel appears" now has one spring; see the list at the top.

### Shadows: 52 literal shadows in 25 files

At opacities from 0.06 to 0.6. The extension popup's shadow is not `Elevation.floating`.

### Icons: 91 drawn SF Symbols left

Down from 137, while `AlborIcon` went from 69 uses to 167. The brand's icon set is Lucide.

## Open decisions for the owner

1. Move the remaining literal values into tokens, file by file, or leave the intentional ones?
2. Clear space around the mark: the counter's height on every side is only a proposal.

## Decided on 22 Dec 2026

| Question | Answer |
|---|---|
| What is the orb? | AI's own identity, only where AI is |
| What does Albor promise? | Calm, human and yours: "A calm browser that feels like yours" |
| Who is it for? | Everyday Safari and Chrome users |
| What are the AI names? | Albor AI and Your AI |
| Is the intro's paper warm or grey? | Warm |
| Which spring for small panels? | 0.30 / 0.86 for all of them |
| Which brand document is the source? | This book |
| Sidebar rows (12) inside the floating sidebar (11)? | Keep 12: they sit away from the card's corners |
| The AI panel's own sizes and greys? | Keep them as approved, and name them |
| What does "Agent" mean? | Only an outside AI controlling Albor |
| What colour is the unread count? | Its own coral, `#ED544A`. Brick red only means something is wrong |
