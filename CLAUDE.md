# Narplayer: working rules for Claude

Narplayer is a native macOS media player (photos, videos, music). Work on branch `main`. Remote `origin` is the owner's repo.

## How it fits with Nar

- Nar (`../Nar`) does not contain a player. Its wheel **Open** action opens files in Narplayer by bundle identifier `local.narplayer.app`.
- Nar's build (`../Nar/scripts/build-app.sh`) runs this repo's `scripts/build-app.sh` and puts a zip of `Narplayer.app` inside `Nar.app`. Nar installs it from Welcome or Set up tools.
- Keep the bundle identifier and the app name. Nar depends on them.
- Raise `CFBundleVersion` in `Resources/Info.plist` for each change that ships. Nar compares it with the installed copy to offer an update.

## Rules

- Playback is native only (AVFoundation). Do not add ffmpeg or other converters unless the owner asks.
- Tests are quick: `swift test`. For UI changes also run the self-test: `build/Narplayer.app/Contents/MacOS/Narplayer --player-smoke OUT FILE...`.
- Build: `scripts/build-app.sh release`.
- Use short, simple sentences (Simplified Technical English).
- Ask before installing anything, deleting files, or pushing to GitHub. Ask before each commit unless told to commit and push.
