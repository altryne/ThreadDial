#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
zip="${1:-dist/ThreadDial.zip}"
folder="$(mktemp -d -t ThreadDialZip)"
trap 'rm -rf "$folder"' EXIT
ditto -x -k "$zip" "$folder"
app="$folder/ThreadDial.app"
bin="$app/Contents/MacOS/ThreadDial"
test "$(stat -f '%Lp' "$app")" = 755
test "$(stat -f '%Lp' "$bin")" = 755
test "$(stat -f '%Lp' "$app/Contents/Resources/Layer.json")" = 644
cmp "$app/Contents/Resources/Layer.json" Resources/Layer.json
for arch in arm64 x86_64; do xcrun lipo "$bin" -verify_arch "$arch"; done
codesign --verify --deep --strict "$app"
if [[ "${VERIFY_RELEASE:-0}" == 1 ]]; then
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=3 "$app"
fi
echo "Verified the extracted app, its signature and both architectures."
