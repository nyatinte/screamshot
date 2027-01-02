<p align="center">
  <img src="assets/readme/en/hero.webp" alt="Screamshot. Screenshots so good you'll scream. Screenshots and annotation for macOS" width="100%">
</p>

<p align="center"><a href="README.md">日本語</a> ・ <b>English</b></p>

<p align="center">
  <a href="https://github.com/nyatinte/screamshot/releases/latest"><img src="https://img.shields.io/badge/Download-DMG-C8102E?style=for-the-badge&logo=apple&logoColor=white" alt="Download the DMG"></a>
  <img src="https://img.shields.io/badge/version-0.2.0-E8712B?style=for-the-badge" alt="0.2.0">
  <img src="https://img.shields.io/badge/macOS-15.2%2B-7A1020?style=for-the-badge" alt="macOS 15.2 or later">
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-3B2A55?style=for-the-badge" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Windows_x64-experimental-4A5568?style=for-the-badge" alt="Windows x64 experimental">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2E7D5B?style=for-the-badge" alt="MIT License"></a>
</p>

<p align="center">
  <a href="https://x.com/nyatinte/status/2137388403176198581"><img src="assets/readme/movie.webp" alt="Cutting a penguin out of a picture and turning it into a sticker" width="82%"></a>
  <br>
  <a href="https://x.com/nyatinte/status/2137388403176198581"><b>▶ Watch the video on X</b></a>
</p>

> [!NOTE]
> The app's interface is in Japanese.

## Features

<img src="assets/readme/en/sticker.webp" alt="Stickers" width="100%">

**Stickers** · Cut out the subject and add an outline in one click.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/en/capture.webp" alt="Capture"><br><b>Capture</b> · Full screen, area or window.</td>
    <td width="50%"><img src="assets/readme/en/scroll.webp" alt="Scroll"><br><b>Scroll</b> · Long pages, stitched into one image.</td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/readme/en/annotate.webp" alt="Annotate"><br><b>Annotate</b> · Every mark stays editable.</td>
    <td width="50%"><img src="assets/readme/en/hide.webp" alt="Hide"><br><b>Hide</b> · Pixelate or blur private details.</td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/readme/en/read.webp" alt="Read"><br><b>Read</b> · Text and QR codes, copied as text.</td>
    <td width="50%"><img src="assets/readme/en/finish.webp" alt="Finish"><br><b>Finish</b> · Backdrop, corners, shadow. PNG, JPEG, WebP.</td>
  </tr>
</table>

## Screens

<table>
  <tr>
    <td width="50%"><img src="assets/readme/inspector.webp" alt="The editor, with arrow weight and color in the right panel"></td>
    <td width="50%"><img src="assets/readme/optimize.webp" alt="Output settings, comparing size and quality before copying or exporting"></td>
  </tr>
  <tr>
    <td align="center">Editor</td>
    <td align="center">Output settings</td>
  </tr>
</table>

## Shortcuts

| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>3</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>4</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>5</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>6</kbd> |
|:---:|:---:|:---:|:---:|
| Full screen | Area | Window | Scrolling |

All four can be changed (`Ctrl` + `Shift` + `3`–`6` on Windows). Open **設定 → ホットキー** (Settings → Hotkeys) and press the keys you want, or clear the ones you don't use. Settings also covers the save folder, file name, image format and what happens after a capture.

## Install

1. [Download the DMG](https://github.com/nyatinte/screamshot/releases/latest) and drag Screamshot into Applications.
2. macOS blocks the first launch. Choose **System Settings → Privacy & Security → Open Anyway**.
3. On the same page, turn on Screamshot under **Screen Recording**, then reopen it.

Screamshot waits in the background. Click its Dock icon to open the launcher.

<details>
<summary>Windows x64 (experimental)</summary>

Windows x64 support is experimental. It runs as a single `Screamshot.exe` binary in the system tray (unsigned, so Windows SmartScreen requires **More info → Run anyway** on first launch). See the [Windows section in the reference](docs/reference.md#windows) for platform differences.

To build from source on Windows x64, install [Blood](https://github.com/anomalyco/blood) 0.0.30 and run:

```powershell
git clone https://github.com/nyatinte/screamshot.git
cd screamshot
blood build --release -o dist\Screamshot.exe
```

</details>

<details>
<summary>Build from source (macOS)</summary>

Requires Xcode Command Line Tools and [Blood](https://github.com/anomalyco/blood) 0.0.30.

```sh
git clone https://github.com/nyatinte/screamshot.git && cd screamshot
scripts/lib/setup-signing.sh
scripts/install-app.sh
```

</details>

## CLI and URLs

Scripts and AI agents can capture, edit and read text too.

```sh
/Applications/Screamshot.app/Contents/MacOS/screamshot --request - <<'JSON'
{"source":{"kind":"window","selector":{"app":"TextEdit"},"background":{"mode":"gradient","preset":"ocean"}},"output":{"path":"/tmp/framed.png"}}
JSON

open 'screamshot://grab/area?then=copy,save'
```

Run `screamshot --help` for every field. The [reference](docs/reference.md) for annotations, settings and URLs is in Japanese.

---

<p align="center">
  Made by <a href="https://github.com/nyatinte">NakamuraTakumi (@nyatinte)</a> ・ <a href="https://x.com/nyatinte">X</a> ・ <a href="https://nyatinte.pages.dev">Web</a>
  <br>
  <sub>Code under the <a href="LICENSE">MIT License</a>. The icon and penguin artwork are not covered and may not be used without permission ・ <a href="docs/credits.md">Credits</a> ・ <a href="CONTRIBUTING.md#english">Contributing</a> ・ Inspired by <a href="https://shottr.cc/">Shottr</a></sub>
</p>
