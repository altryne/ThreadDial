import AppKit
import ApplicationServices

enum MicTarget: String {
    case t3 = "T3"
    case hex = "Hex"
}

// Remember which app had the keyboard when the press arrived. Never deliver a
// delayed start to a new foreground app, or resolve a release as another toggle.
struct MicDestination: Equatable {
    let target: MicTarget
    let pid: pid_t

    init(bundleID: String?, pid: pid_t) {
        target = bundleID == Desktop.t3 ? .t3 : .hex
        self.pid = pid
    }

    @MainActor static var current: Self? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier > 0,
            app.processIdentifier != getpid()
        else { return nil }
        return Self(bundleID: app.bundleIdentifier, pid: app.processIdentifier)
    }

    @MainActor func checkFocus() throws {
        guard self == Self.current else { throw MicroError("The active app changed. Press the mic again.") }
    }

    @MainActor func start() async throws -> MicRecording? {
        try checkFocus()
        switch target {
        case .t3: return try await T3Mic.start()
        case .hex: return try await HexMic.start(from: self)
        }
    }
}

@MainActor final class MicRecording {
    let target: MicTarget
    let available: () -> Bool
    let stop: () async throws -> Void
    let isLive: () async -> Bool?

    init(
        _ target: MicTarget, available: @escaping () -> Bool = { true },
        stop: @escaping () async throws -> Void, isLive: @escaping () async -> Bool?
    ) {
        self.target = target
        self.available = available
        self.stop = stop
        self.isLive = isLive
    }
}

@MainActor final class Microphone {
    typealias Start = (MicDestination) async throws -> MicRecording?
    private let start: Start
    private var recording: MicRecording?
    private var startedByThisPress = false
    private var queue: Task<Void, Never>?
    private var checking = false
    var onChange: (MicTarget?) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }
    var onLog: (String) -> Void = { _ in }
    var active: MicTarget? { recording?.target }

    init(start: @escaping Start = { try await $0.start() }) { self.start = start }

    // Keep edges in arrival order even if the release beats recorder startup.
    @discardableResult func receive(_ signal: MicSignal, at destination: MicDestination?) -> Task<Void, Never> {
        let previous = queue
        let next = Task { [weak self] in
            await previous?.value
            await self?.handle(signal, at: destination)
        }
        queue = next
        return next
    }

    private func handle(_ signal: MicSignal, at destination: MicDestination?) async {
        // A quit or relaunch retires the old session. A release must never touch
        // a fresh instance of the app, and the next press should still work.
        if let recording, !recording.available() { clear(recording) }
        do {
            switch signal {
            case .down, .tap:
                startedByThisPress = false
                if let recording {
                    try await finish(recording)
                    return
                }
                guard let destination else { throw MicroError("Focus the app you want to dictate into") }
                guard let session = try await start(destination) else {
                    onLog("\(destination.target.rawValue) · stopped existing recording")
                    return
                }
                recording = session
                startedByThisPress = signal == .down
                onChange(session.target)
                onLog("\(session.target.rawValue) · started")
            case .up(let held):
                let shouldStop = held && startedByThisPress
                startedByThisPress = false
                if shouldStop, let recording { try await finish(recording) }
            case .disconnected:
                startedByThisPress = false
                if let recording { try await finish(recording) }
            }
        } catch {
            onError((error as? MicroError)?.description ?? "Check your microphone")
        }
    }

    private func finish(_ session: MicRecording) async throws {
        try await session.stop()
        clear(session)
    }

    private func clear(_ session: MicRecording) {
        guard recording === session else { return }
        recording = nil
        startedByThisPress = false
        onChange(nil)
        onLog("\(session.target.rawValue) · stopped")
    }

    // The user can also stop with Escape, the app's own button or Hex's hotkey.
    func refresh() async {
        guard !checking, let session = recording else { return }
        checking = true
        defer { checking = false }
        if !session.available() {
            clear(session)
            return
        }
        if await session.isLive() == false { clear(session) }
    }
}

enum T3MicControl: Equatable {
    case ready, starting, recording, saving
    init?(_ label: String) {
        switch label {
        case "Start voice input", "Record audio": self = .ready
        case "Starting…": self = .starting
        case "Stop voice input": self = .recording
        case "Saving…", "Transcribing…", "Cleaning up…": self = .saving
        default: return nil
        }
    }
}

// Scope the stop to the original composer's mic. A second shortcut could start
// another recording after Escape, or act on a different thread or terminal.
@MainActor private struct T3Mic {
    let form: AXUIElement
    let original: AXUIElement

    func button() -> AXUIElement? {
        if T3MicControl(original.axName) != nil { return original }
        return form.search("AXButtonSearchKey", limit: 180).first {
            T3MicControl($0.axName) != nil && $0.frame.height > 3
        }
    }

    var state: T3MicControl? { button().flatMap { T3MicControl($0.axName) } }

    static func start() async throws -> MicRecording? {
        guard AXIsProcessTrusted() else { throw MicroError("Enable Device Control for ThreadDial") }
        guard ModelMenu.current() == nil else { throw MicroError("Close Choose Model to record in T3") }
        let composer = try T3Window().composer()
        try composer.validate()
        guard
            let button = composer.buttons.first(where: {
                T3MicControl($0.axName) != nil && $0.frame.height > 3
            })
        else { throw MicroError("Open the T3 message box to record") }
        let mic = T3Mic(form: composer.form, original: button)
        try composer.view.guardCurrent()
        switch T3MicControl(button.axName) {
        case .recording:
            try await mic.finish()
            return nil
        case .ready:
            try button.press()
        default:
            throw MicroError("T3 is still processing voice input")
        }
        // T3 briefly replaces the mic with a progress button during warmup.
        for _ in 0..<80 {
            if mic.state == .recording {
                return MicRecording(
                    .t3, available: { !composer.view.app.isTerminated }, stop: { try await mic.finish() },
                    isLive: {
                        guard let state = mic.state else { return nil }
                        return state == .recording || state == .starting
                    })
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        throw MicroError("Check T3’s voice input button")
    }

    func finish() async throws {
        guard let button = button() else { throw MicroError("Check the mic in the original T3 window") }
        switch T3MicControl(button.axName) {
        case .ready, .saving: return
        case .recording: try button.press()
        default: throw MicroError("Check T3’s voice input button")
        }
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 25_000_000)
            if state != .recording { return }
        }
        throw MicroError("T3 is still recording. Use Stop voice input.")
    }
}
