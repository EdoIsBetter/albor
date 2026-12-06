# Albor brand v2 (adopted 2026-11-27)

Sketch: https://claude.ai/artifact/MVUfKRqiicPv4ShMEYXu6G (docs/albor/sketches/brand-evolution.html).
Inspired by Nook's Create a Space screen, kept warm and human. Supersedes the matching rules in
~/ebrowse/brand/system/albor-system.src.html; everything not listed here is unchanged.

| Area | Before | v2 |
|---|---|---|
| Colour | Neutrals carry the UI; space colour a faint gradient at the top | The space colour tints all chrome: 16% (light) / 22% (dark) over the warm window neutral, flat. Pages stay neutral. A space with a theme keeps its theme. |
| Controls | Plain buttons, hairline outlines | Soft tinted fills: space colour 9% / 12% over the warm surface, a 22% space-colour hairline, 14 pt corners, 40 pt rows in panels. Wells stay for the window buttons and the space bar. |
| Main action | Rarely gold | The space colour, muted (72% / 62% over the window neutral), white text. |
| Gold | Focus, active tab, rare main action, brand | Brand moments only: the app icon, the first-run intro, the loading light. |
| Accent | System accent, gold | The space colour (owner, 6 Dec 2026): `.tint` and `.accentColor` for the whole window, the new tab's Dawn mark (full colour), widgets, the focus timer (a break is the same colour lifted towards white). Gold only where there is no space colour (private windows). `AlborAccent` carries it to panels outside the window. |
| Illustration | Only the new tab page | Stacked cards in the space colour holding the Dawn mark, for empty states and first-run screens. |
| Icons | Albor line icons | Lucide + lucide-animated hover animations, filled when selected. |
| Status | Only Nook's harsh danger red #F60000 | Warm-tuned set for meaning only: good sage #4E9A6B, caution amber #D9822B (kept clear of Dawn gold), bad brick #C9473C (also `danger`). As fills, `status(_:)` mutes them like the main action. Never decoration, never a space colour. |
| Kept | | Warm neutrals, paper grain on brand surfaces, the Dawn mark, Comfortaa for the wordmark only, SF Pro elsewhere, wording that sounds like a person. |

Tokens (NookDesign.Surface): `chrome(tint:active:)`, `control(tint:)`, `controlEdge(tint:)`, `primary(tint:)`, `good`/`caution`/`bad`, `status(_:)`;
the space colour reaches views through the `alborSpaceTint` environment value (nil = warm grey #A89F93).
