---
title: Foundations
kicker: Chapter 1
lede: What Albor is, who it is for, what it promises, the eight beliefs every visual decision follows, and how this system was built from the shipping app.
summary: The promise, who Albor is for, the principles, how the system is organised, the method behind it and how decisions are made.
---

## What Albor is

Albor is a macOS browser, a GPL fork of Nook (Swift and WebKit). Its name is Spanish for *dawn*, the first light of the day. The brand is built on that one idea: a quiet window in which the only colour is your own space's, and the only signature is a small sun.

It borrows openly and says so: the one-card layout and spacing are Dia's; the space themes, grain and colour wheel are Arc's and Zen's; the icons are Lucide's with lucide-animated's motion; the materials are Apple's. What makes it Albor is how those are put together, and the morning light that runs through the brand moments.

## The promise

> A calm browser that feels like yours.

*Owner, 22 Dec 2026.* It stands on three values. Each one has to show in the product, not only in words.

| Value | What it means | Where it shows |
|---|---|---|
| **Calm** | The page comes first and nothing competes with it | One card 6 pt from the window's edge; a new tab that is a field and a clock; icons that move only when clicked |
| **Human** | Made with care, and speaks like a person | The paper dawn, the watercolour sun, plain words, springs that settle |
| **Yours** | It takes your colour and your choices | A colour for each space; widgets only if you add them; the AI plan you already have |

Open source, non-profit and on-device AI are reasons to trust the promise. They support it; they don't lead.

## Who it is for

**Everyday Safari and Chrome users** on a Mac (owner, 22 Dec 2026). Most have never used spaces, a sidebar of tabs or AI in a browser. So:

- **Assume nothing.** Explain a space, a favourite or a split the first time it appears, in one line.
- **Start simple.** The default shows the least; everything else is one clear step away.
- **Behave as they expect.** Mac shortcuts and Safari's and Chrome's habits win over a cleverer idea.
- **Importing is part of the welcome.** Their bookmarks should come with them.

People coming from Arc, Dia or Zen should feel at home too, but wording and defaults are not written for them.

## Principles

### 1. Immersion comes first

The page should feel nearly full-window. Everything sits in one card (toolbar, bookmarks bar, page) 6 pt from the window's edges. New chrome (a line, a box, a gap, a fill) must stay faint and earn its place. Prefer spacing and weight to added edges. *Owner, 4 Dec 2026.*

<div class="grid g2"><div class="do"><b>Do</b> remove a divider and let 6 pt of space separate two groups.</div><div class="dont"><b>Don't</b> add a border, fill or shadow to make a group "read".</div></div>

### 2. The space is the identity

Each space's colour tints the chrome, the soft controls, the main action, the loading light and the brand marks inside its window. Pages stay neutral. Gold is reserved for the brand itself. *Owner, 6 Dec 2026.* A few things keep a colour of their own so they are never mistaken for a space: private windows, the Agent space and [the orb](ai.html).

### 3. Calm by default

Plain grey neutrals with no warm tint (owner, 12 Dec 2026), quiet glass and nothing competing with the page. Working UI carries no decoration. The one warm place left is the brand moment: the app icon's cream and the paper of First light (owner, 22 Dec 2026).

### 4. Native first

SF Pro, macOS materials and behaviour, continuous corners, Liquid Glass on macOS 26. Albor should feel familiar on first launch. Its character comes from colour and light, not from new patterns to learn.

### 5. Light, not paint

The brand shows as morning light where it shows at all: the app icon, First light, the new tab, the loading light's climax, the focus glow. It is never a gold button or a gold heading.

### 6. Motion must feel satisfying

"Premium, snappy, a small spring, no glitches." A motion that is correct but hitches or makes the person wait is not done. *Owner, 5 Dec 2026.* See [Motion](motion.html).

### 7. Readable over everything

Text and icons on any space colour, page or glass meet contrast: 4.5:1 for text and icons, 3:1 for lines and shapes. Colour is computed to pass (`Surface.readable`, `onAction`, the toast scrim), never hoped to.

### 8. The owner decides

Every choice with more than one good answer goes to the owner, with options and a recommendation. Whatever the owner praised is reused exactly, not rebuilt "in the same spirit". Each rule in this book names the decision and date behind it.

## How the system is organised

