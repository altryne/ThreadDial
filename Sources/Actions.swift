import AppKit
import ApplicationServices

enum Desktop {
    static let t3 = "com.t3tools.t3code"
    static let sky = "com.openai.sky.dive"
    static let input = "it.focusense.input-app"
    static func app(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { !$0.isTerminated })
    }
    static func url(_ id: String) -> URL? {
        if let path = app(id)?.bundleURL { return path }
        if id == sky {
            let installed = home.appendingPathComponent(".codex/skydive/Skydive.app")
            if Bundle(url: installed)?.bundleIdentifier == sky { return installed }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }
    @MainActor @discardableResult static func show(_ id: String, activate: Bool = true) async throws
        -> NSRunningApplication
    {
        guard let target = url(id) else { throw MicroError("App is not installed") }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = activate
        cfg.addsToRecentItems = false
        return try await NSWorkspace.shared.openApplication(at: target, configuration: cfg)
    }
    @MainActor static func navigate(_ link: URL) async throws {
        guard let target = url(t3), link.scheme == "t3code", ["threads", "new"].contains(link.host ?? "") else {
            throw MicroError("T3 Code is not available")
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.addsToRecentItems = false
        _ = try await NSWorkspace.shared.open([link], withApplicationAt: target, configuration: cfg)
    }
    // T3 may mark a background thread as visited. Only read the T3 window's title
    // when opening or showing the picker. Never inspect its conversation contents.
    static func threadWindowTitle() -> String? {
        guard AXIsProcessTrusted(), let target = app(t3) else { return nil }
        let root = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.12)
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let window = attribute(root, attr), CFGetTypeID(window) == AXUIElementGetTypeID(),
                let title = attribute(window as! AXUIElement, kAXTitleAttribute) as? String, !title.isEmpty
            {
                return title
            }
        }
        return nil
    }
    static func askForAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    // No system-wide keystrokes. Always target one already-identified application.
    static func chord(_ key: CGKeyCode, flags: CGEventFlags, app: NSRunningApplication) -> Bool {
        guard AXIsProcessTrusted(), !app.isTerminated, [t3, sky].contains(app.bundleIdentifier ?? ""),
            let source = CGEventSource(stateID: .privateState),
            let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }
        down.flags = flags
        up.flags = flags
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
        return true
    }
    @MainActor static func focusT3() async throws -> NSRunningApplication {
        var target = app(t3)
        if target?.isActive != true {
            target = try await show(t3)
            for _ in 0..<25 {
                if target?.isActive == true { break }
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let target, target.isActive else { throw MicroError("Focus T3 Code to use this key") }
        return target
    }
    @MainActor static func shortcut(_ id: String) async throws {
        guard AXIsProcessTrusted() else { throw MicroError("Enable Device Control for ThreadDial first") }
        let key: CGKeyCode
        let flags: CGEventFlags
        switch id {
        case "threaddial.palette":
            key = 45
            flags = [.maskCommand, .maskAlternate]  // New thread without a project
        case "threaddial.model":
            key = 46
            flags = [.maskCommand, .maskShift]  // M
        case "threaddial.terminal":
            key = 38
            flags = [.maskCommand]  // J
        default: throw MicroError("Unknown T3 action")
        }
        let target = try await focusT3()
        if id == "threaddial.palette", let view = try? T3Window(), let focus = view.focus,
            focus.role == "AXTextArea", !focus.classes.contains("composer-tiptap")
        {
            try view.composer().takeFocus()
        }
        guard chord(key, flags: flags, app: target) else { throw MicroError("T3 shortcut was unavailable") }
    }
}
func attribute(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, key as CFString, &value) == .success ? value : nil
}
private func axLabel(_ el: AXUIElement) -> String {
    [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
        .compactMap { attribute(el, $0) as? String }.filter { !$0.isEmpty }.joined(separator: " | ")
}

enum VoiceState: String, Codable {
    case off = "Off"
    case ready = "Ready"
    case starting = "Connecting"
    case live = "Connected"
    case muted = "Muted"
    case stopping = "Disconnecting"
    case unknown = "Check Skydive"
    case denied = "Device Control needed"
    var engaged: Bool { [.starting, .live, .muted, .stopping].contains(self) }
    var light: Light {
        switch self {
        case .live: return Light(0x00f3aa, 1)
        case .starting, .stopping: return Light(0x1ee2d8, 1, effect: 4, speed: 0.8)
        case .denied, .unknown, .muted: return Light(0xff970f, 0.65)
        case .off, .ready: return Light(0x9651ff, 0.58)
        }
    }
}
struct VoiceSnapshot {
    var app: NSRunningApplication?
    var state: VoiceState
    typealias Button = () -> Bool
    var stop: Button?
    var start: Button?
    var cancel: Button?
    static func classify(_ labels: [String], hasWindow: Bool) -> VoiceState {
        let options = labels.map { $0.lowercased() }
        func found(_ term: String) -> Bool { options.contains(where: { $0.contains(term) }) }
        if found("cancel voice connection") || found("starting voice") { return .starting }
        if found("unmute microphone") { return .muted }
        if found("speak to skydive") || found("start listening") { return .ready }
        if found("mute microphone") || found("expand voice input") || found("collapse voice input") {
            return .live
        }
        if found("disconnectbutton") || found("disconnect skydive") || found("stop skydive")
            || found("stop and hide composer")
        {
            return .unknown
        }
        return hasWindow && found("voice input") ? .unknown : .off
    }
    static func read() -> VoiceSnapshot {
        guard AXIsProcessTrusted() else { return .init(state: .denied) }
        guard let app = Desktop.app(Desktop.sky) else { return .init(state: .off) }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        guard let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] else {
            return .init(app: app, state: .unknown)
        }
        if windows.isEmpty { return .init(app: app, state: .off) }
        var queue = windows
        var i = 0
        var buttons = [(AXUIElement, String)]()
        while i < queue.count && i < 320 {
            let el = queue[i]
            i += 1
            let role = attribute(el, kAXRoleAttribute) as? String ?? ""
            if ["AXButton", "AXCheckBox", "AXRadioButton", "AXToggle"].contains(role) {
                let label = axLabel(el).lowercased()
                if !label.isEmpty { buttons.append((el, label)) }
            } else if ["AXTextArea", "AXStaticText", "AXImage", "AXTextField", "AXWebArea", "AXMenu"].contains(
                role)
            {
                continue
            }
            if let children = attribute(el, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children)
            }
        }
        func button(_ names: [String]) -> Button? {
            for name in names {
                if let pair = buttons.first(where: {
                    $0.1.contains(name) && (attribute($0.0, kAXEnabledAttribute) as? Bool) != false
                }) {
                    let element = pair.0
                    return { AXUIElementPerformAction(element, kAXPressAction as CFString) == .success }
                }
            }
            return nil
        }
        return .init(
            app: app, state: classify(buttons.map { $0.1 }, hasWindow: true),
            stop: button(["stop skydive", "stop and hide composer", "disconnectbutton", "disconnect skydive"]),
            start: button(["speak to skydive", "start listening"]),
            cancel: button(["cancel voice connection"]))
    }
}

