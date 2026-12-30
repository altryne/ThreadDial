#!/bin/bash
# Build, sign and verify local download assets. Publication is a separate step.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 022
: "${CODESIGN_IDENTITY:?Set a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set the name of a notarytool keychain profile}"
app=".build/ThreadDial.app"
image="dist/ThreadDial.dmg"
mkdir -p .build dist
notarize() {
    local receipt=".build/$2-notary.json"
    echo "Submitting $1 for Apple notarization"
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$receipt"
    if [[ "$(plutil -extract status raw "$receipt")" != Accepted ]]; then
        echo "Apple did not accept $1. Check $receipt for the submission ID." >&2
        exit 1
    fi
    echo "Apple accepted $1"
}
./test.sh
THREADDIAL_ARCHS='arm64 x86_64' ./build.sh
codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null
rm -f .build/submit.zip dist/ThreadDial.zip dist/SHA256SUMS
ditto -c -k --keepParent "$app" .build/submit.zip
notarize .build/submit.zip app
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict "$app"
spctl --assess --type execute --verbose=3 "$app"
if command -v syspolicy_check >/dev/null; then syspolicy_check distribution "$app"; fi
ditto -c -k --keepParent "$app" dist/ThreadDial.zip
VERIFY_RELEASE=1 ./scripts/verify-zip.sh
./scripts/disk-image.sh
codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$image"
notarize "$image" dmg
xcrun stapler staple "$image"
codesign --verify --strict "$image"
VERIFY_RELEASE=1 ./scripts/verify-image.sh
(cd dist && shasum -a 256 ThreadDial.dmg ThreadDial.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
