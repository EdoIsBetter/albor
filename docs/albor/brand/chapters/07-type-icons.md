---
title: Type & icons
kicker: Chapter 7
lede: SF Pro for everything you read, SF Pro Rounded for numbers that are the content, Comfortaa for the wordmark only. Lucide icons drawn on a 24-unit grid.
summary: The type scale, rounded numbers, icon grid and strokes, filled icons, the weather set.
---

## Typefaces

| Face | Where | Why |
|---|---|---|
| SF Pro | Everything in the app | Native first |
| SF Pro Rounded | Numbers that are the content: the time, the temperature, timers, countdowns. Light above 40 pt, Regular at 40 and under (owner, 19 Dec 2026) | Soft, and it matches the sun's roundness |
| SF Mono | The developer bar's address | `Font.mono` |
| Comfortaa Bold | The wordmark, nowhere else | See [Identity](identity.html#the-wordmark) |

## The scale

<!--viz:type-->

| Token | Size / weight | Use |
|---|---|---|
| `hero` | 48 semibold | Empty-state glyphs only |
| `display` | 28 semibold | Empty-state titles |
| `titleLarge` | 20 semibold | Panel titles |
| `heading` | 17 semibold | Settings pane title, dialog title |
| `title` | 15 semibold | Palette input, toast title |
| `label` | 13 semibold | Space name, folder name, button labels |
| `body` | 13 medium | Menu item, settings row (sidebar titles use it at regular weight) |
| `bodyRegular` | 13 regular | Paragraphs, descriptions |
| `secondary` | 12 medium | URL bar, popup button |
| `caption` | 11 medium | Counts, shortcuts, subtitles |
| `captionStrong` | 11 semibold | Section headers |
| `micro` | 9 semibold | Badges only |

Sizes outside the scale, kept on purpose:
- **The AI panel's empty chat:** "What are we doing?" at 19 semibold.
- **Larger tabs** (Settings › Tabs): 14 pt titles on 38 pt rows.
- **Widgets:** numbers 46 (time, temperature), 28 (timer, countdown), and 40 / 44 / 56 in the large card widgets; captions 12 medium secondary; the forecast row 11 medium over 12 semibold.

## Numbers

<!--viz:numbers-->

## Rules

- One weight step per level of importance. Hierarchy comes from weight and size, not colour.
- Secondary text is the system's `.secondary`, never a grey picked by hand. The toast's second line is primary at 85%, because `.secondary` fails on the toast's worst case.
- Every sidebar title has one weight (regular) and one ink: white 80% in dark, the space ink in light. The selected row stands out by its fill alone (owner, 19 Dec 2026).
- Light-mode sidebar text can use the space ink (L 0.37), softer than black.
- Numbers that change use monospaced digits, so they don't jiggle.
- Stronger tab titles (Settings › Tabs) makes them primary.

## Icons

### The set

**Lucide** shapes (ISC / MIT) with the hover motion of **lucide-animated** (MIT, pqoqubbw), redone natively as `AlborIcon`. There are 96 icons in `AlborIconSpecs.swift` (49 on 19 Dec), generated from the table in `scripts/albor/icons/gen.py`. 48 of them move; the other 48 have no motion. See them in [Motion](motion.html#icons).

| Rule | Value |
|---|---|
| Grid | Lucide's 24 units |
| Stroke | 2 units (1.33 pt at 16 pt); the toolbar and the edge chip use 1.5 (1.0 pt) (owner, 12 Dec 2026) |
| Ends and joins | round |
| Sizes | 16 in rows and the toolbar, 15 in the sidebar footer, 13 for inline glyphs (audio, lock, chevron) |
| Colour | `.secondary` at rest, `.primary` on hover; the space colour, made readable, for an "on" state |
| Click | the icon's own motion, once; hovering doesn't move it, except a small cue on back, forward, reload and stop (owner, 19 Dec 2026) |

<!--viz:icon-strokes-->

### The AI panel and Notes

Both use Lucide too (owner, 23 Dec 2026). Their code came from Yab, which draws with the Central Icon System; that licence doesn't allow use outside Yab, so every drawing was replaced.

| Rule | Value |
|---|---|
| Call | `Symbol("folder", size: 15)`, with Yab's names, not `AlborIcon` |
| Drawn at | size × 1.35, 2 units of stroke |
| Filled names (`pin.fill`) | the Lucide shape filled, its details cut out as holes |
| New icon | add it to `scripts/albor/icons/gen_yab.py` and run it; never paste a drawing into `Glyphs.swift` |
| A step's moving mark | Lucide's shape with Yab's motion (`StepMarks.swift`) |
| Not Lucide | company marks (Claude, ChatGPT, Gemini, Cursor) and the agent's face |

### Filled icons

<!--viz:icon-filled-->

### Weather

<!--viz:weather-->

### Folders

The folder icon is its own drawing (`AlborFolderIcon`): the lid opens on a spring when the folder opens, in the folder's label colour or the space's accent.

### SF Symbols

The brand set is Lucide. Moving Nook's views over is well under way: `AlborIcon` is used 167 times (69 at 0.4.25), and 91 drawn SF Symbols are left (137). Symbols in the Mac's own menus stay.

## Folder and project icons

Notes folders and AI projects wear an icon, not an emoji (owner, 24 Dec 2026): one of the 100 Lucide drawings in `vendor/YabOriginal/Sources/Fast/IconMarks.swift`, stored as `icon:<name>`, in a dark ink on a soft pastel circle of the same colour. The eight colours are in `ProjectCircle` and, the same, in `YabProjectCircle`; change both. The icon is 0.46 of the circle, 0.6 in circles of 20 or less. An emoji chosen before stays until Change Icon… (right click; for a project, also a click on the circle in its details). Spaces and splits still offer both.