Values come in three tiers, as in the W3C Design Tokens format (2025.10), Adobe Spectrum and most mature systems. Albor's code already works this way.

| Tier | What it is | Example | Where |
|---|---|---|---|
| Primitive | A raw value | `#1C1C1C`, 6, 0.32 s | `NookDesign.Surface.alborWin`, `Spacing.sm` |
| Role | What a value is for | `chrome`, `control`, `action`, `selection`, `quick` | `NookDesign.Surface`, `NookDesign.Motion` |
| Component | One part's own values | the toast's r16 and 44 pt height | `AlborToastStyle`, `AlborTabCardMetrics` |

Two things sit outside the tiers, because they are computed rather than stored. **The space colour** is a point on a colour wheel turned into every colour Albor needs by OKLCH maths (`SpaceTheme.swift`). **Readability** is checked and corrected at runtime (`Surface.readable`).

## How this system was built

Albor shipped before its system was written down, so the system was taken from the product, the way established teams document an existing product:

1. **Inventory everything on screen** (Brad Frost's interface inventory). A scan of all 604 Swift files (19 Dec 2026) counted every colour, opacity, radius, font size, padding, frame, shadow, material, glass, animation, blur, line width and icon, plus 2,387 uses of 158 shared tokens.
2. **Read the intent.** Each Albor file's header records what it is for and which owner decision it follows. So do the sketches in `docs/albor/sketches/`, the logo brief, the spacing plan and the motion rules.
3. **Read every signature piece in full.** First light, the loading light, toasts, the popup, the focus glow, the icon engine, the space theme maths, the textures, the weather set and the widgets were read in full, not just scanned for values.
4. **Merge near-duplicates before naming them.** Where the code holds several values for one job, the system names one and lists the rest in the [audit](audit.html).
5. **Record provenance.** Every rule names its file and, where there is one, the owner's decision and date.
6. **Keep it current.** On 22 Dec 2026 the book was checked against Albor Debug (0.4.25 plus the uncommitted work) and corrected.
7. **Rebuild, don't describe.** Each specimen in this book runs the app's own numbers: springs, OKLCH maths, the icon table, the weather drawing.

Sources: Brad Frost, *Atomic Design* (interface inventory); [W3C Design Tokens Format Module 2025.10](https://www.w3.org/community/reports/design-tokens/CG-FINAL-format-20251028/); [Thoughtworks Radar: reverse engineering for design systems](https://www.thoughtworks.com/en-in/radar/techniques/reverse-engineering-for-design-system); [Eleken: a design system for an existing product](https://www.eleken.co/blog-posts/design-system-for-an-existing-product); [Adobe Spectrum token taxonomy](https://opensource.adobe.com/spectrum-design-data/spec/taxonomy/); [Frontify: brand guidelines](https://frontify.com/en/guide/brand-guidelines).

## How decisions are made and kept

- **Ask first.** Design choices go to the owner with 2–4 options and a recommendation. A question is not a go-ahead.
- **Open source first.** Before hand-writing a feature, read how Zen, Zigzag, Nook or another established WebKit browser does it, and port that.
- **Plan, then measure.** Spacing is planned in `docs/albor/spacing-plan.md`, built to the numbers, then measured in the running app at 2× (pixel edges ÷ 2).
- **Albor's own code** lives in `App/Albor/` or `Albor*` files; shared values are `NookDesign` tokens.
- **Record the decision** in the code where it lives ("owner, 12 Dec 2026") and in this book.

## Where the sources live

| What | Where |
|---|---|
| This book (source) | `docs/albor/brand/chapters/*.md`, `tokens.json`; build with `python3 docs/albor/brand/book/build.py` |
| Shared tokens | `Packages/NookDesign/Sources/NookDesign/NookDesign.swift`, `View+Surface.swift` |
| Space colour maths | `Packages/NookTabsCore/Sources/NookTabsCore/SpaceTheme.swift`, `AlborActionColor.swift`, `AlborInk.swift` |
| Motion rules | `docs/albor/motion.md` |
| Spacing plan | `docs/albor/spacing-plan.md` |
| Logo history | `~/ebrowse/brand/logo/brief.md` and its round sheets |
| Sketches the owner approved | `docs/albor/sketches/`, `docs/albor/design/` (the orb and the AI panel) |
