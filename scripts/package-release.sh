#!/bin/bash
# Build and verify all three assets before creating a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "package-release: $*" >&2; exit 1; }

[[ "$(uname -m)" == arm64 ]] || fail "The published build requires Apple silicon."
[[ -z "${OFFAIR_APP_NAME:-}${OFFAIR_BUNDLE_ID:-}${OFFAIR_ICON:-}${OFFAIR_COMMAND:-}" ]] || fail "Unset custom build options first."
key="${OFFAIR_SIGNING_KEY_FILE:-$(git rev-parse --git-path offair-release/ed25519)}"
[[ -f "$key" && -r "$key" ]] || fail "Set OFFAIR_SIGNING_KEY_FILE to the existing Sparkle signing key."

scripts/make-app.sh --release
tools=.build/artifacts/sparkle/Sparkle/bin
app=build/release/OffAir.app
plist="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleVersion raw "$plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Expected a numeric release version."
[[ "$("$app/Contents/MacOS/OffAir" --version)" == "$version" ]] || fail "Version mismatch."
[[ "$(plutil -extract SURequireSignedFeed raw "$plist")" == true ]] || fail "Signed feed required."
[[ "$(plutil -extract SUVerifyUpdateBeforeExtraction raw "$plist")" == true ]] || fail "Archive verification required."

# Each release is self-contained. Never sign stale archives from a previous build.
out="$(mktemp -d build/release/assets.XXXXXX)"
archive="OffAir-$version-arm64.zip"
base="https://github.com/Remyuu/OffAir/releases/download/$version/"
feed="$out/appcast.xml"
ditto -c -k --keepParent --norsrc "$app" "$out/$archive"
"$tools/generate_appcast" --ed-key-file "$key" --download-url-prefix "$base" "$out"
"$tools/sign_update" --ed-key-file "$key" --verify "$feed"
read_xml() { xmllint --nonet --xpath "string(/rss/channel/item/$1)" "$feed"; }
[[ "$(read_xml '*[local-name()="version"]')" == "$version" ]] || fail "Wrong version in appcast."
[[ "$(read_xml 'enclosure/@url')" == "$base$archive" ]] || fail "Wrong archive URL."
[[ "$(read_xml 'enclosure/@length')" == "$(stat -f %z "$out/$archive")" ]] || fail "Wrong archive size."
signature="$(read_xml 'enclosure/@*[local-name()="edSignature"]')"
[[ -n "$signature" ]] || fail "Missing archive signature. Check the signing key against UpdateKey.pub."
"$tools/sign_update" --ed-key-file "$key" --verify "$out/$archive" "$signature"
(cd "$out" && shasum -a 256 "$archive" appcast.xml > SHA256SUMS)
echo "Verified assets for $version in $out"
