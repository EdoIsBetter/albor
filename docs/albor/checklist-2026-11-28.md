# Fix list, 28 Nov 2026

From the message, screenshots and screen recording (transcribed locally).

## Top bar and spacing
- [x] 1. Top spacing matches the side and bottom gaps (12 pt from the window's top to the toolbar), window buttons centred on the bar. (recording) Measured: bar 12–52, page 59, sides and bottom 12; tray at 17 (centred on the bar).
- [x] 2. Window buttons always visible, also with the sidebar hidden; the toolbar starts after them. (recording: "traffic lights here are even missing") Snapped with the sidebar closed: lights at the bar's left end, content after them.
- [x] 3. With no tab open (Albor's start page), the toolbar's address field works. (message) Snapped in a space with no tabs: the field shows and opens the panel.
- [x] 4. Tabs across the top: a real address field in the bar, not only the empty space. (recording: "you can just have a search bar instead") Snapped: AlborTopAddressField in the bar.
- [x] 5. Tabs across the top: Ask Albor button in the bar. (message + screenshot) Snapped: sparkle button; opens the panel in Ask mode.
- [x] 6. Tabs across the top: when the side panel (Library) opens, back/forward/reload move left, no empty gap. (message + screenshot) Snapped with the Library open: the bar starts at its own edge.
- [x] 7. Address panel opened from a tab across the top is full size, not a narrow strip. (recording: "another bug here … this doesn't work") Snapped: panel from the field is 560 wide at least.

## Address panel and Ask Albor
- [x] 8. Address panel grows downward from the field; long suggestion lists never push it off the top of the window. (message + screenshot) Snapped with "jen": the panel grows down from the field (frame top-aligned, as tall as the space below).
- [x] 9. The new tab page's middle search field gives the same suggestions and Ask Albor as the top one. (message) Snapped: typing or clicking the middle field opens the panel on it, with suggestions and Ask Albor.
- [x] 10. Ask Albor opens a full page (in the page area), not the right-hand side panel. (message) Snapped: Ask Albor page in the page card, welcome, follow-up field; real answers not tried.

## Library and spaces
- [x] 11. Full screen: the Library header sits beside the window buttons as it does in a window. (message + screenshot) Measured header y 17 in a window and in full screen (Library container ignored the safe area band).
- [x] 12. Spaces page: the move button and the ⋯ button work. (message + screenshot) Built: Move menu (left, right, start, end), drag a card onto another, ⋯ with Open, Rename, Theme, Icon, Delete (confirmed). Not clicked by me.

## New tab and customisation
- [x] 13. New tab background: Colour is the default, and gentler. (message) Colour is the default; glow 16% dark / 12% light (was 35 / 28).
- [x] 14. Space colour customisation consistent and like Search's: the same picker in Settings › Spaces as in the theme pop-up, and the round dial does something (or goes). (message + screenshots) Settings › Spaces opens the same theme editor; the dial became labelled Colour strength / Grain sliders and a Texture picker. Not clicked by me.

## Second pass (recording re-watched at 1 fps, plus notes sent while working)
- [x] 15. Full screen with tabs across the top: the window buttons show in their well (the recording's build had an empty well). Snapped in full screen: red, grey (minimise is off in full screen), green.
- [x] 16. Tabs across the top: the favorites row only shows when the space has favorites; with favorites it sits 7 below the bar and 7 above the page. (recording: "spacing is off … so much space") Measured without favorites: bar 12–52, page 59, sides 12. With favorites: worked out (bar 52, chips 59–83, page 90), not snapped.
- [x] 17. Theme editor: the Texture label has its own line (it was squeezed to a letter a line). (note + screenshot) Rendered.
- [x] 18. Textures you can see: Grain, Sand, Denim and Tweed as swatches; textures drawn at twice the size on Retina (at 1:1 all four looked like the same faint fuzz); Denim redrawn as a 45° twill; choosing a texture with no grain sets grain to 60%. (note: "the textures dont work") Rendered the chrome fill and the panel with each texture.
- [x] 19. The new tab page's field itself grows into the suggestions: same size, corner, icon and text position; no dimmed scrim; the caret stays after what you typed (it used to select it). (note + screenshot: "make the actual search bar have the info") Snapped before and after: icon and text in the same place to the pixel.

## Albor AI (on-device for now)
- [x] 20. Ask Albor hidden, not deleted: the address panel's Ask toggle, the top bar's Ask button and the Ask page are behind AlborFeatures.askAlbor (off). Snapped: footer shows Go only, top bar has no Ask button.
- [x] 21. Albor AI runs on Apple's on-device model; a saved local-model (Ollama) setup moves to it once; no message names Ollama. Checked: ai_config.json now apple-intelligence.
- [x] 22. The chat says what it is: "Albor AI · Runs privately on this Mac", what it can do (this page, finding on the page, tabs, selected text) and "It doesn't search the web. For that, type in the address bar." Its instructions tell it to say so and offer a search tab. Toolbar chip reads "Albor AI". Snapped. Not tried with a real question.
