#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 022
app=".build/ThreadDial.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp AppIcon.icns Resources/Layer.json LICENSE NOTICE "$app/Contents/Resources/"
# A local build needs only Apple's command line tools. Releases include both architectures.
archs=()
for arch in ${THREADDIAL_ARCHS:-$(uname -m)}; do
    case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture $arch" >&2; exit 1;; esac
    exe=".build/ThreadDial-$arch"
    swiftc -j 4 -swift-version 5 -parse-as-library -O -target "$arch-apple-macosx14.0" Sources/*.swift -o "$exe"
    archs+=("$exe")
done
xcrun lipo -create "${archs[@]}" -output "$app/Contents/MacOS/ThreadDial"
find "$app" -type d -exec chmod 755 {} +
find "$app" -type f -exec chmod 644 {} +
chmod 755 "$app/Contents/MacOS/ThreadDial"
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict --deep "$app"
printf 'Built %s\n' "$app"
