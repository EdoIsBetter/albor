# How Apple animates

Research for Albor, 22 Dec 2026, asked for by the owner. Apple only; Samsung comes after. No design decision is taken here.
Marks: **[A]** Apple says it · **[M]** measured by us · **[T]** a third party measured it · **[I]** our reading.

## The idea in one paragraph

An Apple animation answers three questions: where did this come from, is it still the same thing, and did it hear me. The answer starts at once, travels most of the way in about 0.2 s, and lands softly. Nothing waits for it: it can be caught, turned round or skipped at any moment.

## The factors, strongest first (order is [I])

1. **Answers on press, acts on release.** Highlight as the finger lands; dragging off cancels. [A] iOS 26 buttons swell and brighten instead of dimming. [M]
2. **Stays under the finger.** 1:1, from the point you grabbed. [A]
3. **Can always be interrupted.** Catch it, reverse it, redirect it; speed carries over. [A]
4. **Springs, not timed curves.** Position and speed never jump, so a hand-off has no seam. [A]
5. **Throws land where they were heading.** The stop is chosen from the projected end: distance = (speed ÷ 1000) × d ÷ (1 − d), d = 0.998. [A]
6. **Fast start, soft landing.** See "Speed". [M]
7. **Bounce has to be earned.** By a throw, or by something small and light growing out of its button. Big surfaces don't bounce. [A][M]
8. **Grows from what you touched, and goes back there.** [A][M]
9. **One thing changes shape; it isn't swapped.** The menu is the button, swollen. The app is the icon, stretched. [A][M]
10. **Leaves by the way it came.** [A][M]
11. **Layers move together at different depths.** Page back: the lower page moves about a third as far and brightens. App open: the Home Screen blurs. Sheet: the backdrop dims. [M]
12. **Content arrives inside its container.** In a menu the text starts blurred and bent, and sharpens as the glass settles. Icon and app cross over in the first quarter. [M]
13. **Two beats.** The glass switch lifts and travels (about 0.13 s), then lands (about 0.2 s more). [M]
14. **Leaves a trace.** After going back, the row you came from is still lit, then fades. [M]
15. **Limits resist.** Past the end, content follows less and less, then returns. [A] Formula x·d·0.55/(d + 0.55·x) is [T], not Apple's.
16. **Light and heavy.** Size decides distance, depth and bounce. [A][M]
17. **Restraint.** What you do all day hardly moves. Mac context menus are reported to open at once and only fade out. [A][T]
18. **Reduce Motion replaces, it doesn't delete.** Fades instead of travel, less bounce, no animated blur or depth. [A]
19. **Touch and sound match the sight**, in the same instant, only when useful. [A]

## Speed: the lesson that corrected us

Apple gives developers a default spring of about 0.5 s. Its own iPhone screens use much shorter ones. "Response" is the spring's length setting; 90% is when it looks nearly there.

| Animation (iOS 26.5) | Response | Damping | 90% | Bounce |
|---|---|---|---|---|
| Page back | 0.29 | 1.0 | 0.18 s | none |
| App open from icon | ~0.35 | ~0.85 | ~0.18 s | none seen |
| App close to icon | ~0.26 | ~1.0 | ~0.18 s | none seen |
| Sheet open | 0.34 | 1.0 | 0.21 s | none |
| Sheet close | 0.33 | 1.0 | 0.20 s | none |
| Menu from a button | ~0.28 | ~0.60 | ~0.10 s | about 9%, then back |
| Alert backdrop | 0.26 | ~0.9 | 0.14 s | none |

