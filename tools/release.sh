#!/bin/bash
# Makes a release in dist/VERSION/: tests, Developer ID signature with hardened runtime,
# notarised and stapled app, the updater's ZIP and manifest, then a branded, notarised and
# stapled disk image. Publishes nothing: try the image, then run tools/publish.sh.
#   F509BAR_NOTARY_PROFILE  notarytool keychain profile (default Browsium; same team)
#   F509BAR_DMG_SKILL       make-dmg.sh of the mac-dmg skill
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "FAILED: $*" >&2; exit 1; }
team=42SSLNY3WS
version=$(tr -d '[:space:]' < VERSION)
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || fail "odd VERSION: $version"
profile="${F509BAR_NOTARY_PROFILE:-Browsium}"
skill="${F509BAR_DMG_SKILL:-$HOME/.claude/plugins/cache/salesas-skills/mac-dmg/1.1.4/skills/mac-dmg/scripts/make-dmg.sh}"
[[ -x "$skill" ]] || fail "mac-dmg 1.1.4 is not installed at $skill"
identity=$(security find-identity -v -p codesigning | sed -n "s/.*\"\(Developer ID Application: .*($team)\)\"/\1/p" | head -1)
[[ -n "$identity" ]] || fail "no Developer ID Application identity for team $team"
if git rev-parse --git-dir >/dev/null 2>&1 && [[ -n "$(git status --porcelain)" ]]; then fail "commit your changes first"; fi

tools/test.sh
SIGN_ID="$identity" tools/build.sh
app="build/F509 Bar.app"; out="dist/$version"; dmg="$out/f509-bar-$version.dmg"
[[ -z "$(codesign -d --entitlements - --xml "$app" 2>/dev/null)" ]] || fail "unexpected entitlements"
rm -rf "$out"; mkdir -p "$out"

echo "Notarising the app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$out/notarize.zip"
xcrun notarytool submit "$out/notarize.zip" --keychain-profile "$profile" --wait | tee "$out/notary.txt"
grep -q "status: Accepted" "$out/notary.txt" || fail "Apple did not accept the app"
rm "$out/notarize.zip" "$out/notary.txt"
xcrun stapler staple "$app"

# The updater's archive. ditto keeps the symlinks and attributes the signature covers.
ditto -c -k --keepParent "$app" "$out/f509-bar-$version.zip"

echo "Building the disk image"
"$skill" --app "$app" --out "$out" --sign keep --image-identity "$identity" --notary-profile "$profile" \
  --accent "#129E8F" --secondary "#0A385C" --font system \
  --subtitle "Drag F509 Bar into your Applications folder" \
  --footer "Signal, battery and data for your F509, in the menu bar."
built=$(ls "$out"/*.dmg | head -1); [[ "$built" == "$dmg" ]] || mv "$built" "$dmg"

echo "Checking the finished image"
spctl -a -t open --context context:primary-signature -v "$dmg" 2>&1 | grep -q "Notarized Developer ID" || fail "image is not notarised"
xcrun stapler validate "$dmg" >/dev/null || fail "image is not stapled"
mnt=$(mktemp -d); trap 'hdiutil detach "$mnt" -quiet 2>/dev/null || true; rmdir "$mnt" 2>/dev/null || true' EXIT
hdiutil attach "$dmg" -nobrowse -readonly -quiet -mountpoint "$mnt"
inner="$mnt/F509 Bar.app"
codesign --verify --deep --strict "$inner" || fail "app signature"
xcrun stapler validate "$inner" >/dev/null || fail "app inside is not stapled"
spctl -a -t exec -vv "$inner" 2>&1 | grep -q "source=Notarized Developer ID" || fail "Gatekeeper rejects the app"
[[ -f "$mnt/.DS_Store" && -d "$mnt/.background" ]] || fail "image window is not styled"
if grep -raqE '/Users/[a-z]|PRIVATE KEY' "$inner"; then fail "the app contains a path or key from this Mac"; fi
base="https://dl.salesas.com/f509-bar/$version/f509-bar-$version"
notes=$(tr -d '\n' < RELEASE_NOTES)
.build/checkouts/UpdateKit/scripts/publish-update.sh --version "$version" --dmg-url "$base.dmg" \
  --zip "$out/f509-bar-$version.zip" --zip-url "$base.zip" --min-macos 15.0 --notes "$notes" --output "$out/appcast.json"
echo "Release ready: $dmg"
shasum -a 256 "$dmg"
