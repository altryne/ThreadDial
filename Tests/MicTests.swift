import Foundation

@MainActor enum MicTests {
    static func run(_ check: (Bool, String) -> Void) async throws {
        var gate = KeyGate()
        let left = "threaddial.focus"
        let right = "threaddial.dictate"
        func key(_ key: String, _ action: String, _ t: Double, device: Int? = 3) -> PadEvent? {
            gate.action(for: ["deviceId": 3, "identifier": key, "action": action], activeDevice: device, now: t)
        }
        check(key(right, "press", 0, device: nil) == nil, "mic disabled on other layers")
        check(key(left, "press", 0, device: 1) == nil, "unpaired mic ignored")
        check(key(left, "release", 0) == nil, "stray release ignored")
        check(key(right, "unknown", 0) == nil, "no implicit toggles")
        // Timing observed from the two switches under the same wide key.
        check(key(left, "press", 1) == .mic(.down), "record on the first down")
        check(key(right, "press", 1.002) == nil, "center press doesn't start twice")
        check(key(left, "release", 1.082) == nil, "one switch still pressed")
        check(key(right, "release", 1.083) == .mic(.up(held: false)), "83 ms tap")
        check(key(left, "click", 1.09) == nil, "ignore click echo")
        check(key(right, "press", 1.31) == .mic(.down), "accept a second tap")
        check(key(left, "press", 1.313) == nil, "either switch order")
        check(key(right, "press", 3) == nil, "ignore repeats during a long hold")
        check(key(left, "click", 3.1) == nil, "ignore mid-hold click")
        check(key(left, "release", 3.3) == nil, "wait for both releases")
        check(key(right, "release", 3.301, device: 4) == nil, "another device cannot stop it")
        check(key(right, "release", 3.302) == .mic(.up(held: true)), "stop on long release")
        check(key(right, "click", 3.303) == nil, "release can't restart")
        check(key(right, "release", 3.305) == nil, "duplicate release")
        check(key(left, "press", 4) == .mic(.down), "left edge alone is a mic")
        check(key(left, "release", 4.349) == .mic(.up(held: false)), "tap just under cutoff")
        check(key(right, "press", 5) == .mic(.down), "right edge alone is a mic")
        check(key(right, "release", 5.35) == .mic(.up(held: true)), "350 ms hold cutoff")
        check(key(left, "click", 6) == .mic(.tap), "click-only firmware")
        check(key(right, "click", 6.003) == nil, "click-only split echo")
        check(key("threaddial.skydive", "press", 7) == .key("threaddial.skydive"), "Skydive stays separate")
        check(key("threaddial.skydive", "release", 8) == nil, "Skydive ignores holds")

        let t3 = MicDestination(bundleID: Desktop.t3, pid: 12)
        let other = MicDestination(bundleID: "com.apple.TextEdit", pid: 24)
        check(t3.target == .t3 && other.target == .hex, "route from foreground app")
        check(T3MicControl("Record audio") == .ready, "native T3 raw audio mic")
        check(T3MicControl("Start voice input") == .ready, "native T3 dictation mic")
        check(T3MicControl("Stop voice input") == .recording, "exact T3 voice stop")
        for label in [
            "Stop generation", "Stop Skydive", "Queue message", "Submit answer", "Cancel recording",
            "Send message", "Stop", "Retry transcription",
        ] {
            check(T3MicControl(label) == nil, "never press \(label) as a voice control")
        }

        for origin in [t3, other] {
            let alternate = origin == t3 ? other : t3
            var events = [String]()
            var live = true
            let mic = Microphone { destination in
                let target = destination.target
                events.append("start \(target.rawValue)")
                await Task.yield()
                return MicRecording(target, stop: { events.append("stop \(target.rawValue)") }, isLive: { live })
            }
            let expected = ["start \(origin.target.rawValue)", "stop \(origin.target.rawValue)"]
            mic.receive(.down, at: origin)
            await mic.receive(.up(held: false), at: origin).value
            check(
                mic.active == origin.target && events == Array(expected.prefix(1)), "tap leaves recording running")
            mic.receive(.down, at: origin)
            await mic.receive(.up(held: false), at: origin).value
            check(mic.active == nil && events == expected, "second tap stops")
            events = []
            mic.receive(.down, at: origin)
            await mic.receive(.up(held: true), at: alternate).value
            check(mic.active == nil && events == expected, "release before start completes uses original recorder")
            events = []
            mic.receive(.tap, at: origin)
            mic.receive(.down, at: alternate)
            await mic.receive(.up(held: true), at: alternate).value
            check(mic.active == nil && events == expected, "holding while latched cannot restart")
            events = []
            mic.receive(.down, at: origin)
            await mic.receive(.disconnected, at: nil).value
            await mic.receive(.up(held: true), at: nil).value
            check(mic.active == nil && events == expected, "unplug in mid-hold ends the recording once")
            events = []
            await mic.receive(.down, at: origin).value
            live = false
            await mic.refresh()
            await mic.receive(.up(held: true), at: origin).value
            check(
                mic.active == nil && events.count == 1, "manual cancellation does not start or stop anything else")
        }

        var present = true
        var stopsAfterQuit = 0
        let relaunch = Microphone { origin in
            MicRecording(
                origin.target, available: { present },
                stop: { stopsAfterQuit += 1 }, isLive: { true })
        }
        await relaunch.receive(.down, at: t3).value
        present = false
        await relaunch.receive(.up(held: true), at: other).value
        check(relaunch.active == nil && stopsAfterQuit == 0, "release ignores an exited app")
        present = true
        await relaunch.receive(.tap, at: other).value
        check(relaunch.active == .hex, "record again after the original app quit")
        present = false
        await relaunch.refresh()
        check(relaunch.active == nil && stopsAfterQuit == 0, "app exit clears a latched recording")

        var failedStarts = 0
        var errors = 0
        let failed = Microphone { _ in
            failedStarts += 1
            throw MicroError("start failed")
        }
        failed.onError = { _ in errors += 1 }
        failed.receive(.down, at: other)
        await failed.receive(.up(held: true), at: t3).value
        check(failedStarts == 1 && errors == 1 && failed.active == nil, "failed hold never retries on release")
        let manual = Microphone { _ in nil }
        manual.receive(.down, at: t3)
        await manual.receive(.up(held: true), at: other).value
        check(manual.active == nil, "stopping an existing manual recording doesn't arm the release")

        var requests = [HexControl.Command]()
        func send(_ cmd: HexControl.Command) async throws -> String {
            requests.append(cmd)
            switch cmd {
            case .state: return "mode=listening secure=false"
            case .start: return "ok starting"
            case .stop: return "ok stopping"
            }
        }
        let hidden = HexState("mode=hidden draft_ready=false visible=false asr=ready secure=false pause=false")!
        let active = HexState("mode=listening secure=false")!
        check(hidden.recording == false && active.recording == true, "Hex understands local recorder state")
        check(HexState("err unavailable") == nil, "unknown reply can't start dictation")
        let session = try await HexMic.begin(hidden, send: send)
        check(session?.target == .hex && requests == [.start], "Hex starts with one explicit start")
        try await session?.stop()
        check(requests == [.start, .stop], "Hex stop can never toggle on")
        requests = []
        let existing = try await HexMic.begin(active, send: send)
        check(requests == [.stop] && existing == nil, "manual Hex session stops on a tap")
        requests = []
        for value in ["mode=hidden secure=true", "mode=processing secure=false", "mode=unknown secure=false"] {
            do {
                _ = try await HexMic.begin(HexState(value)!, send: send)
                check(false, "unsafe destination refused")
            } catch { check(requests.isEmpty, "no dictation in secure or busy states") }
        }
    }
}
