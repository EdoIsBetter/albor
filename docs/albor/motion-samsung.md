# How Samsung animates, and what to take from each

Research for Albor, 22 Dec 2026. Goes with `motion-apple.md`. The last sections are suggestions, not decisions.
Marks: **[S]** Samsung says it · **[C]** seen in code, from unofficial rebuilds of Samsung's app libraries · **[T]** reviewers, users or leaks · **[I]** our reading or our sums.
Nothing here was measured on a real Samsung phone, and no video was watched.

## The idea in one paragraph

Samsung writes curves where Apple writes springs. One house curve starts fast and settles for a long time; bigger things take longer, never more than half a second. Lively, but it should "draw attention without demanding it" [S].

## The factors, strongest first (order is [I])

1. **One house curve:** (0.22, 0.25, 0, 1), from 100 to 500 ms, longer for bigger objects. [S]
2. **Fades are plain.** Constant speed for see-through changes, never for movement. [S]
3. **Old text leaves before new text arrives.** Pictures do the opposite: they overlap, so the background never flashes through. [S]
4. **Fades finish before movement does:** about 150 to 200 ms against 300 to 450. [C]
5. **Press recoil.** Things shrink when pressed, small ones more: button 0.96, card 0.98, row 0.99. 100 ms down, 350 ms back. [C]
6. **Grows from its anchor.** Menus go from 0.8 to full size at their button. [C]
7. **Decisions rise from the bottom,** where the thumb is. [S]
8. **Depth says how things relate.** Unrelated layer: blur and dim. Related layer: shadow. Not dim and shadow together. [S]
9. **Touch feedback has the movement's timing.** A switch's buzz follows its thumb. [S]
10. **Bounce lives in the system, not in apps.** Home screen, unlock and quick panel are reported as bouncy [T]; the app controls hardly bounce [C]. Samsung's motion page doesn't mention springs.
11. **People can tune it.** Good Lock offers speed presets and spring settings for Home gestures. [T]

## Speed, side by side

| | Samsung | 90% there [I] | Apple, measured | 90% there |
|---|---|---|---|---|
| Menu opening | 350 ms curve [C] | 0.17 s | spring 0.28, bounces | 0.10 s |
| Page forward or back | 450 ms forward [C] | 0.19 s | spring 0.29 (back) | 0.18 s |
| Dialog or sheet | 300 ms, short travel [C] | 0.18 s | spring 0.34 | 0.21 s |
| Longest allowed | 500 ms [S] | 0.25 s | no stated limit found | |

Two very different methods land at nearly the same speed: **most of the way in about 0.2 s, then a soft finish.** In both, the page underneath moves about a third as far.

## Where they differ

| | Apple | Samsung |
|---|---|---|
| Method | Springs that keep their speed when caught | Mostly curves; newest floating parts use springs without bounce [C] |
| Interrupting | A core rule | No published rule found; some users report ignored taps while an app opens [T, unconfirmed] |
| Changing text | Sharpens inside its container | Old text gone first, then new |
| Pressing | iOS 26 buttons swell | Things shrink |
| Written rules | Principles, few numbers | Clear numbers, few principles |

## Suggested for Albor [I]

**From Apple:** springs that can be interrupted at any moment; response 0.26 to 0.35 without bounce for anything large; things grow from what was clicked and return there; layers move together; full Reduce Motion versions.

**From Samsung:** old text gone before new text; fades end before movement; nothing over half a second; size sets the time; one consistent feel; a very small press recoil, if the owner likes it.

**From neither:** bouncy switches (tiring all day), ripples and warps (decoration), heavy blur over a live page (cost, legibility), dialogs at the bottom (a phone rule), anything that ignores a click while it moves.

## Not known

Samsung's timing for opening apps, Recents, the quick panel, the Now Bar and folding; how Samsung's browser moves tabs and tab groups; official rules for springs, interruption or reduced motion.

## Main sources

developer.samsung.com/one-ui: motion/basic, structure/visual-depth, sound-and-haptic/haptic · design.samsung.com One UI 7 · github.com/tribalfs/sesl-androidx and sesl-material-components-android (unofficial) · Good Lock Home Up guide, sammyguru.com · One UI 7 beta hands-on, androidauthority.com
