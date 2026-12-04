#!/bin/zsh
# Packages build/Narplayer.app as a zip and a disk image, with checksums.
# Usage: scripts/package-release.sh   (run scripts/build-app.sh release first)
# Output: build/release-<version>/ with Narplayer-macOS-universal-<version>.{zip,dmg}, an unversioned
# Narplayer.dmg (the website links to it as releases/latest/download/Narplayer.dmg), and SHA256SUMS.txt.
# RELEASE_OUT sets another output folder.
set -euo pipefail
cd "${0:A:h:h}"
app=build/Narplayer.app
[[ -f "$app/Contents/Info.plist" ]] || { print -u2 "Build first: scripts/build-app.sh release"; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
lipo -info "$app/Contents/MacOS/Narplayer" | grep -q arm64 || { print -u2 "The app has no Apple Silicon code."; exit 1; }
lipo -info "$app/Contents/MacOS/Narplayer" | grep -q x86_64 || { print -u2 "The app has no Intel code."; exit 1; }
codesign --verify --deep --strict "$app"
out=${RELEASE_OUT:-"build/release-$version"}
rm -rf "$out"; mkdir -p "$out"
name="Narplayer-macOS-universal-$version"
# Zip without Finder or extended-attribute metadata.
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$out/$name.zip"
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
ditto --norsrc --noextattr --noqtn "$app" "$stage/Narplayer.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname Narplayer -srcfolder "$stage" -ov -format UDZO "$out/$name.dmg" >/dev/null
cp "$out/$name.dmg" "$out/Narplayer.dmg"
(cd "$out" && shasum -a 256 "$name.zip" "$name.dmg" Narplayer.dmg > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
print "$out"
