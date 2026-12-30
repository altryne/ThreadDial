#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
image="${1:-dist/ThreadDial.dmg}"
volume="$(mktemp -d -t ThreadDial)"
mounted=false
cleanup() {
    if $mounted; then hdiutil detach "$volume" >/dev/null; fi
    rmdir "$volume" 2>/dev/null || true
}
trap cleanup EXIT
hdiutil attach -nobrowse -readonly -mountpoint "$volume" "$image" >/dev/null
mounted=true
app="$volume/ThreadDial.app"
bin="$app/Contents/MacOS/ThreadDial"
test -x "$bin"; test "$(readlink "$volume/Applications")" = /Applications
test -r "$app/Contents/Resources/Layer.json"
test -f "$volume/.DS_Store"; test -f "$volume/.background.tiff"
[[ "$(stat -f '%Lp' "$bin")" == 755 ]]
[[ "$(stat -f '%Lp' "$app")" == 755 ]]
[[ "$(stat -f '%Lp' "$app/Contents/Resources/Layer.json")" == 644 ]]
cmp "$app/Contents/Resources/Layer.json" Resources/Layer.json
for arch in arm64 x86_64; do xcrun lipo "$bin" -verify_arch "$arch"; done
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "${VERIFY_RELEASE:-0}" == 1 ]]; then
    xcrun stapler validate "$image"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=3 "$app"
    spctl --assess --type open --context context:primary-signature --verbose=3 "$image"
fi
echo "Verified the mounted app, both architectures, readable resources and Applications shortcut."
