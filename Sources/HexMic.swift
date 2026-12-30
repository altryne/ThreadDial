import AppKit
import Darwin

// Hex 4's per-user local control socket. Use explicit start and stop commands.
// Hex owns the audio, transcription, text insertion and clipboard handling.
struct HexControl {
    enum Command: String { case state, start, stop }
    let pid: pid_t
    let path: String

    init(pid: pid_t, path: String = home.appendingPathComponent(".blood-hex/ctl.sock").path) {
        self.pid = pid
        self.path = path
    }

    func request(_ command: Command) async throws -> String {
        let error = MicroError("Couldn’t reach Hex. Check that Hex is running.")
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw error }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 0, tv_usec: 700_000)
        var enabled: Int32 = 1
        for option in [SO_RCVTIMEO, SO_SNDTIMEO] {
            guard setsockopt(fd, SOL_SOCKET, option, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
            else { throw error }
        }
        guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0
        else { throw error }

        var addr = sockaddr_un()
        let bytes = Array(path.utf8) + [UInt8(0)]
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { throw error }
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        var peer = pid_t(0)
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard connected == 0, getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &length) == 0,
            peer == pid, peer > 0
        else { throw error }

        let line = Array((command.rawValue + "\n").utf8)
        let sent = line.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
        guard sent == line.count else { throw error }
        shutdown(fd, SHUT_WR)
        var response = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 512)
        while response.count < 4096 {
            let count = recv(fd, &buf, buf.count, 0)
            guard count >= 0 else { throw error }
            if count == 0 { break }
            response.append(contentsOf: buf.prefix(count))
            if response.contains(10) { break }
        }
        guard !response.isEmpty, response.count <= 4096 else { throw error }
        return String(decoding: response.prefix { $0 != 10 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}

struct HexState {
    let mode: String
    let secure: Bool

    init?(_ response: String) {
        let fields = response.split(whereSeparator: \.isWhitespace)
        guard let field = fields.first(where: { $0.hasPrefix("mode=") }),
            fields.contains("secure=false") || fields.contains("secure=true")
        else { return nil }
        mode = String(field.dropFirst("mode=".count))
        secure = fields.contains("secure=true")
    }
    var recording: Bool? {
        switch mode {
        case "listening", "recording": return true
        case "hidden", "idle", "processing", "error": return false
        default: return nil
        }
    }
}

@MainActor enum HexMic {
    static let bundleID = "anomaly.hex"

    static func start(from destination: MicDestination) async throws -> MicRecording? {
        let app: NSRunningApplication
        if let running = Desktop.app(bundleID) {
            app = running
        } else {
            app = try await Desktop.show(bundleID, activate: false)
        }
        let control = HexControl(pid: app.processIdentifier)
        let send: (HexControl.Command) async throws -> String = { try await control.request($0) }
        // The menu-bar app can finish launching just before it publishes its socket.
        var state: HexState?
        let deadline = ProcessInfo.processInfo.systemUptime + 1.1
        repeat {
            if let response = try? await send(.state), let current = HexState(response) {
                state = current
                break
            }
            try await Task.sleep(nanoseconds: 65_000_000)
        } while ProcessInfo.processInfo.systemUptime < deadline
        guard let state else { throw MicroError("Hex isn’t ready. Open Hex and try again.") }
        try destination.checkFocus()
        return try await begin(state, available: { !app.isTerminated }, send: send)
    }

    static func begin(
        _ state: HexState, available: @escaping () -> Bool = { true },
        send: @escaping (HexControl.Command) async throws -> String
    )
        async throws -> MicRecording?
    {
        let finish = {
            let reply = try await send(.stop)
            guard ["ok stopping", "ok stopped", "ok idle", "err not recording"].contains(reply)
            else { throw MicroError("Check Hex and stop dictation there") }
        }
        if state.recording == true {
            try await finish()
            return nil
        }
        guard !state.secure else { throw MicroError("Hex can’t dictate into a secure field") }
        guard ["hidden", "idle", "error"].contains(state.mode) else { throw MicroError("Hex is busy") }
        let reply = try await send(.start)
        guard reply == "ok starting" || reply == "ok started" else {
            throw MicroError("Hex couldn’t start dictation")
        }
        let issued = ProcessInfo.processInfo.systemUptime
        return MicRecording(
            .hex, available: available, stop: finish,
            isLive: {
                guard ProcessInfo.processInfo.systemUptime - issued > 0.65,
                    let response = try? await send(.state)
                else { return nil }
                return HexState(response)?.recording
            })
    }
}
