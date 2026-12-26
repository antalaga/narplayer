<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/images/lockup-dark.png">
<img src="docs/images/lockup-light.png" width="362" alt="Nar Player">
</picture>
</p>

<h3 align="center">All your media, in one window.</h3>

<p align="center">A day out is not one kind of file. Neither is your player.</p>

<p align="center"><a href="https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg"><img src="docs/images/download.svg" width="300" alt="Download Nar Player for Mac"></a></p>

<p align="center">
<a href="https://github.com/antalaga/narplayer/releases/latest"><img alt="Latest version" src="https://img.shields.io/github/v/release/antalaga/narplayer?style=flat-square&label=version&color=D42A4A"></a>
<img alt="macOS 13 or later" src="https://img.shields.io/badge/macOS-13%2B-1d1d1f?style=flat-square&logo=apple&logoColor=white">
<img alt="Free" src="https://img.shields.io/badge/price-free-2E7D4F?style=flat-square">
<a href="LICENSE"><img alt="Apache 2.0 license" src="https://img.shields.io/github/license/antalaga/narplayer?style=flat-square&color=8E1B33"></a>
</p>

<p align="center"><img src="docs/images/player.png" width="640" alt="Nar Player showing a photo, with the playlist, the Adjust panel and the control bar"></p>

## Why Nar Player

A photo opens in one app, a video in another, a song in a third. Each time you go back to Finder for the next file, and your day ends up in pieces. Nar Player keeps it in one piece: open one file, and the whole folder plays in order.

<table>
<tr>
<td width="33%" valign="top">

**One window**

Photos, videos and music play one after another, in one place.

</td>
<td width="33%" valign="top">

**Nothing to learn**

Open one file. Press **→** for the next. Press **F** to fill the screen.

</td>
<td width="33%" valign="top">

**Nothing leaves your Mac**

There is no network code, no account and no analytics. It cannot send anything.

</td>
</tr>
</table>

<details>
<summary><strong>All keys</strong></summary>

| Key | Action |
| --- | --- |
| → or two-finger swipe left | Next |
| ← or two-finger swipe right | Previous |
| Scroll up / down (two fingers or wheel) | Volume up / down |
| At 100 %, push up two more times | Louder than 100 % (up to 200 %) |
| Space, or the media keys | Play or pause |
| ↑ ↓ | Jump forward or back (press again to jump further) |
| F or double-click | Full screen |
| + − 0 | Zoom in, out, whole picture |
| R / ⇧R | Rotate right / left |
| A | Adjust: rotate, straighten, auto, crop, save |
| Drag the picture | Copy the file to Finder, Mail or Messages |
| Esc | Leave full screen, close the volume, Adjust, Settings or the list |
| ⌘↑ ⌘↓ | Volume up or down |
| ⌥⌘↓ | Mute |
| ⌘⌫ | Move the file to the Trash (⌘Z puts it back) |
| ⌘S | Save the changed picture (⌘Z brings the original back) |
| ⌘C | Copy the file, or the text selected in a photo |
| ⌘I | Details of the file |
| ⇧⌘R | Show the file in Finder |
| ⌘F | Search the list |
| ⌃⌘S | Show or hide the list |
</details>

## Fixed in one click

Press **A** to open Adjust. **Straighten** makes a leaning photo stand level, judged by its lines and its people. **Auto** corrects light, contrast and colour, for photos and videos. You can also rotate and crop.

**Save** keeps the same file and the same name. The original goes to the Trash, and **⌘Z** brings it back.

**Text in a photo** can be copied. A small symbol shows in the corner when there is some: click it, then select the text. macOS reads it on your Mac.

## Bigger than the screen

In full screen, the colours at the edges of a photo go on around it and fade into light, like a TV with ambient light. Each photo comes with its own glow.

<p align="center"><img src="docs/images/glow.png" width="720" alt="Three photos in full screen, one after another: a sunset, a lake and dunes, each with its own colours glowing around it"></p>

## Install

1. Download [Narplayer.dmg](https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg).
2. Open it and drag **Narplayer.app** to **Applications**.
3. Open it. It offers once to become your default player.

See [what is new](https://github.com/antalaga/narplayer/releases/latest) in this version.

<details>
<summary><strong>If macOS warns you</strong></summary>

Apple has not notarized this free build, so macOS may say it cannot verify the app.

1. Make sure **Narplayer.app** is in **Applications**, then try to open it.
2. Open **System Settings → Privacy & Security**.
3. Scroll to **Security** and click **Open Anyway**.
4. Confirm with your password or Touch ID.

On macOS 13 and 14 you can also Control-click **Narplayer.app** in Finder and choose **Open**.

To check the download, compare its SHA-256 with `SHA256SUMS.txt` on the [Releases](https://github.com/antalaga/narplayer/releases) page: `shasum -a 256 Narplayer.dmg`.
</details>

<details>
<summary><strong>Updates</strong></summary>

Nar Player does not update itself. To update, download the new version, quit the app, replace **Narplayer.app** in Applications and open it again.
</details>

<details>
<summary><strong>Build from source</strong></summary>

You need macOS 13 or later, Xcode and Swift 6.

```sh
swift test
scripts/build-app.sh release
```

The app is written to `build/Narplayer.app`. It is universal and has an ad-hoc signature. For a faster build for your own Mac, run `NARPLAYER_ARCHS=arm64 scripts/build-app.sh release`. `Narplayer --player-smoke OUT FILE...` runs a self-test of the player, and `Narplayer --settings-shot OUT [--dark]` draws the Settings pages to images.
</details>

<details>
<summary><strong>Publish a release (maintainers)</strong></summary>

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, then commit and push.
2. Write the release text in `build/release-notes-<version>.md`.
3. Run `scripts/publish-release.sh --dry-run`, then `scripts/publish-release.sh`.

The script tests, builds and packages the app, and uploads the disk image, the zip, `Narplayer.dmg` and `SHA256SUMS.txt`. The website downloads `releases/latest/download/Narplayer.dmg`, so each release must carry it.
</details>

## Made to go with Nar

[Nar](https://github.com/antalaga/nar) converts, edits and reads files right where they are, with one wheel. Its **Open** action plays your media here.

## License

Free and open source under the [Apache License 2.0](LICENSE). See also [NOTICE](NOTICE). It uses only Apple frameworks and includes no third-party code.

<p align="center"><sub><a href="https://ozdel.eu/narplayer/">ozdel.eu/narplayer</a> · <a href="https://github.com/antalaga/narplayer/issues">Report an issue</a> · <a href="CONTRIBUTING.md">Contributing</a> · <a href="SECURITY.md">Security</a></sub></p>
