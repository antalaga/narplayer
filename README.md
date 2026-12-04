<p align="center"><img src="Resources/NarplayerIcon.png" width="128" alt="Narplayer"></p>
<h1 align="center">Narplayer</h1>
<p align="center"><strong>Photos, videos and music, one after another.</strong></p>
<p align="center">
<a href="https://github.com/antalaga/narplayer/releases/latest"><img src="https://img.shields.io/github/v/release/antalaga/narplayer?label=download" alt="Latest release"></a>
<img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon%20%26%20Intel-lightgrey" alt="macOS 13 or later, Apple Silicon and Intel">
<a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue" alt="Apache-2.0 license"></a>
</p>
<p align="center"><a href="https://github.com/antalaga/narplayer/releases/latest"><strong>Download Narplayer</strong></a> · <a href="#install">Install</a> · <a href="#privacy">Privacy</a> · <a href="https://github.com/antalaga/narplayer/issues">Report an issue</a></p>

Narplayer is a free, open-source player for the Mac. It plays a mix of photos, videos and music. Open a few files or a whole folder and move through them with the arrow keys or the scroll wheel.

Open one file and the other media in its folder come with it (not the folders above or inside it). Open a few files and only those play.

<p align="center"><img src="docs/images/player.png" width="640" alt="Narplayer showing a photo, with the control bar and the playlist button"></p>

Narplayer works on its own. It also works with [Nar](https://github.com/antalaga/nar): the **Open** action on Nar's wheel opens the selected files in Narplayer.

## What it does

- **Playlist:** search, filter by kind (photos, videos, audio), shuffle, add and remove items. Right-click an item to move its file to the Trash.
- **Songs:** cover art, five moving wave views drawn from the song's real loudness, or four views that hit with its beats (shockwave, fireworks, tunnel, glitch). Click to change the view.
- **Photos and videos:** smooth zoom and pan (pinch, ⌘-scroll, or + − 0).
- **Native:** it uses only macOS (AVFoundation). It does not convert files. A file that macOS cannot play, such as MKV, shows a short message.

## Install

1. Open the [Releases](https://github.com/antalaga/narplayer/releases) page.
2. Download `Narplayer-macOS-universal-<version>.dmg` (or the matching `.zip`). Optional: compare its SHA-256 with `SHA256SUMS.txt` on the same page. In Terminal, run `shasum -a 256 <file>`.
3. Open the DMG and drag **Narplayer.app** to **Applications**. If you used the zip, unzip it and move the app.
4. Open Narplayer. It shows an Open panel, and offers once to become your default player.

It needs macOS 13 or later, on an Apple Silicon or an Intel Mac. The Intel build has had less testing. Please [report problems](https://github.com/antalaga/narplayer/issues).

### If macOS warns you

Apple has not checked this build. macOS may say it cannot verify Narplayer. This is normal for a free app that is not in the App Store.

1. Make sure **Narplayer.app** is in **Applications**.
2. Try to open Narplayer.
3. Open **System Settings → Privacy & Security**.
4. Scroll down to **Security**.
5. Click **Open Anyway** next to Narplayer.
6. Confirm with your password or Touch ID.

On macOS 13 and 14 you can also Control-click **Narplayer.app** in Finder and choose **Open**.

## Open files

- Start Narplayer: it shows an Open panel. Choose files or folders.
- Finder: **Open With > Narplayer**, or drop files on the Dock icon.
- **Narplayer > Make Narplayer the Default Player…** makes Finder open videos, music and (if you choose) photos in Narplayer. Narplayer offers this once, on the first launch.
- **File > Open Recent** lists what you opened before.

## Keys

| Key | Action |
| --- | --- |
| → or scroll down | Next |
| ← or scroll up | Previous |
| Space | Play or pause |
| ↑ ↓ | Jump forward or back (press again to jump further) |
| F or double-click | Full screen |
| + − 0 | Zoom in, out, whole picture |
| Esc | Leave full screen, close the volume or the list |
| ⌘↑ ⌘↓ | Volume up or down |
| ⌥⌘↓ | Mute |
| ⌘⌫ | Move the file to the Trash |
| ⌘C | Copy the file (paste it in Finder, Mail or Messages) |
| ⌘I | Details of the file |
| ⇧⌘R | Show the file in Finder |
| ⌘F | Search the list |
| ⌃⌘S | Show or hide the list |

## Privacy

Narplayer plays files from your Mac. It has no account, no analytics and no network code. It does not upload or copy your files.

## Updates

Narplayer does not update itself. To update, download the new version from the Releases page, quit Narplayer, replace the old **Narplayer.app** in Applications, and open it again.

## Build from source

You need a Mac with macOS 13 or later, Xcode and Swift 6.

```sh
swift test
scripts/build-app.sh release
```

The app is written to `build/Narplayer.app`. It is universal (Apple Silicon and Intel) and has an ad-hoc signature. For a faster build for your own Mac, run `NARPLAYER_ARCHS=arm64 scripts/build-app.sh release`. To rebuild the icon, run `swift scripts/make-icon.swift`.

`Narplayer --player-smoke OUT FILE...` runs a self-test of the player with the given files and writes a report to `OUT`.

To publish a release (maintainers):

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, then commit and push.
2. Write the release text in `build/release-notes-<version>.md`.
3. Run `scripts/publish-release.sh --dry-run` to check everything, then `scripts/publish-release.sh` to publish.

The script tests, builds and packages the app, and uploads the disk image, the zip, `Narplayer.dmg` and `SHA256SUMS.txt` to a new GitHub release. The website downloads `releases/latest/download/Narplayer.dmg`, so each release must carry `Narplayer.dmg`; the script makes sure of that.

## License

Narplayer is free and open source under the **Apache License, Version 2.0**.

- [LICENSE](LICENSE)
- [NOTICE](NOTICE)

Narplayer uses only Apple frameworks and includes no third-party code.

## Help and contributing

- [Report an issue](https://github.com/antalaga/narplayer/issues)
- [Contributing guide](CONTRIBUTING.md)
- [Security policy](SECURITY.md): how to report a vulnerability in private
- [Nar](https://github.com/antalaga/nar): the file converter whose Open action uses Narplayer
