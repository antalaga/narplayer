# Narplayer: working rules for Claude

Narplayer is a native macOS media player (photos, videos, music). Work on branch `main`. Remote `origin` is the owner's repo.

## How it fits with Nar

- Nar (`../Nar`) does not contain or install Narplayer. Its wheel **Open** action opens files in Narplayer when it is installed, and Settings › Tools links to this repository.
- Nar finds Narplayer by bundle identifier `com.antalaga.narplayer`. It still accepts the old placeholder `local.narplayer.app`. Keep the identifier and the app name; Nar depends on them.
- Raise `CFBundleVersion` in `Resources/Info.plist` for each change that ships.
- Narplayer is open source under Apache-2.0. `LICENSE` and `NOTICE` stay in the repo, and `scripts/build-app.sh` copies them into the app. Releases are universal (Apple Silicon and Intel) and not notarized; there is no paid Apple Developer account.

## Rules

- Playback is native only (AVFoundation). Do not add ffmpeg or other converters unless the owner asks.
- Test only the features you changed. Do not test or write tests for features you did not change; the owner wants to move quickly.
- Unit tests for one feature: `swift test --filter NAME`. The full self-test (`build/Narplayer.app/Contents/MacOS/Narplayer --player-smoke OUT FILE...`) walks through every feature: run it only when a change touches most of the player, or before a release.
- Build: `scripts/build-app.sh release` (universal). `NARPLAYER_ARCHS=arm64` makes a faster build for this Mac.
- Release: `scripts/publish-release.sh [--dry-run]`. It needs the version raised and pushed, and notes in `build/release-notes-<version>.md`. Do not upload release files by hand: ozdel.eu/narplayer links to `releases/latest/download/Narplayer.dmg`, and the script makes sure each release has it.
- Logo (owner, 2026-12-26): the open pomegranate with uneven seeds, an open crown and a cream play sign. Sources: `Resources/NarplayerIcon.svg`, `NarplayerIconSmall.svg` (32 pixels and less) and `NarplayerMark.svg` (no tile). Run `swift scripts/make-icon.swift` after a change.
- Use short, simple sentences (Simplified Technical English).
- Ask before installing anything, deleting files, or pushing to GitHub. Ask before each commit unless told to commit and push.
