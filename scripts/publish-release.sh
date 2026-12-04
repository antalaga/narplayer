#!/bin/zsh
# Tests, builds, packages and publishes a Narplayer release on GitHub, in one step.
# Usage: scripts/publish-release.sh [--dry-run] [NOTES_FILE]
#   NOTES_FILE: the release text (Markdown). Default: build/release-notes-<version>.md.
#   --dry-run: do every step and check, but do not publish. Problems with the repository or the
#              version are reported as warnings, and the dry run goes on.
# The version comes from CFBundleShortVersionString in Resources/Info.plist. Raise it (and
# CFBundleVersion) and commit and push that change first. The script stops when:
#   - the work tree has changes, the branch is not main, or main is not pushed to origin;
#   - a release or tag for this version already exists;
#   - the tests fail, or the app is not universal and correctly signed;
#   - a release file is missing. The website (ozdel.eu/narplayer) links to
#     releases/latest/download/Narplayer.dmg, so each release must carry Narplayer.dmg.
# Needs the GitHub CLI (gh), signed in with push access to the repository.
set -euo pipefail
cd "${0:A:h:h}"
repo=antalaga/narplayer
dry=false
notes=""
for argument in "$@"; do
  case "$argument" in
    --dry-run) dry=true ;;
    -*) print -u2 "Unknown option: $argument"; exit 1 ;;
    *) notes=$argument ;;
  esac
done
fail() { print -u2 "Stopped: $1"; exit 1; }
step() { print "\n== $1" }
# A repository problem stops a real release. A dry run reports it and goes on.
problems=0
check() { if $dry; then print -u2 "Warning: $1";problems=$((problems+1)); else fail "$1"; fi }

version=$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw -o - Resources/Info.plist)
tag="v$version"
notes=${notes:-"build/release-notes-$version.md"}
print "Narplayer $version (build $build), tag $tag"

step "Check the repository"
command -v gh >/dev/null || fail "the GitHub CLI (gh) is not installed."
[[ -f "$notes" ]] || fail "no release notes at $notes. Write them first, or give the file as an argument."
[[ "$(git branch --show-current)" == main ]] || check "the branch is not main."
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || check "the work tree has changes. Commit them first."
git fetch -q origin main
commit=$(git rev-parse HEAD)
[[ "$commit" == "$(git rev-parse origin/main)" ]] || check "main is not the same as origin/main. Push (or pull) first."
if gh release view "$tag" -R "$repo" >/dev/null 2>&1; then check "release $tag already exists. Raise the version in Resources/Info.plist."; fi
if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1; then check "tag $tag already exists on GitHub."; fi
latest=$(gh release view -R "$repo" --json tagName -q .tagName 2>/dev/null || print none)
print "Commit ${commit[1,7]}. Latest release now: $latest"

step "Run the tests"
mkdir -p build;log=build/publish-release.log
swift test >"$log" 2>&1 || { tail -30 "$log";fail "the tests failed. The full output is in $log."; }
grep -E "Executed [0-9]+ tests" "$log" | tail -1

step "Build the universal app"
NARPLAYER_ARCHS="arm64 x86_64" scripts/build-app.sh release >"$log" 2>&1 || { tail -30 "$log";fail "the build failed. The full output is in $log."; }
print "OK. $(lipo -archs build/Narplayer.app/Contents/MacOS/Narplayer)"
built=$(plutil -extract CFBundleShortVersionString raw -o - build/Narplayer.app/Contents/Info.plist)
[[ "$built" == "$version" ]] || fail "the built app is version $built, not $version."

step "Package"
# A dry run packages into its own folder, so it never replaces the files of a published release.
if $dry; then out="build/dry-run-$version"; else out="build/release-$version"; fi
RELEASE_OUT="$out" scripts/package-release.sh >"$log" 2>&1 || { tail -30 "$log";fail "packaging failed. The full output is in $log."; }
files=("$out/Narplayer-macOS-universal-$version.dmg" "$out/Narplayer-macOS-universal-$version.zip" "$out/Narplayer.dmg" "$out/SHA256SUMS.txt")
for file in $files; do [[ -s "$file" ]] || fail "missing release file: $file"; done
cmp -s "$out/Narplayer.dmg" "$out/Narplayer-macOS-universal-$version.dmg" || fail "Narplayer.dmg is not the same as the versioned disk image."
ls -l $files | awk '{print $5, $NF}'

if $dry; then
  step "Dry run: nothing published"
  (( problems == 0 )) || print -u2 "$problems warning(s) above. A real release stops at them."
  print "Files are in $out. A real run packages into build/release-$version and then runs:"
  print "gh release create $tag -R $repo --target $commit --title 'Narplayer $version' --notes-file $notes --latest ${files[*]//dry-run-/release-}"
  exit 0
fi

step "Publish $tag on GitHub"
gh release create "$tag" -R "$repo" --target "$commit" --title "Narplayer $version" --notes-file "$notes" --latest $files

step "Check the website download link"
expected=$(stat -f %z "$out/Narplayer.dmg")
for attempt in {1..10}; do
  now=$(gh release view -R "$repo" --json tagName -q .tagName 2>/dev/null || true)
  size=$(curl -sIL "https://github.com/$repo/releases/latest/download/Narplayer.dmg" | awk 'tolower($1)=="content-length:"{v=$2} END{gsub(/\r/,"",v);print v}')
  if [[ "$now" == "$tag" && "$size" == "$expected" ]]; then
    print "OK. releases/latest/download/Narplayer.dmg now gives $tag ($size bytes)."
    print "https://github.com/$repo/releases/tag/$tag"
    exit 0
  fi
  sleep 3
done
fail "published, but the latest download link does not give $tag yet (latest: ${now:-?}, size: ${size:-?}). Check the release page."
