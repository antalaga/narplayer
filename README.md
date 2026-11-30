<p align="center"><img src="Resources/NarplayerIcon.png" width="128" alt="Narplayer"></p>
<h1 align="center">Narplayer</h1>
<p align="center">Photos, videos and music, one after another.</p>

Narplayer is a native macOS player for a mix of photos, videos and music. Open a few files or a whole folder and move through them with the arrow keys or the scroll wheel. Open one file and the other media in its folder come with it (not the folders above or inside it). Open a few files and only those play.

- **Playlist:** search, filter by kind (photos, videos, audio), shuffle, add and remove items. Right-click an item to move its file to the Trash.
- **Songs:** cover art, five moving wave views drawn from the song's real loudness, or four views that hit with its beats (shockwave, fireworks, tunnel, glitch). Click to change the view.
- **Photos and videos:** smooth zoom and pan (pinch, ⌘-scroll, or + − 0).
- **Native:** it uses only macOS (AVFoundation). It does not convert files. A file that macOS cannot play, such as MKV, shows a short message.

Narplayer works on its own. [Nar](https://github.com/antalaga/nar) uses it as its media player: the **Open** action on Nar's wheel opens the files in Narplayer. Nar includes a copy and installs it from its Welcome page or from Set up tools.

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

## Build

For macOS 13+ on Apple Silicon, with Xcode/Swift 6.

```sh
swift test
scripts/build-app.sh release
```

The app is written to `build/Narplayer.app` with an ad-hoc signature. To rebuild the icon, run `swift scripts/make-icon.swift`.

`Narplayer --player-smoke OUT FILE...` runs a self-test of the player with the given files and writes a report to `OUT`.
