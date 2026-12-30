# Build and test

For a regular install, [download the app](https://github.com/altryne/ThreadDial/releases/latest/download/ThreadDial.dmg). The development tools below are only for building from source.

## Local build

Use macOS 14 or later and a recent Apple Swift toolchain. Install the Command Line Tools if needed.

```sh
git clone https://github.com/altryne/ThreadDial.git
cd ThreadDial
./test.sh
./build.sh
open .build/ThreadDial.app
```

The default build is ad hoc signed for the current architecture. If you rebuild frequently, use a consistent signing identity to avoid losing access to the login keychain item or macOS permissions. Quit any other copy of ThreadDial before opening a development build.

## Checks

- `./test.sh` covers thread selection and updates, database fixtures, layer backup and recovery, key events, mic routing, model picker navigation, answer choices and suggestion handling. The Input tests use a temporary profile and simulated transport.
- `./test.sh --scroll` sends wheel events to invisible AppKit and WebKit test views in a logged-in Mac session. It leaves the foreground application alone.
- `./tools/media.sh` renders the three sample GIFs and silent MP4s. It needs FFmpeg and a logged-in desktop. The frames use the app’s own SwiftUI views, sample conversations and a drawn Micro. They never capture the display.
- `THREADDIAL_ARCHS='arm64 x86_64' ./build.sh` creates a universal binary. For local disk image checks, run `./scripts/disk-image.sh` and `./scripts/verify-image.sh`. Packaging uses uvx to run the pinned dmgbuild package.

Before publishing a change to the keyboard layout, use a test device and profile. Compare the existing key assignments, confirm both directions of the layer switch, unplug and reconnect, then repeat setup. Confirm that only one ThreadDial layer exists. Test a suggestion and the clear key with disposable text, and check the original profile again on exit. Use simulated voice controls unless you intend to start a recording or live session.

## Release

Set `CODESIGN_IDENTITY` to a Developer ID Application identity and `NOTARY_PROFILE` to an existing notarytool keychain profile. Run `./scripts/release.sh`. It builds the universal app, signs with hardened runtime, submits the app to Apple, staples its ticket, packages the ZIP and disk image, signs and notarizes the disk image, checks the mounted and extracted copies, and writes SHA-256 checksums. Outputs are in `dist/`. Publishing is a separate step.

## How it works

- [PairingService.swift](../Sources/PairingService.swift) requests permission from Input. [Layers.swift](../Sources/Layers.swift) backs up the active profile, validates the original layers and verifies each binding from the bundled [layer definition](../Resources/Layer.json).
- [Input.swift](../Sources/Input.swift) listens for the paired Micro’s actions and pushes LED changes. [Threads.swift](../Sources/Threads.swift) reads the local thread index and assigns pages of six.
- [Controller.swift](../Sources/Controller.swift) routes events to the thread map, picker, composer, dial or voice controls. [Controls.swift](../Sources/Controls.swift) scopes composer actions to the active T3 Code window. [ModelPicker.swift](../Sources/ModelPicker.swift) handles the model and reasoning menus.
- [Microphone.swift](../Sources/Microphone.swift) tracks which recorder started each session. [HexMic.swift](../Sources/HexMic.swift) talks to the local Hex process. [Actions.swift](../Sources/Actions.swift) handles app links, shortcuts and Skydive.

[Compatibility and local data](guide.md#local-data) · [License](../LICENSE)
