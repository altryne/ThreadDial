import SwiftUI

// The demo has no timer, pairing, disk I/O or live callbacks. This is also the
// single data source for all public screenshots and recordings.
@MainActor extension Controller {
    static func sample() -> Controller {
        let model = Controller(pairing: Pairing(serial: "", profile: 0, layer: 2, original: 1), demo: true)
        let examples: [(String, Phase, String, String)] = [
            ("Choose a release date", .waiting, "Launch", "main"),
            ("Fix the login loop", .working, "Website", "fix/login"),
            ("Run the test suite", .working, "API", "dev"),
            ("Build the Mac app", .working, "Orbit", "release"),
            ("Write release notes", .finished, "Launch", "docs"),
            ("Plan a weekend trip", .idle, "No project", ""),
            ("Review the new icons", .idle, "Orbit", "assets"),
            ("Check mobile layout", .idle, "Website", "main"),
        ]
        model.bank.update(
            examples.enumerated().map { n, row in
                Conversation(
                    id: "sample-\(n)", title: row.0, phase: row.1, activity: String(100 - n + 10), visited: "",
                    project: row.2, branch: row.3)
            })
        model.bank.selected = model.bank.ordered[1].id
        model.authorized = true
        model.micTarget = .t3
        model.mapVisible = true
        model.connection = "Demo · Sample threads"
        model.paired = true
        model.active = true
        model.note = "Click a thread or use ← and → to preview. Return opens the preview."
        return model
    }

    func simulate(_ key: String) {
        if key.hasPrefix("threaddial.thread."), let number = Int(key.suffix(1)),
            bank.visible.indices.contains(number - 1)
        {
            let thread = bank.visible[number - 1]
            bank.open(thread.id)
            note = "Selected “\(thread.title)” in the demo."
            return
        }
        switch key {
        case "threaddial.next", "threaddial.previous":
            _ = bank.turn(key == "threaddial.next" ? 1 : -1)
            note = "Return opens the preview. × goes back."
        case "threaddial.map":
            if let thread = bank.preview {
                bank.open(thread.id)
                note = "Selected “\(thread.title)” in the demo."
            } else {
                simulate("threaddial.next")
            }
        case "threaddial.back":
            bank.cancelPreview()
            note = "× cancels a preview or clears your draft."
        case "threaddial.attention": note = "✓ accepts a suggestion into an empty draft. Press again to send."
        case "threaddial.palette": note = "⚡ starts a new thread without a project."
        case "threaddial.new": note = "Open a side chat alongside the current thread."
        case "threaddial.model": note = "↑ opens Choose Model. Turn to browse, then press the dial."
        case "threaddial.terminal": note = "↓ shows or hides the terminal."
        case "threaddial.skydive": note = "Toggle Skydive voice. The demo never starts a call."
        case "threaddial.dictate": note = "Hold to talk or tap twice to start and stop. The demo never records."
        default: note = "Demo only. Your real threads and keyboard stay untouched."
        }
    }
}

private final class DemoPage: ObservableObject {
    @Published var showExample = false
    @Published var example = Example.suggestion
}

struct DemoMap: View {
    @ObservedObject var model: Controller
    var close: () -> Void
    @StateObject private var page = DemoPage()
    var body: some View {
        VStack(spacing: 12) {
            Picker("Demo", selection: $page.showExample) {
                Text("Thread map").tag(false)
                Text("Try the ✓ key").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 294).padding(.top, 8)
            if page.showExample {
                VStack(spacing: 25) {
                    ExampleView(state: page.example)
                    Button {
                        page.example.advance()
                    } label: {
                        Label(
                            page.example.button,
                            systemImage: page.example == .sent ? "arrow.counterclockwise" : "checkmark.circle"
                        )
                        .font(.system(size: 16, weight: .semibold)).padding(.horizontal, 23).padding(.vertical, 12)
                        .background(Color(rgb: 0x9bf0d0), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(Color(rgb: 0x112920))
                    }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
                    Text("Sample text only. This demo can’t send messages.").foregroundStyle(.secondary)
                }.frame(width: 674, height: 557).background(Color(rgb: 0x18181f))
            } else {
                MicroMap(
                    model: model,
                    menu: { model.note = "This demo uses sample threads. Click × to return to setup." }
                )
                .focusable().focusEffectDisabled()
                .onKeyPress(.leftArrow) {
                    model.simulate("threaddial.previous")
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    model.simulate("threaddial.next")
                    return .handled
                }
                .onKeyPress(.return) {
                    model.simulate("threaddial.map")
                    return .handled
                }
            }
        }.onKeyPress(.escape) {
            close()
            return .handled
        }
    }
}
