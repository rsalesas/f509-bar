#!/bin/bash
# Publishes the dist/VERSION/ that release.sh made: pushes the tag, uploads to dl.salesas.com, and
# makes the GitHub release. Rebuilds nothing. Needs F509BAR_CF_ACCOUNT, from the environment or
# an untracked .release.env.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "FAILED: $*" >&2; exit 1; }
[[ -f .release.env ]] && source .release.env
: "${F509BAR_CF_ACCOUNT:?set the Cloudflare account in .release.env}"
version=$(tr -d '[:space:]' < VERSION); out="dist/$version"; name="f509-bar-$version"
host=https://dl.salesas.com/f509-bar
for f in "$name.dmg" "$name.zip" appcast.json; do [[ -f "$out/$f" ]] || fail "$out/$f is missing: run tools/release.sh"; done
[[ -z "$(git status --porcelain)" ]] || fail "commit your changes first"
xcrun stapler validate "$out/$name.dmg" >/dev/null || fail "the image is not stapled"
sha=$(shasum -a 256 "$out/$name.zip" | cut -d' ' -f1)
[[ "$(plutil -extract sha256 raw "$out/appcast.json")" == "$sha" ]] || fail "the ZIP does not match appcast.json"
# A published version is never overwritten: updaters check its exact bytes.
code=$(curl -sSI -o /dev/null -w '%{http_code}' "$host/$version/$name.zip")
[[ "$code" == 404 ]] || fail "$version seems to be published already (HTTP $code)"

put() { CLOUDFLARE_ACCOUNT_ID="$F509BAR_CF_ACCOUNT" npx --yes wrangler@4.118.0 r2 object put \
  "salesas-releases/f509-bar/$2" --file "$1" --content-type "$3" --cache-control "$4" --remote; }
forever="public, max-age=31536000, immutable"
# Versioned files, then the latest image, and the manifest last.
put "$out/$name.dmg" "$version/$name.dmg" application/x-apple-diskimage "$forever"
put "$out/$name.zip" "$version/$name.zip" application/zip "$forever"
put "$out/$name.dmg" latest/f509-bar-latest.dmg application/x-apple-diskimage no-cache
put "$out/appcast.json" latest/appcast.json application/json no-cache

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in "$version/$name.dmg" "$version/$name.zip" latest/f509-bar-latest.dmg latest/appcast.json; do
  curl -fsS -o "$tmp/f" "$host/$f"
  local_file="$out/$(basename "$f")"; [[ "$f" == latest/*.dmg ]] && local_file="$out/$name.dmg"
  cmp -s "$tmp/f" "$local_file" || fail "$host/$f differs from $local_file"
done
git tag -a "v$version" -m "F509 Bar $version"; git push origin HEAD "v$version"
gh release create "v$version" "$out/$name.dmg" --verify-tag --title "F509 Bar $version" --notes-file RELEASE_NOTES
echo "Published $version"
