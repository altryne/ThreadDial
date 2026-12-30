#!/bin/zsh
set -euo pipefail
setopt extendedglob
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -j 4 -swift-version 5 -parse-as-library Sources/*.swift~Sources/App.swift tools/Scenes.swift tools/Frames.swift -o .build/frames
.build/frames
