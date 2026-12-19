<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/images/lockup-dark.png">
<img src="docs/images/lockup-light.png" width="362" alt="Nar Player">
</picture>
</p>

<h3 align="center">All your media, in one window.</h3>

<p align="center">Photos, videos and music play one after another.<br>Open one file, and the rest of the folder follows.</p>

<p align="center"><a href="https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg"><strong>Download for Mac</strong></a> · <a href="https://ozdel.eu/narplayer/">Website</a> · <a href="#install">Install</a> · <a href="#nothing-leaves-your-mac">Privacy</a></p>

<p align="center"><sub>Free and open source · macOS 13 or later · Apple Silicon and Intel</sub></p>

<p align="center"><img src="docs/images/player.png" width="640" alt="Nar Player showing a photo, with the control bar and the playlist button"></p>

## A day out is not one kind of file.

A photo opens in one app, a video in another, a song in a third. Each time you go back to Finder for the next file, and your day ends up in pieces.

Nar Player opens them all in the same window. Open one file, and the whole folder plays in order.

## Made for a mixed folder

- **Photos:** smooth zoom and pan, from the whole picture to the detail.
- **Videos:** play, jump and go full screen. No extra downloads.
- **Music:** cover art, and nine views that move with the song.
- **Playlist:** search, filter and shuffle, when you want to.
- **Full screen:** the colours at the picture's edges go on around it, like a TV with ambient light. Or choose white or black.
- **Settings (⌘,):** one page each for photos, music and videos: the full-screen background, glass, the song view and colours, and what happens at the end of a video or song.

Open one file and the other media in its folder come with it. Open a few files and only those play. Open a folder and all its media play, also in its subfolders.

## Nothing to learn

If you know the arrow keys, you know Nar Player.

1. Open one file.
2. Press **→** for the next one, or swipe left with two fingers.
3. Press **F** to fill the screen.

<details>
<summary><strong>All keys</strong></summary>

| Key | Action |
| --- | --- |
| → or two-finger swipe left | Next |
| ← or two-finger swipe right | Previous |
| Scroll up / down (two fingers or wheel) | Volume up / down |
| At 100 %, push up two more times | Louder than 100 % (up to 200 %) |
| Space | Play or pause |
| ↑ ↓ | Jump forward or back (press again to jump further) |
| F or double-click | Full screen |
| + − 0 | Zoom in, out, whole picture |
| Esc | Leave full screen, close the volume or the list |
| ⌘↑ ⌘↓ | Volume up or down |
| ⌥⌘↓ | Mute |
| ⌘⌫ | Move the file to the Trash |
| ⌘C | Copy the file |
| ⌘I | Details of the file |
| ⇧⌘R | Show the file in Finder |
| ⌘F | Search the list |
| ⌃⌘S | Show or hide the list |
</details>

## Nothing leaves your Mac

- **No network code.** It cannot send anything.
- **No account. No analytics.**
- **Built only on macOS.** Playback uses AVFoundation. Nothing extra to install. A file that macOS cannot play, such as MKV, shows a short message.

## Install

1. Download [Narplayer.dmg](https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg).
2. Open it and drag **Narplayer.app** to **Applications**.
3. Open it. It shows an Open panel, and offers once to become your default player.

You can also open files with **Open With › Narplayer** in Finder, by dropping them on the Dock icon, or from **File › Open Recent**.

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

## Build from source

You need macOS 13 or later, Xcode and Swift 6.

```sh
swift test
scripts/build-app.sh release
```

The app is written to `build/Narplayer.app`. It is universal and has an ad-hoc signature. For a faster build for your own Mac, run `NARPLAYER_ARCHS=arm64 scripts/build-app.sh release`. `Narplayer --player-smoke OUT FILE...` runs a self-test of the player, and `Narplayer --settings-shot OUT` draws the Settings pages to images.

<details>
<summary><strong>Publish a release (maintainers)</strong></summary>

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, then commit and push.
2. Write the release text in `build/release-notes-<version>.md`.
3. Run `scripts/publish-release.sh --dry-run`, then `scripts/publish-release.sh`.

The script tests, builds and packages the app, and uploads the disk image, the zip, `Narplayer.dmg` and `SHA256SUMS.txt`. The website downloads `releases/latest/download/Narplayer.dmg`, so each release must carry it.
</details>

## License

Free and open source under the [Apache License 2.0](LICENSE). See also [NOTICE](NOTICE). It uses only Apple frameworks and includes no third-party code.

<p align="center"><sub><a href="https://ozdel.eu/narplayer/">ozdel.eu/narplayer</a> · <a href="https://github.com/antalaga/narplayer/issues">Report an issue</a> · <a href="CONTRIBUTING.md">Contributing</a> · <a href="SECURITY.md">Security</a></sub></p>
