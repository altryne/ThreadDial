#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p .build
setopt extendedglob
sources=(Sources/*.swift~Sources/App.swift)
if [[ "$*" == "--scroll" ]]; then
    swiftc -parse-as-library "$sources[@]" Tests/ScrollSmoke.swift -o .build/ScrollSmoke
    exec .build/ScrollSmoke
fi
swiftc -parse-as-library "$sources[@]" Tests/{Logic,LayerSetup,ControlTests,MicTests,Database,Toggle}.swift -o .build/Logic
.build/Logic
# Exercise the production picker with a local accessibility tree. Keep the
# doubles in this test binary, separate from the app and the main test target.
swiftc -parse-as-library Sources/{Choices,ModelPicker}.swift Tests/PickerFlow.swift -o .build/PickerFlow
.build/PickerFlow
