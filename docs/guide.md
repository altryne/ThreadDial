# Using ThreadDial

[Download and install](../README.md#install) · [Key guide](../README.md#controls) · [Source and tests](development.md)

ThreadDial runs in the Mac menu bar. You can quit Terminal and close the setup window after pairing. Keep Work Louder Input running. Right-click the six dots and enable **Open at login** if you want ThreadDial to start with your Mac.

## What works where

| Feature | What it needs |
| --- | --- |
| Demo | macOS 14 or later. Open **Try the demo** before setup. |
| Keys and lights | A Codex Micro and [Input](https://www.worklouder.cc/input) with its local WebSocket API. Select a profile with one free layer. |
| Live map | A local [T3 Code desktop](https://t3.codes/) installation with its v2 thread database. |
| Scrolling, replies and model selection | Device Control or Accessibility permission for ThreadDial, with T3 Code in English for its controls. |
| Native voice | T3 Code running in front, with microphone access set up in T3 Code. |
| Dictation in other apps | Hex 4 running with its local control socket and its own dictation permissions. |
| Voice session | Skydive installed, configured and signed in. |

The hardware checks for this release used Apple Silicon, macOS 27.2, Input 1.2.1, a USB Codex Micro on firmware 0.7.0 and T3 Code Nightly 0.1.19-nightly.20261229.6992. The Intel slice is included. Intel, older macOS versions and Bluetooth need more testing. The **Creator Micro** is a different device. ThreadDial checks the device type before pairing.

## Find a thread

Pulsing amber takes priority, followed by working threads and recent conversations. ThreadDial keeps familiar positions within a page when possible. The six translucent keys always match the page in the map. The top card shows the title, project, branch when available and the two neighboring titles. Earlier pages can change as new requests arrive.

The **pin** keeps the map and its current page visible while you switch threads. Close it to restore page one and use the dial to scroll. Settled, archived, deleted and snoozed threads stay out of the list, as do side chats and child agent runs.

## Answer a question

Close the map and turn the dial. Watch the purple outline move between options. Press **✓** to choose one. For questions with several steps, follow the prompts in T3 Code. If the question changes while you’re choosing, turn the dial again. When typing an answer, focus its text box. Handle approvals in T3 Code itself.

When the gray **Tab** suggestion appears in an empty composer, **✓** activates the suggestion button. It leaves the result in the text box. A later press submits the draft. An empty box without a suggestion does nothing. The check key targets T3 Code in front. It won’t press Return in another app.

## Pick a model

Push **↑** to open Choose Model. The checkmark shows the current choice. The outline shows what you’re about to choose. Use the dial or **↑ / ↓** to move it, **← / →** to change providers, and the dial press or **✓** to confirm. Some models also offer a reasoning level. Use **×** to exit. Choices already confirmed stay in place.

## Talk

The wide cap covers two switches. Pressing either edge works. Red means ThreadDial started recording. Tap to start and tap again to stop, or hold for at least 350 ms and release to stop. If you switch apps during recording, the stop request goes to the original recorder. Stay in the intended text field until Hex finishes pasting. The voice app may retain history according to its own settings.

The separate **bottom-right key** can start a live Skydive session. It may share your screen and microphone. Press it again to disconnect, even if muted. Confirm the session ended in Skydive before quitting the app or unplugging your pad.

## Restore or change a layer

1. Right-click the dots and select **Original**. You can also choose the original layer directly in Input, even when ThreadDial is closed.
2. To resume, select **ThreadDial** in the same menu. If you changed profiles, use **Set up ThreadDial…** and check the displayed profile before continuing.
3. To uninstall, turn off **Open at login**, quit ThreadDial and remove the app. Delete only the ThreadDial layer in Input if you no longer want it. Revoke ThreadDial in Input and in macOS Privacy & Security.

If Input disconnects while adding a layer, let it finish saving. Reopen setup on the same device and profile. ThreadDial checks for an existing layer before adding another. It stops if a layer named ThreadDial has different bindings. Rename your custom layer in Input to keep both. If setup reports a change to the original layout, inspect it in Input and keep the backup.

## Local data

ThreadDial uses Input’s connection at <code>ws://127.0.0.1:19147/input</code>. Input handles the device. ThreadDial doesn’t flash firmware. Input authorization goes in the login keychain as **ThreadDial · Input**. You can remove that item in Keychain Access after revoking the connection.

The map reads thread metadata from <code>~/.t3/userdata/statev2.sqlite</code> in read-only mode. It uses the local environment ID to open thread links in T3 Code. The app checks the focused composer and visible controls through macOS Accessibility. It sends voice commands to the relevant app. It has no analytics or hosted backend.

In Finder, use **Go → Go to Folder** and enter <code>~/Library/Application Support/ThreadDial</code>. This folder contains the pairing, saved slot IDs, connection and light status, and backups made before adding a layer. Backups contain the original Input keymap and smart actions. They can include personal macros. Keep them private. After uninstalling, you can delete this folder once you’re sure you no longer need its backups.

## If something breaks

T3 Code and Input may change their local formats or control names. If a shortcut stops working after an update, use the app directly and [open an issue](https://github.com/altryne/ThreadDial/issues). Include the macOS, ThreadDial, T3 Code, Input and firmware versions, connection type and the key you pressed. Leave out thread titles, recordings, credentials, serial numbers and your local data folders.