| Animation (macOS, plain SwiftUI test window) | Visible time | What it does |
|---|---|---|
| Popover open | 0.33 s | Grows and fades in from the arrow's tip; about 1% past |
| Popover close | 0.13 s | Shrinks back into the tip |
| Sheet | 0.28 s | Fades in, moving only about 30 pt; backdrop dims with it |
| Sidebar hide or show | 0.25 s | Slides; the page fills the space at the same pace |
| Switch | 0.14 s | Slides and colours together |
| Window resize | 0.10 to 0.35 s | Longer distance, more time, capped |
| Swipe between desktops (owner's trackpad) | 90% in ~0.4 s, last points ~0.9 s | Slides the full width, no bounce, very long soft landing; response about 0.7 |

On the Mac, distances are smaller, times shorter and bounce nearly absent. [M]

Developer springs (read from the frameworks on macOS 27.2): smooth, snappy, bouncy = 0.5 s with bounce 0, 0.15, 0.30; interactive = 0.15 s. Stiffness (2π ÷ duration)², damping 4π(1 − bounce) ÷ duration. The damping formula printed on Apple's WWDC23 page does not match its own framework.

## Recipe for an element with no animation

1. How often is it used? Constantly: little or no motion.
2. What did the person touch? Start there. Nothing touched: appear in place, with a small scale and a fade.
3. What survives the change? Move and reshape that. Fade only the rest.
4. What is behind it? Move it less, dim or blur it, on the same clock.
5. How big is it? Large: damping 1.0. Small and born from a button: 0.6 to 0.85 on touch, close to 1.0 on the Mac.
6. Response 0.26 to 0.35. Following a finger: 0.15.
7. Leaving: the same path, at the same speed or faster, never bouncing.
8. Check it can be interrupted at every frame, then write its Reduce Motion version.

## Did it work? Two blind tests

Predictions were written and stamped before looking.

**Test 1, seven animations.** Direction, origin and what changes: mostly right. Speed: wrong nearly everywhere, about twice too slow, from trusting the 0.5 s default. Menu bounce: guessed 2 to 4%, found about 9%. Also missed: the lens effect, the blurred Home Screen, the lit row.

**Test 3, the Mac (one of nine scored).** Desktop swipe: no bounce, right; response guessed 0.4 to 0.6, found about 0.7. The largest surface has the longest landing. Safari's eight predictions wait for a recording.

**Test 2, corrected recipe.** Alert opening: in place, starts slightly larger, fades, no bounce: right. Its backdrop was slightly faster (0.14 s) than the range given (0.17 to 0.25). Alert closing, a fade in place with no scaling: right. Page forward: path right, speed not gradable (frames dropped on first load).

So the recipe predicts the shape of a motion well and its speed roughly. It is not yet proof that any element could be recreated exactly.

## A pane and its thumbnail

Split view's minimise and open (`AlborGenie.metal`, `AlborSplitFlight`). Measured on 23 Dec 2026 from the owner's 120 fps recording of Dia, which bends a pane the way macOS bends a window into the Dock. `s` runs from 0, the thumbnail, to 1, the card.

| Part | Fitted value |
|---|---|
| Width of a row at height v (0 near the thumbnail, 1 far) | s to the power 5^((1 − v)^1.5): s at the far edge, s⁵ at the near one, a bottle's outline between |
| Height | 1 − (1 − s)², so it runs ahead of the width |
| Opening | the other panes clear first (spring, response 0.2, damping 1), the card follows 0.05 s later (0.35, 0.9) |
| Minimising | 0.32, damping 0.95, straight to its own place in the row; the others wait 0.07 s, until it is out of their way, then widen on 0.3, 1 |
| A new pane | Albor's own (Dia cuts): it comes out of the Add button as one opening does; a dropped tab grows from where it was let go |
| A page not loaded yet | travels as a plain card with its site's logo, and loads once it has landed: making a web page stops all motion for about 0.4 s in a debug build |
| Colours opening | the name cut short at once; each dot grows from about 0.3 and fades in where it stays, 12 ms after the one to its right; 0.22 s |
| Colours closing | the name back at once; the dots only fade, left to right, 16 ms apart |
| Lifted by its dots | shrinks into the hand (0.28, 0.86) and follows it (0.15, 1); its gap stays open, and a neighbour moves over once the hand is past its middle; over the row it shrinks to a thumbnail's size, to show it would stay there |
| Out of a preview | the preview's own card flies to its place on the opening spring; the page, laid out for its new width, takes over in the last 0.13 s |
| Joining, at the split's name | Albor's own, not Dia's drop: the page's logo rises over the edge into its place (0.42, 0.8), then a light runs along the name in 0.75 s and lifts each letter 2.5 as it passes |
| Add under the pointer | the plus shrinks to a point as the split icon grows out of it (0.26, 0.72) |
| Let go from the hand | the same spring, straight, with no bend: only the row draws a pane out thin |
| Reduce Motion | no travel: a 0.12 s fade |

Nothing around the colours moves: Transparency floats over the search field, where a panel that grew for it threw the title and the dots about.

The pace is the clock's: a flight is drawn on a thread of its own (`AlborSplitStage`), and each frame works out where everything is from the time. Drawn by SwiftUI it stood still for 40 to 80 ms while the pages were laid out, then jumped.

What moves is a picture of the page and its toolbar. The page itself waits under it, so it is never squeezed. Page and toolbar take their place from one value each frame; left to SwiftUI, the toolbar came about two frames late.

## What we still don't know

- Recordings are 60 frames a second from a simulated iPhone; a real one can show 120. App open and close were read by eye, so those values are approximate.
- The Mac window used standard controls outside a full app, and drew them without Liquid Glass.
- Not measured: Safari's tabs and tab groups, Mission Control, the Dock, Dynamic Island, Control Center, how closely things follow a finger, and Reduce Motion versions.
- No study found shows springs beat a good easing curve. Low delay, and motion that helps people keep track of change, do have evidence.

## Main sources

WWDC18 803 Designing Fluid Interfaces · WWDC23 10158 Animate with springs · WWDC24 10145 Enhance your UI animations and transitions · WWDC25 219 Meet Liquid Glass and 356 Get to know the new design system · Human Interface Guidelines: Motion, Accessibility · Heer and Robertson 2007 · Bederson and Boltman 1999 · Tversky and others 2002 (sceptical)
