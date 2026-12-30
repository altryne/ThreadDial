#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 022
test -f .build/ThreadDial.app/Contents/MacOS/ThreadDial
swiftc -parse-as-library tools/Background.swift -o .build/draw-installer
.build/draw-installer
mkdir -p dist
rm -f dist/ThreadDial.dmg
uvx --from 'dmgbuild==2.0.0' dmgbuild -s scripts/disk-image.py "ThreadDial" dist/ThreadDial.dmg
