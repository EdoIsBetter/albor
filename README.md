<div align="center">
  <img width="160" height="160" src="Nook/Assets.xcassets/AlborIcon.appiconset/icon_256x256@2x.png" alt="Albor icon">
  <h1>Albor</h1>
  <p><b>A calm browser that feels like yours.</b><br>Open source, for Mac.</p>
  <p>
    <a href="https://github.com/EdoIsBetter/albor/releases/latest/download/Albor.dmg"><b>Download for Mac</b></a>
    · <a href="https://edoisbetter.github.io/albor/">Website and install steps</a>
    · <a href="https://github.com/EdoIsBetter/albor/releases">Releases</a>
  </p>
</div>

Albor is Spanish for *dawn*. It needs an Apple silicon Mac with macOS 15.5 or later.

> [!WARNING]
> **Albor is an early test version. It isn't ready for general public use.** It may have bugs, lose data or stop working. If you download it, you use it at your own risk. Keep backups, and don't rely on it for anything important.
>
> Albor comes "as is", with no warranty. As far as the law allows, its makers aren't liable for any damage or loss from using it. See sections 15 to 17 of the [licence](LICENSE).

## What it does

- **Spaces:** group your tabs by what you're doing, each with its own colours and look.
- **Tabs your way:** in the sidebar or across the top, with split view for pages side by side.
- **Ad blocking built in:** no extension needed.
- **Privacy per space:** HTTPS-only browsing and strict protection when you want them.
- **Extensions:** add them from the web stores.
- **AI if you want it:** use Albor AI on your Mac, or connect Claude, ChatGPT or Gemini with your own key.
- **Ramble:** speak, and Albor tidies what you said into text.
- **Notes and widgets:** keep notes beside the page, and put the weather and more on the new tab page.

## Installing

1. Open the downloaded file and drag Albor to Applications.
2. Open Albor. macOS says it can't check the app: click **Done**.
3. In System Settings › Privacy & Security, click **Open Anyway** next to Albor.
4. Click **Open** to confirm.

macOS asks because Albor isn't signed with a paid Apple certificate. You only do this once, and Albor updates itself from then on. The [website](https://edoisbetter.github.io/albor/) shows each step with pictures.

## Building from source

You need an Apple silicon Mac and Xcode 26 or later.

```bash
git clone https://github.com/EdoIsBetter/albor.git
cd albor
xcodebuild -downloadComponent MetalToolchain
open Nook.xcodeproj
```

Choose the `Nook` scheme, which builds Albor, and set your own Development Team under Signing & Capabilities.

Most of Albor's own code is in `App/Albor`. The shared Swift packages are in `Packages`, and design notes are in `docs/albor`.

## Security

To report a security problem, see [SECURITY.md](SECURITY.md).

## License and credits

Albor is free software under the [GNU General Public License v3.0](LICENSE). Bundled third-party code keeps its own licences.

Albor is a modified version of [Nook](https://github.com/nook-browser/Nook), © the Nook contributors, changed since November 2026. It is not affiliated with or endorsed by Nook.

Other open-source work used in Albor is credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
