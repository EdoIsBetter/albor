# Albor app icon (Icon Composer)

`Nook/Albor.icon` is the app icon (macOS 26 draws it at the system size; Xcode makes the picture icon for macOS 15).

- Background: the cream tile colour `#FCF8EF` (as the `fill`).
- Layer `Dawn.png`: the textured gold mark at 60% of the canvas, scaled 1.2 in `icon.json` (72%) with Liquid Glass on (owner, 4 Dec 2026), rendered from
  `~/ebrowse/brand/logo/final/tooth-coldpress.svg` with the tile removed and the mark scaled 614/422 about the centre.
  - `mark-layer.svg` is that SVG.
  - Render it with headless Chrome: `--default-background-color=00000000 --window-size=1024,1024 --screenshot=mark-layer.png`.

`Nook/Assets.xcassets/AlborIcon.appiconset` is the old picture icon (Big Sur grid), kept for reference.