@MainActor final class Skydive {
    private(set) var state: VoiceState = .off
    private(set) var busy = false
    private var cancelRequested = false
    private let read: () -> VoiceSnapshot
    private let open: @MainActor () async throws -> Void
    private let pause: (UInt64) async -> Void
    init(
        read: @escaping () -> VoiceSnapshot = VoiceSnapshot.read,
        open: @escaping @MainActor () async throws -> Void = { _ = try await Desktop.show(Desktop.sky) },
        pause: @escaping (UInt64) async -> Void = { ms in try? await Task.sleep(nanoseconds: ms * 1_000_000) }
    ) {
        self.read = read
        self.open = open
        self.pause = pause
    }
    var onChange: () -> Void = {}
    var onError: (String) -> Void = { _ in }
    func set(_ next: VoiceState) {
        guard state != next else { return }
        state = next
        onChange()
    }
    func refresh() {
        guard !busy else { return }
        set(read().state)
    }
    func toggle() async {
        if busy {
            // A second tap while the voice window is opening must still cancel the connection.
            if state == .starting {
                cancelRequested = true
                set(.stopping)
            }
            return
        }
        busy = true
        cancelRequested = false
        defer {
            busy = false
            cancelRequested = false
        }
        let current = read()
        if current.state == .denied {
            set(.denied)
            Desktop.askForAccess()
            return
        }
        if current.state.engaged || (current.state == .unknown && current.stop != nil) {
            await stop(current)
            return
        }
        if current.state == .unknown {
            set(.unknown)
            onError("Check the Skydive window")
            return
        }
        set(.starting)
        var didPress = false
        do {
            if current.state == .ready {
                current.app?.activate()
                didPress = current.start?() == true
            } else {
                try await open()
            }
            var last: VoiceState = .off
            for i in 0..<42 {
                await pause(145)
                let check = read()
                last = check.state
                if cancelRequested {
                    if last.engaged || check.stop != nil || check.cancel != nil {
                        await stop(check)
                        return
                    }
                    if last == .ready && !didPress {
                        set(.ready)
                        return
                    }
                    continue
                }
                if last == .live || last == .muted {
                    set(last)
                    return
                }
                if last == .starting {
                    set(.starting)
                    return
                }
                if last == .ready && !didPress && i >= 2 {
                    check.app?.activate()
                    didPress = check.start?() == true
                    if !didPress, let target = check.app, target.isActive {
                        didPress = Desktop.chord(2, flags: .maskCommand, app: target)
                    }
                }
            }
            set(last)
            if !cancelRequested || (last != .off && last != .ready) { onError("Couldn’t confirm Skydive voice") }
        } catch {
            set(.off)
            onError("Couldn’t open Skydive")
        }
    }
    private func stop(_ current: VoiceSnapshot) async {
        set(.stopping)
        let pressed = current.stop?() == true || current.cancel?() == true
        var last = current.state
        for i in 0..<18 {
            await pause(120)
            let check = read()
            last = check.state
            if last == .off || last == .ready {
                set(last)
                return
            }
            if (i == 1 && !pressed) || i == 8, let app = check.app,
                app.processIdentifier == current.app?.processIdentifier
            {
                if check.stop?() != true, check.cancel?() != true, check.state.engaged {
                    // Skydive's emergency stop. Never post Escape to other apps.
                    _ = Desktop.chord(53, flags: [], app: app)
                    await pause(75)
                    _ = Desktop.chord(53, flags: [], app: app)
                }
            }
        }
        set(last)
        onError("Check Skydive and press Stop if still connected")
    }
}
