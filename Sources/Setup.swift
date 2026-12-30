import AppKit
import ServiceManagement
import SwiftUI

@MainActor enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws {
        if on {
            if SMAppService.mainApp.status != .requiresApproval { try SMAppService.mainApp.register() }
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

@MainActor final class SetupModel: ObservableObject {
    enum Page: Int {
        case connect = 1
        case review, finish
    }
    @Published var page = Page.connect
    @Published var progress: String?
    @Published var problem: String?
    @Published var plan: LayerPlan?
    @Published var access = AXIsProcessTrusted()
    @Published var atLogin = LoginItem.enabled
    @Published var inputAvailable = Desktop.url(Desktop.input) != nil
    @Published var hostAvailable = Desktop.url(Desktop.t3) != nil
    @Published var canReauthorize = false
    @Published var installing = false
    var saved: Pairing?
    var done: (Pairing) -> Void = { _ in }
    var demo: () -> Void = {}
    var canInstall: () -> Bool = { true }
    private let vault = InputAuthorization()
    private var work: Task<Void, Never>?
    private var connection: InputConnection?

    var onDiskImage: Bool {
        let url = Bundle.main.bundleURL
        return url.path.contains("/AppTranslocation/")
            || ((try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true)
    }

    func update() {
        access = AXIsProcessTrusted()
        atLogin = LoginItem.enabled
        inputAvailable = Desktop.url(Desktop.input) != nil
        hostAvailable = Desktop.url(Desktop.t3) != nil
    }

    func cancel() {
        guard !installing else { return }
        work?.cancel()
        connection?.close()
        connection = nil
    }

    func connect(again: Bool = false) {
        guard progress == nil else { return }
        if !inputAvailable {
            NSWorkspace.shared.open(URL(string: "https://www.worklouder.cc/input")!)
            return
        }
        problem = nil
        progress = "Opening Input…"
        work = Task {
            defer { progress = nil }
            do {
                try LayerFiles.prepare(support)
                let existing = again ? nil : try vault.load()
                if Desktop.app(Desktop.input) == nil {
                    try await Desktop.show(Desktop.input, activate: true)
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                } else if existing == nil {
                    Desktop.app(Desktop.input)?.activate()
                }
                try Task.checkCancellation()
                progress = existing == nil ? "Approve ThreadDial in Input…" : "Checking your Micro…"
                let link = InputConnection()
                connection = link
                defer {
                    link.close()
                    connection = nil
                }
                let service = PairingService(client: link)
                canReauthorize = existing != nil
                if let fresh = try await service.authorize(saved: existing) { try vault.save(fresh) }
                canReauthorize = false
                progress = "Checking your Micro…"
                let result = try await service.inspect()
                try Task.checkCancellation()
                plan = result
                page = .review
            } catch {
                if Task.isCancelled { return }
                problem =
                    (error as? MicroError)?.description
                    ?? "Check that Input has loaded the keyboard and try again."
            }
            if !Task.isCancelled { NSApp.activate() }
        }
    }
    func install() {
        guard progress == nil, let plan else { return }
        guard canInstall() else {
            problem = "Finish the current recording before pairing."
            return
        }
        installing = true
        progress = plan.adding ? "Saving and checking all 20 controls…" : "Checking all 20 controls…"
        problem = nil
        work = Task {
            defer {
                progress = nil
                installing = false
            }
            let link = InputConnection()
            connection = link
            defer {
                link.close()
                connection = nil
            }
            do {
                guard let credentials = try vault.load() else { throw MicroError("Reconnect to Input first.") }
                let service = PairingService(client: link)
                _ = try await service.authorize(saved: credentials)
                saved = try await service.install(plan)
                page = .finish
                update()
            } catch {
                page = .connect
                self.plan = nil
                problem =
                    (error as? MicroError)?.description
                    ?? "Couldn’t save the layer backup. Check free space and reconnect."
            }
        }
    }

    func allow() {
        Desktop.askForAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        if let saved { done(saved) }
    }

    func launchAtLogin(_ enabled: Bool) {
        problem = nil
        do { try LoginItem.set(enabled) } catch {
            problem = "Move ThreadDial to Applications, then enable it in Login Items."
        }
        atLogin = LoginItem.enabled
    }
}

private struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(rgb: 0x241837))
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(
                Color(rgb: configuration.isPressed ? 0xb394ff : 0xc8b3ff),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .contentShape(Rectangle())
    }
}

private struct LoginSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Color(rgb: 0xa383fa) : Color.white.opacity(0.21))
                    .frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 16, height: 16).shadow(radius: 1).padding(2)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel
    private let accent = Color(rgb: 0xc8b3ff)
    private let soft = Color(rgb: 0xbabacb)
    private let plum = Color(rgb: 0x191921)

    private var title: String {
        switch model.page {
        case .connect: return model.onDiskImage ? "Move to Applications" : "Connect to T3 Code"
        case .review: return model.plan?.adding == true ? "Add the ThreadDial layer" : "Use your existing layer"
        case .finish: return "Your Micro is ready"
        }
    }
    private var detail: String {
        switch model.page {
        case .connect:
            if model.onDiskImage {
                return "Drag ThreadDial to Applications in Finder. Open that copy to pair your Micro."
            }
            if !model.inputAvailable {
                return "Install Work Louder’s Input app, then open it with your Codex Micro connected."
            }
            return
                "Plug in your Codex Micro and open it in Input. Click the button below, then approve ThreadDial in Input."
        case .review:
            guard let p = model.plan else { return "" }
            if !p.adding {
                return "All 20 controls match. ThreadDial can switch to the layer already on this Micro."
            }
            return
                "ThreadDial will back up your layout and add one layer. You can switch back to your original layout at any time."
        case .finish:
            return "Open T3 Code and press the dial. Turn to preview a thread, then press again to open it."
        }
    }
    private var cta: String {
        if let progress = model.progress { return progress }
        switch model.page {
        case .connect: return !model.inputAvailable ? "Download Input" : "Connect to Input"
        case .review: return model.plan?.adding == true ? "Add and activate layer" : "Activate ThreadDial"
        case .finish: return "Open thread map"
        }
    }
    private func proceed() {
        switch model.page {
        case .connect: model.connect()
        case .review: model.install()
        case .finish: model.start()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "circle.grid.2x2.fill").font(.system(size: 15)).foregroundStyle(accent)
                Text("ThreadDial").font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                ForEach(1...3, id: \.self) { step in
                    Capsule().fill(step <= model.page.rawValue ? accent : Color.white.opacity(0.17))
                        .frame(width: step == model.page.rawValue ? 24 : 9, height: 6)
                }
            }.accessibilityElement(children: .combine).accessibilityLabel(
                "ThreadDial setup, step \(model.page.rawValue) of 3")
            Spacer(minLength: 8)
            PadArt().frame(width: model.page == .finish ? 154 : 190)
                .shadow(color: .black.opacity(0.42), radius: 16, y: 9)
                .background(Ellipse().fill(accent.opacity(0.15)).frame(width: 278, height: 175).blur(radius: 37))
            Spacer(minLength: 12)
            Text(title).font(.system(size: 27, weight: .bold, design: .rounded)).tracking(-0.5)
            Text(detail).foregroundStyle(soft).font(.system(size: 14)).lineSpacing(3)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10).frame(maxWidth: 386)
            Spacer(minLength: 10)
            if let problem = model.problem {
                Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(rgb: 0xffc27c))
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                    .accessibilityLabel("Setup needs attention. \(problem)")
            } else if model.page == .review, let plan = model.plan {
                HStack(spacing: 10) {
                    Image(systemName: "keyboard").foregroundStyle(accent)
                    Text("Profile \(plan.device.profile + 1)")
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(soft)
                    Text("Layer \(plan.pairing.layer)").foregroundStyle(accent)
                    Spacer()
                    Text(plan.device.usb ? "USB" : "Bluetooth").foregroundStyle(soft)
                }.font(.system(size: 13, weight: .semibold))
                    .padding(14).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            } else if model.page == .finish {
                VStack(spacing: 13) {
                    HStack(spacing: 12) {
                        Image(systemName: model.access ? "checkmark.circle.fill" : "hand.raised.fill")
                            .foregroundStyle(model.access ? Color.mint : accent).font(.title3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.access ? "Device Control enabled" : "Device Control").font(
                                .system(size: 13, weight: .semibold))
                            Text("For scrolling, answers and shortcuts").font(.system(size: 12)).foregroundStyle(
                                soft)
                        }
                        Spacer()
                        if !model.access { Button("Allow…") { model.allow() }.controlSize(.regular) }
                    }
                    Toggle(
                        "Open ThreadDial at login",
                        isOn: Binding(get: { model.atLogin }, set: { model.launchAtLogin($0) })
                    )
                    .toggleStyle(LoginSwitch()).frame(maxWidth: .infinity, alignment: .leading)
                }.padding(14).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            } else {
                Label("No keys change until you confirm.", systemImage: "lock")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(soft)
            }
            Spacer(minLength: 10)
            if !model.onDiskImage || model.page != .connect {
                Button(action: proceed) {
                    HStack(spacing: 9) {
                        if model.progress != nil { ProgressView().controlSize(.small) }
                        Text(cta)
                        if model.progress == nil {
                            Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold))
                        }
                    }
                }.buttonStyle(PrimaryButton()).disabled(model.progress != nil)
            }
            HStack(spacing: 16) {
                if model.page == .review {
                    Button("Back") {
                        model.page = .connect
                        model.plan = nil
                    }
                } else if model.page == .finish {
                    if model.hostAvailable {
                        Text("Find the six dots in your menu bar").foregroundStyle(soft)
                    } else {
                        Link("Get T3 Code for Mac", destination: URL(string: "https://t3.codes/")!)
                    }
                } else {
                    Button("Try the demo") { model.demo() }
                    if model.canReauthorize {
                        Button("Authorize again") { model.connect(again: true) }
                    } else if model.inputAvailable {
                        Link("Get Input", destination: URL(string: "https://www.worklouder.cc/input")!)
                    }
                }
            }.font(.system(size: 13, weight: .medium)).buttonStyle(.plain).foregroundStyle(accent)
                .tint(accent).disabled(model.progress != nil).padding(.top, 17)
        }.padding(.horizontal, 34).padding(.bottom, 24).padding(.top, 39)
            .frame(width: 486, height: 580).foregroundStyle(Color.white)
            .background(LinearGradient(colors: [Color(rgb: 0x232330), plum], startPoint: .top, endPoint: .bottom))
            .preferredColorScheme(.dark).tint(accent)
    }
}
