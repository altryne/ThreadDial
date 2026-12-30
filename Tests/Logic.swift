import Foundation
import SQLite3

@main struct Logic {
    static func row(_ id: Int, _ phase: Phase = .idle) -> Conversation {
        .init(id: "t\(id)", title: "Thread \(id)", phase: phase, activity: String(format: "%04d", id), visited: "")
    }
    @MainActor static func main() async throws {
        var checks = 0
        func check(_ value: Bool, _ name: String) {
            checks += 1
            if !value { fatalError("FAILED " + name) }
        }
        try DatabaseChecks.run(check)
        try await LayerTests.run(check)
        ControlTests.run(check)
        try await MicTests.run(check)
        var bank = ThreadBank()
        check(bank.turn(1) == nil && bank.pages == 1, "empty bank")
        let ten = (1...10).map { row($0) }
        var focus = ThreadBank()
        focus.update(ten)
        focus.selected = "t9"
        focus.followWindow("No project / Thread 2", syncPage: true)
        check(focus.selected == "t2" && focus.page == 1, "the window wins over last visited and locates its page")
        focus.returnToLive()
        check(
            focus.page == 0 && focus.offset(0)?.id == "t2",
            "at rest LEDs show work while the dial tracks the current T3 window")
        check(focus.turn(1)?.id == "t1" && focus.page == 1, "turning previews the neighbor of the open thread")
        focus.cancelPreview()
        check(focus.page == 0 && focus.preview == nil, "cancel preview restores live keys")
        focus.movePage(1)
        focus.movePage(-1)
        check(focus.offset(0)?.id == "t10", "manually browsing a page starts at its first physical key")
        focus.followWindow("No project / Thread 2", syncPage: false)
        check(focus.page == 0, "an explicit page choice stays put")
        _ = focus.turn(1)
        let preview = focus.previewID
        focus.followWindow("No project / Thread 7", syncPage: true)
        check(focus.previewID == preview && focus.selected == "t2", "late title updates never move a preview")
        focus.cancelPreview()
        focus.followWindow("T3 Code", syncPage: true)
        check(focus.selected == "t2", "unidentified windows leave the last selection alone")
        let duplicate = Conversation(
            id: "other", title: "Thread 2", phase: .working, activity: "", visited: "", project: "Other")
        focus.update(ten + [duplicate])
        focus.followWindow("Thread 2", syncPage: true)
        check(focus.selected == "t2", "ambiguous titles do not switch the dial")
        focus.followWindow("Other / Thread 2", syncPage: true)
        check(focus.selected == "other", "project disambiguates identical titles")
        bank.update(ten)
        check(bank.visible.map(\.id) == ["t10", "t9", "t8", "t7", "t6", "t5"], "most recent first")
        bank.update(ten.reversed())
        check(bank.visible[3].id == "t7", "order does not follow SQL")
        bank.update(ten + [row(11, .working)])
        check(
            bank.visible[5].id == "t11" && bank.visible[0].id == "t10",
            "new run replaces oldest idle without shifting neighbors")
        bank.update(ten + [row(11, .waiting)])
        check(bank.waiting == 1 && bank.working == 0, "question count replaces working count")
        check(bank.visible[5].phase == .waiting, "active to waiting preserves slot")
        check(bank.pages == 2, "round up page count")
        bank.movePage(-1)
        check(bank.visible.count == 5 && bank.page == 1, "short final page")
        bank.movePage(1)
        check(bank.page == 0, "wrap to live page")
        let nextPageID = bank.ordered[6].id
        let lastID = bank.ordered.last!.id
        bank.selected = "t11"
        check(bank.turn(1)?.id == nextPageID && bank.page == 1, "dial crosses page")
        check(bank.selected == "t11" && bank.preview?.id == nextPageID, "scrolling never opens a thread")
        bank.cancelPreview()
        check(bank.page == 0 && bank.preview == nil && bank.selected == "t11", "cancel restores the start page")
        bank.selected = "t10"
        check(bank.turn(-1)?.id == lastID, "dial wraps both ways")
        check(bank.offset(1)?.id == "t10", "forward label predicts page wrap")
        let originalOrder = bank.saved
        bank.update(ten + [row(11, .waiting), row(12, .working)])
        check(
            bank.preview?.id == lastID && bank.saved.prefix(originalOrder.count) == originalOrder[...],
            "new activity never moves the cursor")
        bank.movePage(-1)
        check(bank.preview?.id == bank.visible[4].id, "stick and dial keep the same key on the next page")
        bank.open("t10")
        check(bank.selected == "t10" && bank.preview == nil && bank.page == 0, "open commits only one choice")
        _ = bank.turn(-1)
        bank.update(ten)
        check(bank.preview == nil && bank.selected == "t10", "archiving a preview never retargets a click")
        check(
            Light.off.brightness == 0 && Light.off.color == 0 && Light.off.effect == 1,
            "empty keys use the supported black effect")
        bank.update([row(10), row(2, .finished)])
        check(bank.page == 0 && bank.visible.count == 2, "removal shrinks page")
        check(bank.waiting == 0 && bank.visible.last?.phase == .finished, "unread without a pending question")
        check(bank.visible[0].id == "t10", "home slot stable on shrink")
        for step in 0..<250 {
            let n = (step * 7) % 27 + 1
            let set = (0..<n).map { row($0, $0 % 3 == 0 ? .working : .idle) }
            bank.update(set.shuffled())
            check(
                Set(bank.saved) == Set(set.map(\.id)) && bank.saved.count == set.count,
                "every open thread appears exactly once")
            check(
                bank.ordered.prefix(6).filter { $0.phase == .working }.count == min(bank.working, 6),
                "active work takes priority")
        }
        let active = Phase.classify("running", needsReply: false, lastSeen: "", completed: "")
        check(active == .working && active.light.effect == 4, "working pulse")
        check(
            Phase.classify("running", needsReply: true, lastSeen: "", completed: "") == .waiting,
            "async input while active")
        check(
            Phase.classify("waiting", needsReply: false, lastSeen: "", completed: "") == Phase.waiting,
            "blocking approval")
        check(
            Phase.classify("completed", needsReply: false, lastSeen: "1", completed: "2") == Phase.finished,
            "new result")
        check(
            Phase.classify("completed", needsReply: false, lastSeen: "3", completed: "2") == Phase.idle,
            "already seen")
        check(Phase.classify("failed", needsReply: false, lastSeen: "", completed: "") == Phase.error, "failure")
        let special = Conversation(id: "mcp:a/b?c#d%z", title: "", phase: .working, activity: "", visited: "")
        check(
            special.link(environment: "here")?.absoluteString == "t3code://threads/here/mcp%3Aa%2Fb%3Fc%23d%25z",
            "path component escaping")
        var gate = KeyGate()
        check(gate.admit("threaddial.skydive", "press", now: 0), "first press")
        check(!gate.admit("threaddial.skydive", "release", now: 0.04), "no release action")
        check(!gate.admit("threaddial.skydive", "click", now: 0.1), "no click echo")
        check(gate.admit("threaddial.skydive", "press", now: 0.6), "second press disconnects")
        check(
            gate.admit("threaddial.next", "click", now: 1) && gate.admit("threaddial.next", "click", now: 1.024),
            "dial pulses")
        check(!gate.admit("threaddial.next", "invalid", now: 2), "ignore unknown action")
        var fromWire = KeyGate()
        func notification(_ id: String, _ event: String, _ now: TimeInterval, device: Int? = 1) -> PadEvent? {
            fromWire.action(
                for: ["action": event, "identifier": id, "deviceId": 1], activeDevice: device, now: now)
        }
        check(
            notification("threaddial.skydive", "press", 0, device: nil) == nil, "ignore keys on a different layer")
        check(notification("threaddial.thread.3", "click", 0, device: 2) == nil, "ignore another device")
        check(notification("threaddial.thread.15", "click", 0) == nil, "ignore unconfigured identifiers")
        check(notification("other", "press", 0) == nil, "ignore other integrations")
        check(
            notification("threaddial.skydive", "press", 1) == .key("threaddial.skydive"),
            "physical voice key press")
        check(notification("threaddial.skydive", "click", 2) == nil, "ignore hold echo")
        check(notification("threaddial.skydive", "release", 2.15) == nil, "long hold release")
        check(notification("threaddial.skydive", "click", 2.16) == nil, "no double toggle on long hold")
        check(notification("threaddial.skydive", "click", 3) == .key("threaddial.skydive"), "click-only keys work")
        check(
            notification("threaddial.thread.4", "click", 4) == .key("threaddial.thread.4"),
            "physical thread key matches map action")
        let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/Layer.json"))
        struct Layer: Decodable {
            struct Action: Decodable { let payload: [String: String] }
            let smartActions: [Action]
        }
        let exported = try JSONDecoder().decode(Layer.self, from: data)
        let assigned = Set(exported.smartActions.compactMap { $0.payload["id"] })
        check(assigned.count == 20 && KeyGate.allowed == assigned, "native app matches all Input smart actions")
        for (index, id) in assigned.sorted().enumerated() {
            let expected: PadEvent =
                ["threaddial.focus", "threaddial.dictate"].contains(id) ? .mic(.tap) : .key(id)
            check(
                notification(id, "click", Double(index + 10)) == expected,
                "all 20 identifiers reach the right handler")
        }
        func voice(_ labels: [String]) -> VoiceState { VoiceSnapshot.classify(labels, hasWindow: !labels.isEmpty) }
        check(voice([]) == .off, "no overlay")
        check(voice(["Stop Skydive", "Speak to Skydive"]) == .ready, "dormant window")
        check(voice(["Start listening", "Expand voice input"]) == .ready, "stale expanded window")
        check(voice(["Starting voice", "Stop Skydive"]) == .starting, "opening voice")
        check(voice(["Cancel voice connection"]) == .starting, "cancel connecting")
        check(voice(["Mute microphone", "Stop Skydive"]) == .live, "mic active")
        check(voice(["Unmute microphone", "Stop Skydive"]) == .muted, "muted is still a session")
        check(voice(["Unmute Remote Playback"]) == .off, "remote playback is unrelated")
        check(voice(["Stop Skydive"]) == .unknown, "ambiguous state never starts another connection")
        check(voice(["Disconnect Skydive"]) == .unknown, "a stop target must never relaunch")
        await ToggleTests.run(check)
        print("Passed \(checks) state, slot, input and voice checks")
    }
}
