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
- Keep the bundle identifier `com.antalaga.narplayer` and the app name. Other apps find
  Narplayer by them.
- Raise `CFBundleVersion` in `Resources/Info.plist` for each change that ships.
- One change per pull request. Features start with an issue.

## Build notes

`scripts/build-app.sh release` writes a universal app with an ad-hoc signature to
`build/Narplayer.app`. `NARPLAYER_ARCHS=arm64` makes a faster build for one Mac.
`Narplayer --settings-shot OUT [--dark]` draws the Settings pages to images.

## Publish a release (maintainers)

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`,
   then commit and push.
2. Write the release text in `build/release-notes-<version>.md`.
3. Run `scripts/publish-release.sh --dry-run`, then `scripts/publish-release.sh`.

The script tests, builds and packages the app, and uploads the disk image, the zip,
`Narplayer.dmg` and `SHA256SUMS.txt`. The website downloads
`releases/latest/download/Narplayer.dmg`, so each release must carry it.
