# Albor app icon (Icon Composer)

`Nook/Albor.icon` is the app icon (macOS 26 draws it at the system size; Xcode makes the picture icon for macOS 15).

- Background: the cream tile colour `#FCF8EF` (as the `fill`).
- Layer `Dawn.png`: the textured gold mark at 60% of the canvas, scaled 1.2 in `icon.json` (72%) with Liquid Glass on (owner, 4 Dec 2026), rendered from
  `~/ebrowse/brand/logo/final/tooth-coldpress.svg` with the tile removed and the mark scaled 614/422 about the centre.
  - `mark-layer.svg` is that SVG.
  - Render it with headless Chrome: `--default-background-color=00000000 --window-size=1024,1024 --screenshot=mark-layer.png`.

`Nook/Assets.xcassets/AlborIcon.appiconset` is the old picture icon (Big Sur grid), kept for reference.

## Debug icon and name (owner, 6 Dec 2026)

The Debug build is "Albor Debug" with `Nook/AlborDebug.icon`: the same gold Dawn layer on a tile that fades from charcoal `display-p3 0.17 0.17 0.20` (top) to purple `0.24 0.16 0.52` (bottom). Only the Debug configuration uses it (`ASSETCATALOG_COMPILER_APPICON_NAME = AlborDebug`, display name `Albor Debug`). The file stays `Albor.app` so the debug scripts keep their paths; `scripts/albor/run` sets `CFBundleName` to "Albor Debug" before signing, because Xcode's generated Info.plist keeps it at the product name (the app menu, About and Quit read it). Release builds are unchanged.
