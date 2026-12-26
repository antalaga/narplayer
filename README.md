<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/images/lockup-dark.png">
<img src="docs/images/lockup-light.png" width="300" alt="Nar Player">
</picture>
</p>

<h1 align="center">Photos, videos and music.<br>One beautiful window.</h1>

<p align="center">Open one file, and the whole folder follows.<br>A fast, quiet player for the Mac, with nothing to set up and nothing to learn.</p>

<p align="center"><a href="https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg"><img src="docs/images/download.svg" width="230" alt="Download Nar Player for Mac"></a></p>

<p align="center"><sub>Free and open source · macOS 13 or later · 4 MB</sub><br><a href="https://ozdel.eu/narplayer/"><strong>Try it in your browser</strong></a></p>

<p align="center"><img src="docs/images/hero.webp" width="860" alt="Nar Player showing a photo of mountains at sunset, with the playlist of the folder open at the side"></p>

## One folder. One player.

On a Mac, a photo opens in one app, a video in another and a song in a third. Nar Player shows them all, one after another, in the same window with the same controls. Press **→** for the next file. That is all you need to know.

<p align="center">
<img src="docs/images/photo.webp" width="32%" alt="A photo in Nar Player">
<img src="docs/images/video.webp" width="32%" alt="A video in Nar Player, with its time line in the control bar">
<img src="docs/images/music.webp" width="32%" alt="A song in Nar Player, shown as a glass crystal that moves with the music">
</p>

## Good photos, one click away

**Straighten** levels a crooked photo. **Auto** brings back its light and colour, and works on videos too. **Save** keeps the same file name. The original goes to the Trash, and **⌘Z** brings it back.

<table>
<tr>
<td width="50%" align="center"><img src="docs/images/before.webp" alt="A dull photo of the sea with a crooked horizon"><br><strong>Before</strong></td>
<td width="50%" align="center"><img src="docs/images/after.webp" alt="The same photo with a level horizon and clear light and colour"><br><strong>After</strong></td>
</tr>
</table>

## Copy the text in a photo

A Wi-Fi password, an address, a line from a page: click the small symbol on the photo, select the text and copy it. Your Mac reads it by itself, so nothing is sent anywhere.

<p align="center"><img src="docs/images/text.webp" width="640" alt="A photo of a café sign in Nar Player. The Wi-Fi password on the sign is selected, ready to copy"></p>

## Music you can watch

Fourteen scenes move with your song. Click the picture to change the scene, or show the album cover instead.

<p align="center">
<img src="docs/images/scene-aurora.webp" width="32%" alt="The Aurora scene: soft ribbons of green light">
<img src="docs/images/scene-horizon.webp" width="32%" alt="The Horizon scene: hills and a low sun over a lake">
<img src="docs/images/scene-songmap.webp" width="32%" alt="The Song Map scene: the whole song drawn as a circle">
</p>

## Full screen, without black bars

Press **F**. The colours of the photo or video flow past its edges and fill the screen with a soft glow of their own.

<p align="center"><img src="docs/images/fullscreen.webp" width="760" alt="A tall photo in full screen. Its colours continue as a soft glow on both sides"></p>

## Private and light

- **Nothing leaves your Mac.** The app has no network code, no account and no tracking.
- **Small and native.** It is a 4 MB download, built only with Apple's own frameworks.
- **Your files stay where they are.** There is no library and no import.

## Install

1. [Download Nar Player](https://github.com/antalaga/narplayer/releases/latest/download/Narplayer.dmg), open the file and drag **Narplayer** to **Applications**.
2. Open it. The first time, macOS says that it cannot check the app. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
3. Open any photo, video or song.

macOS shows this message because the app is not registered with Apple, which costs a yearly fee. The complete source code is here for anyone to read.

<details>
<summary><strong>Keyboard and trackpad</strong></summary>
<br>

| Keys | What they do |
| --- | --- |
| **→** **←** or a two-finger swipe | Next, previous |
| **Space** | Play or pause |
| **↑** **↓** | Jump forward or back |
| **F** or a double-click | Full screen |
| Scroll up or down | Volume. At 100 %, push up two more times to go up to 200 % |
| **+** **−** **0** | Zoom in, zoom out, whole picture |
| **A** | Adjust: rotate, straighten, auto, crop, save |
| **R** **⇧R** | Rotate right, rotate left |
| **⌘S** | Save the changed picture |
| **⌘C** | Copy the file, or the text selected in a photo |
| **⌘⌫** | Move the file to the Trash |
| **⌘Z** | Undo a save or a move to the Trash |
| **⌃⌘S** **⌘F** | Show the playlist, search it |
| **⌘I** **⇧⌘R** | Details of the file, show it in Finder |
| **⌥⌘↓** | Mute |
| **Esc** | One step back |
| Drag the picture | Copy the file to Finder, Mail or Messages |

</details>

<details>
<summary><strong>Files it opens</strong></summary>
<br>

- **Photos:** JPEG, PNG, HEIC, WebP, AVIF, TIFF, BMP, GIF, SVG
- **Videos:** MP4, MOV, M4V
- **Music:** MP3, M4A, AAC, FLAC, WAV, AIFF

Nar Player plays what macOS itself can play. Other videos, such as MKV or AVI, usually do not play.

</details>

<details>
<summary><strong>Updates and safety</strong></summary>
<br>

Nar Player never goes online, so it does not update itself. To update, [download the new version](https://github.com/antalaga/narplayer/releases/latest), quit the app and replace it in **Applications**.

To check a download, compare the result of `shasum -a 256 Narplayer.dmg` with `SHA256SUMS.txt` on the [Releases](https://github.com/antalaga/narplayer/releases) page.

</details>

<details>
<summary><strong>Build from source</strong></summary>
<br>

You need macOS 13 or later, Xcode and Swift 6.

```sh
swift test
scripts/build-app.sh release
```

The app is written to `build/Narplayer.app`. [CONTRIBUTING](CONTRIBUTING.md) has the rest.

</details>

## Goes well with Nar

[Nar](https://github.com/antalaga/nar) converts, edits and reads files right where they are, with one wheel. Its **Open** action plays your media in Nar Player.

<br>

<p align="center"><sub><a href="https://ozdel.eu/narplayer/">Website</a> · <a href="https://github.com/antalaga/narplayer/releases">Releases</a> · <a href="https://github.com/antalaga/narplayer/issues">Report a problem</a> · <a href="CONTRIBUTING.md">Contributing</a> · <a href="SECURITY.md">Security</a><br>Free under the <a href="LICENSE">Apache License 2.0</a>. No third-party code. See <a href="NOTICE">NOTICE</a>.</sub></p>
