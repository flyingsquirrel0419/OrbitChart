#!/bin/bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo "Run on macOS with Xcode and the iOS SDK." >&2; exit 2; }
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
out="${1:-$root/artifacts}"
mkdir -p "$out"
out=$(cd "$out" && pwd)
derived=$(mktemp -d "${TMPDIR:-/tmp}/orbitchart-build.XXXXXXXX")
stage=$(mktemp -d "${TMPDIR:-/tmp}/orbitchart-stage.XXXXXXXX")
trap 'rm -rf "$derived" "$stage"' EXIT
xcodebuild -project "$root/OrbitChart.xcodeproj" -scheme OrbitChart -configuration Release -sdk iphoneos \
   -destination 'generic/platform=iOS' -derivedDataPath "$derived" \
   CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$derived/Build/Products/Release-iphoneos/OrbitChart.app"
test -x "$app/OrbitChart"
test -s "$app/OrbitPulse.zip"
lipo -verify_arch arm64 "$app/OrbitChart"
mkdir -p "$stage/Payload"
ditto "$app" "$stage/Payload/OrbitChart.app"
ditto -c -k --keepParent "$stage/Payload" "$out/OrbitChart-0.1.0-unsigned.ipa"
unzip -tq "$out/OrbitChart-0.1.0-unsigned.ipa"
(cd "$out" && shasum -a 256 OrbitChart-0.1.0-unsigned.ipa > OrbitChart-0.1.0-unsigned.ipa.sha256)
printf 'Unsigned IPA: %s\n' "$out/OrbitChart-0.1.0-unsigned.ipa"
