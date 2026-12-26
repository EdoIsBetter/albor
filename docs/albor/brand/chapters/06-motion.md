---
title: Motion
kicker: Chapter 6
lede: "Animations must feel satisfying. Premium, snappy, a small spring, no glitches." Every motion in Albor, with its exact numbers, playing live.
summary: The nine rules, the spring model, the tokens, and every signature motion as a live demo, plus every icon.
---

## The rule

> Animations must feel satisfying. Premium, snappy, a small spring, no glitches. A motion that is technically correct but hitches, cuts or makes the person wait is not done. *Owner, 5 Dec 2026.*

## Nine rules

1. **It answers at once.** Something visible changes on the first frame after the click: a dim, the first step of a move. Slow work runs behind a motion that has already started.
2. **Springs, not curves.** Going in, a small overshoot (damping about 0.85). Going out, quicker and calmer (0.95 or more), because the person is done. One exception: [the side panels](#the-side-panels) open, close and change screens on the AI panel's own curves.
3. **Exits are faster than entrances.** About 0.8× the response.
4. **Interruptible.** A new target mid-motion keeps the speed the value already has. No jump, no restart.
5. **One thing, one path.** The element the person clicked is the thing that moves. If a swap can't be avoided, it lands on identical pixels.
6. **Shapes morph, they don't cut.** Corners follow progress and stay concentric with their container.
7. **Hide relayouts.** Content that must lay itself out again does it unseen and is revealed once it has painted.
8. **Nothing goes blank or grey.** Whatever is behind a moving element stays as it was.
9. **Light to run.** No heavy work on the main thread while something moves. Measure, then remove the biggest cost.

**And one about reuse: keep a motion the owner likes exactly as it is.** Port its code and change only what was asked. Don't rebuild it "in the same spirit" and don't tone it down. *Owner, 3 Dec 2026.*

The working notes, measured costs and how to check a motion are in `docs/albor/motion.md`. **Still frames can't prove feel.** The owner judges the feel live.

## The spring model

Albor's springs are written the way SwiftUI writes them: **response** (how long the motion takes, roughly, in seconds) and **damping ratio** (1 = no overshoot, below 1 = a little bounce). Under the hood that is a damped harmonic oscillator with stiffness (2π / response)², damping 4π × ratio / response and mass 1. The icon engine writes its springs directly as stiffness, damping and mass, as Motion (the web library) does. The book plays both with the same maths.

## Tokens

<!--viz:motion-tokens-->

| Token | Value | Use |
|---|---|---|
| `quick` | ease-out 0.12 s | Hover, press |
| `hover(on)` | none going in, `quick` going out | A highlight shows at once; only leaving fades |
| `standard` | smooth 0.22 s | Selection, reveal, fold, space switch |
| `spring` | snappy 0.3 s | Palette, dialog, drag reorder, folders, renames |
| `panel` | Spring(0.30, 0.86) in, Spring(0.25, 1) out | **Anything small that appears:** toolbar panels, the bookmark card, toasts, downloads (owner, 22 Dec 2026). `Motion.panel`. Toasts still leave on 0.26 / 0.96 |
| `settle` | smooth 0.6 s | The separator wave settling |
| `tabReorder` | ease-out 0.10 s | Tabs moving in the list, matching the native drag card's 100 ms landing |
| `tabClose` | ease-out 0.20 s | A tab closing |
| `librarySpring` | response 0.25, damping 1 | The Library pager, paging between spaces |
| `pulse` | ease-in-out 0.5 s, repeating, down to 40% | Something working |
| `flight` | ease-in 0.6 s | A download flying to its button |
| Reduce Motion | none | `Motion.isReduced`: the system setting, Albor's Reduce animations, or Low Power Mode |

## Signature motions

Each demo plays once when it scrolls into view. **Play** repeats it.

### Toast

It comes in on `panel`, like every small panel.

<!--viz:demo-toast-->

### Extension popup: the zoom

<!--viz:demo-popup-->

### Loading light: dawn, with a climax

<!--viz:demo-loading-->

### Toolbar panel

<!--viz:demo-panel-->

### Focus edge glow

<!--viz:demo-glow-->

### Tooltips

<!--viz:demo-tooltip-->

### Tab card

<!--viz:demo-tabcard-->

### Floating sidebar and edge chip

The collapsed sidebar comes back when the pointer reaches the window's edge, with no delay. The edge chip began with the same mechanics, but came out too easily, so it now asks for a short rest at the middle of the edge (owner, 21 Dec 2026).

| | Sidebar | Edge chip |
|---|---|---|
| Trigger | the window's edge, plus slack for overshoot past it | the last 6 pt of the page's right edge, only level with the chip and 48 above and below it; the pointer rests there 0.12 s, with no mouse button held |
| Keep open | within 52 pt past the panel (hysteresis), 12 pt overshoot slack, 24 pt vertical slack | within 16 pt of the chip, with the same slack past the window |
| Motion | `standard`, smooth 0.22 s, in and out | ease-in-out 0.15 s, in and out |
| Stays up while | a site settings popover or alert is open | an extension popup is open |

### Separator wave

<!--viz:demo-wave-->

### Update chip

<!--viz:demo-update-->

### Space marks (Zen's)

<!--viz:demo-zen-->

### Tabs

<!--viz:demo-tabs-->

### More motions

| Motion | Spec | Code |
|---|---|---|
| Welcome | the mark rises over 0.85 s (ease-in-out); the words fade in after it settles, without moving | `AlborBrandViews` |
| Space switch | follows a two-finger swipe under the fingers, then settles on `standard`; the chrome colour cross-fades | `WindowView` |
| Split pane and its thumbnail | flows between card and row as a window does into the Dock. Opening: the others clear on Spring(0.2, 1), it follows 0.05 s later on Spring(0.35, 0.9). Minimising: Spring(0.32, 0.95), the others 0.07 s after. A new pane comes out of Add. Dropped from the hand it grows straight, with no bend. Numbers in `motion-apple.md` | `AlborSplitFlight`, `AlborSplitStage`, `AlborGenie.metal` |
| A page joins a split | its logo rises over the edge into the split's name on Spring(0.42, 0.8), then a light runs along the name in 0.75 s, lifting each letter 2.5 | `AlborSplitName` |
| Library pager | `librarySpring` (0.25, 1), keeping the gesture's velocity | `LibraryOverlay` |
| Downloads list | rows blur in on `panel`; the preview card opens on `panel` and leaves on Spring(0.25, 1) | `DownloadPreviewOverlay`, `SidebarMenuDownloadsHover` |
| ⌘D bookmark card | Spring(0.3, 0.86) in, Spring(0.25, 1) out | `AlborBookmarkCard` |
| Update prompt | the shared `spring`, snappy 0.3 s | `AlborUpdatePrompt` |
| Library sections | the open section's pill slides between items (matched geometry); its title fades in | `SidebarMenu` |
| Sidebar column | Settings: slide in and out on `standard`; off, the quick fold Nook had | `BrowserManager` |
| The orb's glide | from the middle of an empty chat to the end of the conversation: 0.75 s, cubic(0.2, 0.8, 0.2, 1) | `AlborOrbStage` |
| The orb's states | see [AI & the orb](ai.html#the-five-states); a change eases for 1 s | `AlborOrb` |
| Folder icon | the lid opens on a spring (0.32) | `AlborFolderIcon` |
| Floating focus timer | glides to the nearest screen corner when dropped: ease-out 0.22 s | `AlborFocusFloat` |
| Zoom popup | scales from the top on Spring(0.5, 0.8) | `WindowView` |
| Intro fold (drawn version) | the screen of light shrinks into the window over 1.15 s on cubic(0.65, 0, 0.25, 1), corners rounding to 16 | `AlborIntro` |

### Voice, notes, calls and top tabs

Added 25 Dec 2026, read from the code. A spring written "0.42 s, bounce 0.24" is SwiftUI's own form; its damping is 1 minus the bounce.

| Motion | Spec | Code |
|---|---|---|
| Ramble's voice strip | after Google's voice search. Thick round bars in the space's colour, 28 high under the typing area and as wide as it. Faint dots slide left, one place every 0.15 s; each in turn springs up to your voice, about a quarter too high after 0.2 s, and settles (0.40, 0.4). A pause leaves flat pills. While the words are tidied it dims to 45%. Reduce Motion: it slides, without the bounce | `AlborRambleStrip`, `AlborVoiceRow` |
| Ramble's live words | what you say shows as it is heard, in fainter text (50% in the search bar), and the tidied words take its place | `alborHeard` |
| Aa in a note | the round button draws out into a bar: 0.42 s, bounce 0.24. Its tools come out of a blur of 6 from Aa's side, the nearest first, 0.035 s apart (0.36 s, bounce 0.2). All leave together, ease-out 0.14 s. Aa turns into ✕ through a blur | `AlborNoteFormatBar` |
| My notes and Transcript | the capsule slides to the chosen tab: 0.36 s, bounce 0.2 | `AlborNoteTabs` |
| A recording's play and pause | grows to 1.06 under the pointer, gives to 0.86 when pressed and springs back (0.3 s, bounce 0.45); the symbol turns into the other. Small sound bars move while it plays | `AlborPlayPauseStyle`, `AlborEqualizer` |
| Record this call? | slides in 20 from the right as it fades in: 0.4 s, bounce 0.15. Fades out in 0.18 s | `AlborCallCard` |
| Suggested prompts, empty chat | rise 14 out of a blur of 8, the bottom one first, 0.06 s apart: 0.3 s, cubic(0.19, 1, 0.22, 1). They wait until the panel shows | `ChatIdea` |
| Swiping a toast away | follows the pointer left, right and up, and resists downward. Past 45, or on a flick, it flies on 160 and fades, ease-out 0.18 s; otherwise it springs back on `panel` | `AlborToastSwipe` |
| Switching space, top tabs: Melt | the tabs reshape into the next space's on Spring(0.32, 1). Old names go in 0.07 s, then the new ones come in 0.13 s (owner, 22 Dec 2026) | `AlborTopTabsMetrics.melt` |

## Icons

**An icon moves once, when it is clicked. Hovering doesn't move it** (owner, 19 Dec 2026; Apple asks for no motion on things people do all the time). Hover shows as the control's fill. The motion is lucide-animated's, redone natively (`AlborIcon`). A plus turns 180° and a reload 360°, so they end as they began and never turn back.

The toolbar's navigation buttons are the one exception, as in Dia. Under the pointer, back and forward lean 1.5 units, reload turns 30° and stop turns 90°; the click plays the full motion. The table is generated by `scripts/albor/icons/gen.py`; this gallery reads the same file.

<!--viz:icon-gallery-->

## First light

The longest motion in Albor is the intro film. Its timings are in [Identity](identity.html#first-light).

## Inventory

<!--viz:inventory-->

## The side panels

Owner, 24 Dec 2026: Notes and everything Albor adds to the AI panel move as the AI panel's original (Yab) does. The set is `vendor/YabAIPanel/Adapters/YabMotion.swift` and `YabCardZoom.swift`; use it, don't pick a new curve.

| What | How |
|---|---|
| A panel opens, closes | slides from its edge, 0.22 s in, 0.15 s out (`YabPanelMotion.panel(open:)`) |
| A note or chat ↔ its list | flies out of its card and back; a new one out of its button; from the side when its card is out of sight (`YabCardZoom`) |
| List ↔ folder, project, archive; chat ↔ website | haze: what goes blurs out, what comes sharpens (`.yabHaze`) |
| New Folder, New Project | grows out of its button in the head (`.yabSheet`) |
| Menus in a panel, the model picker | fade with a slight scale, 0.15 s (`.yabMenu`) |
| A card pressed | gives to 0.97 (`YabCardPress`) |

A form or screen that takes a panel's place has no ground of its own: it stands on the shared card, and what was there fades from behind it. On a see-through space any flat colour shows as a second card (owner, 24 Dec 2026).

What flies stands on `yabGround`, the panel's own colour worked out flat (`AlborSidePanelGround`), not on Yab's near-black. Reduce Motion: fades only.

## What the research says

**Findings, not rules.** The owner hasn't decided on these. Apple was measured on a simulated iPhone and a Mac; Samsung was read, not measured. Everything is in `motion-apple.md` and `motion-samsung.md`, in `docs/albor/`.

| Finding | From |
|---|---|
| Most of a movement is done in about 0.2 s, then it lands softly | Both |
| Large surfaces don't bounce. A bounce belongs to a throw, or to something small coming out of its button | Apple |
| Things grow from what was clicked and go back there | Apple |
| What people do all day hardly moves | Apple |
| Old text is gone before new text comes | Samsung |
| Fades end before the movement does | Samsung |
| Nothing takes longer than half a second | Samsung |

Melt already follows two of them: no bounce, and the old names gone first.

### A recipe for something with no motion yet

From the Apple research; added to the book on 25 Dec 2026 (owner). The nine rules come first.

1. How often is it used? Constantly: little or no motion.
2. What did the person touch? Start there. Nothing touched: appear in place, with a small scale and a fade.
3. What survives the change? Move and reshape that. Fade only the rest.
4. What is behind it? Move it less, dim or blur it, on the same clock.
5. How big is it? Large: damping 1. Small and born from a button: close to 1 on the Mac.
6. Response 0.26 to 0.35. Following a finger: 0.15.
7. Leaving: the same path, at the same speed or faster, never bouncing.
8. Check it can be interrupted at every frame, then write its Reduce Motion version.

A shared token that fits comes before a new number.
