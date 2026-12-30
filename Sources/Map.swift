import AppKit
import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(
            .sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}
private let violet = Color(rgb: 0xb59aff)
private let white = Color.white
private let secondary = Color(rgb: 0xadaebb)
private let tile = Color(rgb: 0x26262f)
private let tileEdge = white.opacity(0.095)
private struct KeyStyle: ButtonStyle {
    var tint: Color = tile
    var edge: Color = tileEdge
    var weight: CGFloat = 1
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(edge, lineWidth: weight))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.982 : 1)
            .contentShape(Rectangle())
    }
}
private struct Led: View {
    let color: Color
    let pulse: Bool
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(color)
            .shadow(color: color.opacity(0.45), radius: 4)
            .symbolEffect(.pulse, options: .repeating, isActive: pulse && !reduced)
    }
}
@MainActor struct MicroMap: View {
    @ObservedObject var model: Controller
    let menu: () -> Void
    private var bank: ThreadBank { model.bank }
    func smallButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(width: 25, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
    func thread(_ i: Int) -> some View {
        let thread = bank.visible.indices.contains(i) ? bank.visible[i] : nil
        let title = thread?.title ?? "Unassigned"
        let color: Color =
            thread?.phase == .working ? Color(rgb: 0x63aeff) : Color(rgb: thread?.phase.light.color ?? 0x696975)
        let cursor = thread != nil && thread?.id == bank.previewID
        let focus = !bank.browsing && thread != nil && thread?.id == bank.selected
        let status = thread?.phase.rawValue ?? "Empty"
        return Button {
            model.key("threaddial.thread." + String(i + 1))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(String(i + 1)).font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(cursor ? Color(rgb: 0x271f3d) : white)
                        .frame(width: 20, height: 20).background(
                            cursor ? Color(rgb: 0xe1d3ff) : white.opacity(0.11),
                            in: RoundedRectangle(cornerRadius: 5))
                    Spacer(minLength: 0)
                    Led(color: color, pulse: model.mapVisible && (thread?.phase.priority ?? 0) > 0).id(status)
                    Text(status).font(.system(size: 11, weight: .medium)).foregroundStyle(color).lineLimit(1)
                }
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(white)
                    .lineLimit(2).multilineTextAlignment(.leading).frame(
                        maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            }.padding(11).frame(maxWidth: .infinity).frame(height: 88)
        }.buttonStyle(
            KeyStyle(
                tint: cursor ? Color(rgb: 0x473768) : focus ? Color(rgb: 0x333043) : tile,
                edge: cursor ? Color(rgb: 0xd7bfff) : focus ? violet.opacity(0.78) : tileEdge,
                weight: cursor ? 2.5 : 1)
        )
        .opacity(thread == nil ? 0.4 : 1).disabled(thread == nil)
        .accessibilityAddTraits(cursor ? [.isSelected] : [])
        .help(title).accessibilityLabel("Thread \(i+1), \(title), \(status)")
    }
    func action(_ key: String, _ icon: String, _ label: String, _ desc: String, color: Color = white) -> some View
    {
        Button {
            model.key("threaddial." + key)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(color).font(.system(size: 14, weight: .medium))
                Text(label).lineLimit(1).font(.system(size: 12.5, weight: .medium))
            }.frame(maxWidth: .infinity).frame(height: 43)
        }.buttonStyle(KeyStyle()).help(desc).accessibilityLabel(label)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "squareshape.split.3x3").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(violet)
                Text("ThreadDial").font(.system(size: 18, weight: .semibold))
                Spacer()
                Text(model.connection).font(.system(size: 12, weight: .medium)).foregroundStyle(
                    model.active ? secondary : violet)
                smallButton(model.pinned ? "pin.fill" : "pin", model.pinned ? "Unpin map" : "Keep map open") {
                    model.pinned.toggle()
                }.foregroundStyle(model.pinned ? violet : secondary)
                smallButton("ellipsis.circle", "Options", menu).foregroundStyle(secondary)
                smallButton("xmark", "Close map") { model.closePanel() }.foregroundStyle(secondary)
            }
            .padding(.bottom, 14)
            DialPreview(model: model).padding(.bottom, 14)
            HStack(spacing: 10) {
                Button {
                    model.key("threaddial.map")
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: bank.browsing ? "dial.medium.fill" : "dial.medium")
                            .font(.system(size: 25, weight: .regular)).foregroundStyle(violet)
                        Text(bank.browsing ? "Turn to browse\nPress to open" : "Turn to browse\nPress to close")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(
                                bank.browsing ? .white : secondary
                            )
                            .multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).frame(height: 86).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Press dial")
                thread(0)
                thread(1)
                VStack(spacing: 7) {
                    HStack(spacing: 6) {
                        smallButton("chevron.left", "Previous six") { model.changePage(-1) }
                        Text("\(bank.page+1) / \(bank.pages)").font(
                            .system(size: 13, weight: .medium, design: .rounded)
                        ).monospacedDigit()
                        smallButton("chevron.right", "Next six") { model.changePage(1) }
                    }.foregroundStyle(violet)
                    HStack(spacing: 12) {
                        Button("↑ Model") { model.key("threaddial.model") }
                            .help("Turn the dial to browse models. Press to choose. × closes the picker.")
                        Button("↓ Shell") { model.key("threaddial.terminal") }
                            .help("Toggle the T3 terminal")
                    }.font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(secondary)
                }.frame(maxWidth: .infinity)
            }
            HStack(spacing: 10) { ForEach(2..<6, id: \.self) { thread($0) } }.padding(.top, 10)
            HStack(spacing: 10) {
                action("palette", "bolt.fill", "No project", "Start a new thread without a project", color: violet)
                action(
                    "attention", "checkmark.circle", model.answering ? "Answer" : "Send",
                    "Accept a suggested prompt, send the draft or choose an answer",
                    color: model.answering ? .orange : .mint
                )
                .disabled(bank.browsing).opacity(bank.browsing ? 0.45 : 1)
                if bank.browsing {
                    action("back", "xmark.circle", "Cancel", "Cancel thread preview", color: violet)
                } else {
                    action(
                        "back", "xmark.circle", "Clear", "Clear text in the T3 composer",
                        color: Color(rgb: 0xff979a))
                }
                action("new", "rectangle.split.2x1", "Side chat", "Open a side chat in this thread")
            }.padding(.top, 14)
            HStack(spacing: 10) {
                action("focus", "macwindow", "Show T3 Code", "Bring T3 Code forward")
                action(
                    "dictate", model.recording == nil ? "mic" : "stop.circle.fill",
                    model.recording.map { "Stop \($0.rawValue) recording" }
                        ?? (model.micTarget == .hex ? "Hex dictation" : "T3 Code voice input"),
                    "Click to toggle. On the Micro, hold to talk and release to finish.",
                    color: model.recording == nil ? violet : Color(rgb: 0xff797d)
                ).frame(width: 310)
                action(
                    "skydive", model.voice.engaged ? "stop.circle.fill" : "waveform", "Skydive",
                    model.voice.engaged ? "Disconnect Skydive" : "Connect Skydive",
                    color: Color(rgb: model.voice.light.color))
            }.padding(.top, 10)
            HStack(spacing: 10) {
                if let note = model.note {
                    Text(note).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.orange).lineLimit(2)
                    Spacer()
                } else if !model.authorized {
                    Text("Enable Device Control for shortcuts and Skydive.").foregroundStyle(secondary)
                    Spacer()
                    Button("Open Settings") { model.requestAccess() }.buttonStyle(.plain).foregroundStyle(violet)
                } else if model.paired && !model.active {
                    Text("The keyboard is on another layer.").foregroundStyle(secondary)
                    Spacer()
                    Button("Use ThreadDial") { model.pad.select(t3: true) }.buttonStyle(.plain).foregroundStyle(
                        violet)
                } else {
                    Text("\(bank.working) working").foregroundStyle(Color(rgb: 0x77b8ff))
                    Text("·").foregroundStyle(secondary)
                    Text("\(bank.waiting) waiting").foregroundStyle(bank.waiting == 0 ? secondary : .orange)
                    Spacer()
                    Text("Close map to scroll or choose answers").foregroundStyle(secondary)
                    Spacer()
                    Text("Skydive").foregroundStyle(secondary)
                    Text(model.voice.rawValue).foregroundStyle(model.voice.engaged ? Color.mint : white)
                }
            }.font(.system(size: 12, weight: .medium)).frame(height: 24).padding(.top, 13)
        }.padding(20).frame(width: 674)
            .foregroundStyle(white)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(rgb: 0x18181f)))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(white.opacity(0.16), lineWidth: 1)
            )
            .environment(\.colorScheme, .dark)
    }
}
