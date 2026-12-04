# Contributing

Please open an issue describing the problem, your Mac, the app version and what
you expected. Small fixes can go straight to a pull request. Use small,
redistributable test files; never attach private photos, videos or music.

You need macOS 13 or later, Xcode and Swift 6. Run `swift test`. For a change to
the player, also run the self-test on a few files:

```sh
scripts/build-app.sh release
build/Narplayer.app/Contents/MacOS/Narplayer --player-smoke OUT FILE...
```

## Rules for changes

- Playback stays native: AVFoundation and ImageIO only. Do not add ffmpeg or other
  converters or third-party libraries.
- Keep the bundle identifier `com.antalaga.narplayer` and the app name. Nar finds
  Narplayer by them.
- Raise `CFBundleVersion` in `Resources/Info.plist` for each change that ships.
- One change per pull request. Features start with an issue.
