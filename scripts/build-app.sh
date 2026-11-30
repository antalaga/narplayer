#!/bin/zsh
# Builds build/Narplayer.app with an ad-hoc signature.
# Usage: scripts/build-app.sh [release|debug]
# NARPLAYER_APP_OUTPUT sets another output path (Nar's build uses this to embed Narplayer).
set -euo pipefail
cd "${0:A:h:h}"
configuration=${1:-release}
# Release binaries do not embed the builder's home-directory/source paths.
swift build -c "$configuration" --product Narplayer -Xswiftc -file-prefix-map -Xswiftc "$PWD=/narplayer" -Xswiftc -file-compilation-dir -Xswiftc /narplayer
binary_dir=$(swift build -c "$configuration" --show-bin-path)
application=${NARPLAYER_APP_OUTPUT:-"$PWD/build/Narplayer.app"}
if [[ -f "$application/Contents/Info.plist" ]]; then
  existing=$(plutil -extract CFBundleIdentifier raw -o - "$application/Contents/Info.plist")
  if [[ "$existing" != local.narplayer.app ]]; then print -u2 "Refusing to overwrite a different application at $application"; exit 1; fi
  rm -rf "$application"
fi
mkdir -p "$application/Contents/MacOS" "$application/Contents/Resources"
cp "$binary_dir/Narplayer" "$application/Contents/MacOS/Narplayer"
if [[ "$configuration" == release ]]; then /usr/bin/strip -S "$application/Contents/MacOS/Narplayer"; fi
cp Resources/Info.plist "$application/Contents/Info.plist"
cp Resources/NarplayerIcon.icns "$application/Contents/Resources/NarplayerIcon.icns"
codesign --force --sign - --options 0 --timestamp=none "$application"
codesign --verify --deep --strict "$application"
print "$application"
