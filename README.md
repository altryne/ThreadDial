# ThreadDial

**Connect your Codex Micro to T3 Code.** Watch six threads on the keys, turn the dial to see what’s running, and press a key to jump straight into the conversation.

[**Download for Mac**](https://github.com/altryne/ThreadDial/releases/latest/download/ThreadDial.dmg) · [ZIP](https://github.com/altryne/ThreadDial/releases/latest/download/ThreadDial.zip) · [Release notes and checksums](https://github.com/altryne/ThreadDial/releases/latest) · [Controls](#controls)

![A Codex Micro lights up beside ThreadDial’s map. Turning the dial previews a thread and pressing a key opens it.](docs/switch.gif)

## Install

You need macOS 14 or later, a [Codex Micro](https://www.worklouder.cc/setup/codex-micro), [Work Louder Input](https://www.worklouder.cc/input), and the [T3 Code desktop app](https://t3.codes/). The download includes Apple Silicon and Intel builds.

1. Open Input and select your Micro. USB is the easiest way to start. Open T3 Code and start a thread.
2. Open the [disk image](https://github.com/altryne/ThreadDial/releases/latest/download/ThreadDial.dmg), drag **ThreadDial** to **Applications**, then launch it there.
3. Choose **Connect to Input** and approve ThreadDial in Input. Review the profile and layer, then click **Add and activate layer**. ThreadDial backs up your layout first.
4. Choose **Allow** for the dial and app controls. In **System Settings → Privacy & Security**, turn on **ThreadDial** under **Device Control and Data Access** or **Accessibility**, depending on your macOS version.
5. Choose **Open thread map**. Press the dial to close it and scroll. Press again to browse threads.

**Want to try it first?** Click **Try the demo** in the setup window. Use the arrows and Return to explore sample threads, or switch to **Try the ✓ key**. You can do this without a keyboard, account or permissions.

<details>
<summary>Watch the three setup screens</summary>

![ThreadDial connects to Input, shows the layer it will add and offers the macOS permission shortcut.](docs/setup.gif)

The demo uses sample data. The real setup pauses for your approval in Input and macOS.

</details>

## Controls

The six dots in your menu bar mirror the keys. Click them to see the map. Right-click for settings or to switch back to **Original**.

| Key | What happens |
| --- | --- |
| **1–6** | Open the matching thread. The top two keys are 1 and 2. The next four run left to right. |
| **Turn the dial** | Scroll a few lines. In T3 Code, clockwise scrolls down. In other apps, clockwise scrolls up. Point at the pane you want to scroll. |
| **Press the dial** | Open the map. Turn to preview, then press to open the highlighted thread. Press without turning to close. |
| **← / →** | Page through groups of six with the map open. With the model picker open, switch providers. Otherwise these do nothing. |
| **↑ / ↓** | Open Choose Model or toggle the terminal. Inside the picker, either the stick or the dial moves the outline. Press the dial or ✓ to choose. |
| **⚡** | Start a new **No project** thread. |
| **✓** | Accept a visible Tab suggestion, send a draft, or choose the highlighted answer. |
| **×** | Cancel a preview, close the picker or clear the draft text. Attachments stay in place. |
| **Split** | Open a side chat after the first message in a thread. |
| **Wide mic** | Hold to talk and release to stop. Or tap once to start and again to stop. |
| **Bottom right** | Connect or disconnect Skydive voice, including a muted session. |

**Key colors** · Pulsing blue means working, amber needs input, green finished unread, red failed, dim white idle. Empty slots are dark. The first page prioritizes waiting and working threads. The order stays steady while you browse. Close the map to return to page one, or pin it to keep a page in view.

### Accept a suggestion with ✓

When T3 Code shows a gray suggestion with a **Tab** hint in an empty composer, press **✓ once** to put it in the draft. Edit it if you like. **Press ✓ again** to send. A quick double tap is ignored after accepting a suggestion.

![Example with a gray Tab suggestion. The first press fills the draft and the second sends the example.](docs/suggestion.gif)

If the draft already contains text, ✓ uses T3 Code’s normal Send, Queue or Steer action. During a multiple-choice question, close the map, turn the dial to move the outline and press ✓ to choose. Permission requests stay manual.

### Voice

- **Inside T3 Code**, the mic uses the composer’s native voice feature. Stop recording to review the result. The mic key never sends it.
- **Outside T3 Code**, the mic uses Hex 4 if it’s running. Focus a text field and stay there until Hex pastes the transcript. A hold lasts 350 ms or more.
- **Skydive** is optional. The bottom-right key starts or stops a voice session. This can share your microphone and screen with Skydive. The light is mint when connected, violet when off and amber when muted or the state needs checking.

The animations show ThreadDial’s own demo views with example text and an illustrated pad. No real conversations are shown.

## Help

- **Input doesn’t prompt** — Open the Micro in Input, check that its WebSocket API is enabled and try **Connect to Input** again. Leave only the Micro you want to pair connected. Keep Input running while you use ThreadDial.
- **Keyboard disconnected** — Right-click the six dots and choose **Reconnect keyboard**. Use **Set up ThreadDial…** if you changed profiles or revoked Input access.
- **No threads** — Open a local thread in the T3 Code desktop app. The web app and threads stored only on other machines aren’t available.
- **The dial browses instead of scrolling** — Close or unpin the map. Right-click the dots and use **Scroll per click** to change the distance.
- **Shortcuts don’t respond** — Check the macOS permission, bring T3 Code forward, then focus its composer. This version recognizes the English interface.
- **Return to the original layout** — Right-click the dots, choose **Original**, and leave Input open while it switches. To uninstall, turn off **Open at login**, quit ThreadDial and remove the app. You can remove the ThreadDial layer in Input and revoke its access there.

[Compatibility, local data and removal](docs/guide.md) · [Build and test from source](docs/development.md) · [Report a problem](https://github.com/altryne/ThreadDial/issues)

## License

[Apache License 2.0](LICENSE) · [Notice](NOTICE)

ThreadDial is an independent project by [Alex Volkov](https://github.com/altryne). It is unaffiliated with the makers of T3 Code, Codex Micro, Input, Hex and Skydive.
