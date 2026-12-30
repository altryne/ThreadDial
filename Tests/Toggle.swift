import Foundation

// The tests use ordinary closures for all controls. No app, microphone or service is opened.
@MainActor enum ToggleTests {
    final class Fake {
        var state = VoiceState.off
        var launches = 0, starts = 0, stops = 0, cancels = 0
        var onOpen = VoiceState.starting
        var onStop = VoiceState.off
        var onStart = VoiceState.live
        var allowStop = true
        var onWait: (() async -> Void)?
        func snapshot() -> VoiceSnapshot {
            var snap = VoiceSnapshot(state: state)
            if state == .ready {
                snap.start = {
                    self.starts += 1
                    self.state = self.onStart
                    return true
                }
            }
            if state == .starting {
                snap.cancel = {
                    self.cancels += 1
                    self.state = self.onStop
                    return true
                }
            }
            if allowStop && (state == .live || state == .muted || state == .unknown) {
                snap.stop = {
                    self.stops += 1
                    self.state = self.onStop
                    return true
                }
            }
            return snap
        }
        @MainActor func controller() -> Skydive {
            Skydive(
                read: snapshot,
                open: {
                    self.launches += 1
                    self.state = self.onOpen
                }, pause: { _ in await self.onWait?() })
        }
    }
    static func run(_ check: (Bool, String) -> Void) async {
        let a = Fake()
        let s = a.controller()
        var events = [VoiceState]()
        var errors = [String]()
        s.onChange = { [weak s] in if let s { events.append(s.state) } }
        s.onError = { errors.append($0) }
        await s.toggle()
        check(a.launches == 1 && s.state == .starting, "open a hidden launcher exactly once")
        a.state = .live
        s.refresh()
        check(s.state == .live && s.state.light.color == 0x00f3aa, "connect turns the indicator mint")
        await s.toggle()
        check(a.stops == 1 && s.state == .off && a.launches == 1, "second tap stops")
        check(
            events == [.starting, .live, .stopping, .off] && errors.isEmpty,
            "indicator reflects connection transitions")
        a.state = .muted
        await s.toggle()
        check(a.stops == 2 && a.launches == 1 && s.state == .off, "muted session disconnects without unmuting")
        a.state = .starting
        await s.toggle()
        check(a.cancels == 1 && s.state == .off && a.launches == 1, "second tap cancels an in-progress start")
        a.state = .ready
        await s.toggle()
        check(
            a.starts == 1 && s.state == .live && a.launches == 1,
            "use existing voice action without opening a second window")
        a.onStop = .ready
        await s.toggle()
        check(s.state == .ready && a.stops == 3, "accept a return to the dormant composer")
        a.state = .unknown
        await s.toggle()
        check(a.stops == 4 && a.launches == 1, "only disconnect if the stop button exists and state is uncertain")
        a.state = .unknown
        a.allowStop = false
        await s.toggle()
        check(!errors.isEmpty && a.launches == 1 && a.starts == 1, "unknown state never starts voice")
        let b = Fake()
        let slow = b.controller()
        b.onOpen = .off
        b.onWait = { [weak slow, weak b] in
            b?.onWait = nil
            await slow?.toggle()
            b?.state = .starting
        }
        await slow.toggle()
        check(
            b.launches == 1 && b.cancels == 1 && slow.state == .off && !slow.busy,
            "cancel while waiting for a slow window")
        let c = Fake()
        let dormant = c.controller()
        c.onOpen = .ready
        await dormant.toggle()
        check(c.launches == 1 && c.starts == 1 && dormant.state == .live, "dormant launch resumes exactly once")
        c.onStop = .live
        var error = false
        dormant.onError = { _ in error = true }
        await dormant.toggle()
        check(
            error && dormant.state == .live && c.launches == 1,
            "failed disconnect warns and never claims voice is off")
        let d = Fake()
        let unavailable = d.controller()
        d.onOpen = .off
        error = false
        unavailable.onError = { _ in error = true }
        await unavailable.toggle()
        check(error && d.launches == 1 && unavailable.state == .off, "connection timeout never retries a launch")
    }
}
