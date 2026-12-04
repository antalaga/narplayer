#!/bin/zsh
# Builds build/Narplayer.app, universal (Apple Silicon and Intel), with an ad-hoc signature.
# Usage: scripts/build-app.sh [release|debug]
# NARPLAYER_APP_OUTPUT sets another output path.
# NARPLAYER_ARCHS picks the processors (default: arm64 x86_64), e.g. NARPLAYER_ARCHS=arm64 for a quick build.
set -euo pipefail
cd "${0:A:h:h}"
configuration=${1:-release}
# Release binaries do not embed the builder's home-directory/source paths.
architectures=(${=NARPLAYER_ARCHS:-arm64 x86_64})
architecture_flags=()
for architecture in $architectures; do
  [[ "$architecture" == arm64 || "$architecture" == x86_64 ]] || { print -u2 "NARPLAYER_ARCHS accepts only arm64 and x86_64"; exit 1; }
  architecture_flags+=(--arch "$architecture")
done
swift build -c "$configuration" --product Narplayer $architecture_flags -Xswiftc -file-prefix-map -Xswiftc "$PWD=/narplayer" -Xswiftc -file-compilation-dir -Xswiftc /narplayer
binary_dir=$(swift build -c "$configuration" --product Narplayer $architecture_flags --show-bin-path)
application=${NARPLAYER_APP_OUTPUT:-"$PWD/build/Narplayer.app"}
if [[ -f "$application/Contents/Info.plist" ]]; then
  existing=$(plutil -extract CFBundleIdentifier raw -o - "$application/Contents/Info.plist")
  # com.antalaga.narplayer is the identifier; local.narplayer.app is the old placeholder from before 1.1.0.
  if [[ "$existing" != com.antalaga.narplayer && "$existing" != local.narplayer.app ]]; then print -u2 "Refusing to overwrite a different application at $application"; exit 1; fi
  rm -rf "$application"
fi
mkdir -p "$application/Contents/MacOS" "$application/Contents/Resources"
cp "$binary_dir/Narplayer" "$application/Contents/MacOS/Narplayer"
if [[ "$configuration" == release ]]; then /usr/bin/strip -S "$application/Contents/MacOS/Narplayer"; fi
cp Resources/Info.plist "$application/Contents/Info.plist"
cp Resources/NarplayerIcon.icns "$application/Contents/Resources/NarplayerIcon.icns"
cp LICENSE NOTICE "$application/Contents/Resources/"
codesign --force --sign - --options 0 --timestamp=none "$application"
codesign --verify --deep --strict "$application"
print "$application"
