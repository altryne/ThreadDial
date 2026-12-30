import AppKit

enum ControlTests {
    static func run(_ check: (Bool, String) -> Void) {
        checkPicker(check)
        var example = Example.suggestion
        example.advance()
        check(example == .draft, "first press accepts without sending")
        example.advance()
        check(example == .sent, "second press simulates sending")
        example.advance()
        check(example == .suggestion, "reset the interactive demo")
        for label in [
            "Use suggested prompt", "Submit message", "Approve", "Allow", "Use suggested prompt now", "Tab", "",
        ] {
            for enabled in [true, false] {
                for hasText in [true, false] {
                    for question in [true, false] {
                        for approval in [true, false] {
                            let accept = ComposerAction.isSuggestion(
                                label, enabled: enabled, hasText: hasText, question: question, approval: approval)
                            check(
                                accept
                                    == (label == "Use suggested prompt" && enabled && !hasText && !question
                                        && !approval),
                                "only accept the Tab badge in an empty, normal composer")
                        }
                    }
                }
            }
        }
        check(
            ComposerAction.forButton("Use suggested prompt", question: false, enabled: true, hasText: true)
                == .refuse,
            "the suggestion control cannot send")
        for visible in [true, false] {
            for active in [true, false] {
                for options in [true, false] {
                    let expected: DialMode =
                        visible ? .browse : !active ? .appScroll : options ? .answers : .scroll
                    check(
                        DialMode.resolve(map: visible, active: active, options: options) == expected,
                        "dial precedence")
                }
            }
        }
        for n in 1...12 {
            check(ChoiceCursor.turn(1, from: nil, count: n) == 0, "first turn highlights first option")
            check(ChoiceCursor.turn(-1, from: nil, count: n) == n - 1, "reverse starts at last option")
            for i in 0..<n {
                let next = ChoiceCursor.turn(1, from: i, count: n)
                check(next == (i + 1) % n, "next choice wraps")
                check(ChoiceCursor.turn(-1, from: next, count: n) == i, "reverse restores choice")
            }
        }
        check(ChoiceCursor.turn(1, from: 1, count: 0) == nil, "no options")
        check(ChoiceCursor.turn(1, from: 9, count: 3) == 0, "new question resets cursor")
        for label in [
            "Approve", "Allow once", "Deny", "Allow", "Always allow", "Allow for session",
            "Stop generation", "Stop", "Cancel", "Dismiss question without answering", "Resume thread",
            "Dismiss", "Update queued message", "Compact and send", "Send feedback to decline this request",
            "Submit message now", "Submit and approve", "Approve command", "",
        ] {
            for question in [true, false] {
                check(
                    ComposerAction.forButton(label, question: question, enabled: true, hasText: true) == .refuse,
                    "never send to \(label)")
            }
        }
        for label in ["Submit message", "Send message", "Steer message", "Queue message"] {
            for enabled in [true, false] {
                for hasText in [true, false] {
                    let action = ComposerAction.forButton(
                        label, question: false, enabled: enabled, hasText: hasText)
                    check(action == (enabled && hasText ? .send : .refuse), "send only enabled drafts")
                    check(
                        ComposerAction.forButton(label, question: true, enabled: enabled, hasText: hasText)
                            == .refuse,
                        "a question can't send a main draft")
                }
            }
        }
        for label in ["Next", "Next question", "Submit answer", "Submit answers", "Submit"] {
            check(
                ComposerAction.forButton(label, question: true, enabled: true, hasText: false) == .answer,
                "advance selected answers")
            check(
                ComposerAction.forButton(label, question: false, enabled: true, hasText: true) == .refuse,
                "no generic submit")
            check(
                ComposerAction.forButton(label, question: true, enabled: false, hasText: true) == .refuse,
                "skip disabled")
        }
        check(
            ComposerAction.isSideChat("Side chat S") && !ComposerAction.isSideChat("Delete side chat"),
            "match only launcher")
        for step in ReadingStep.allCases {
            check(step.pixels(available: 700) > 0 && step.pixels(available: 700) <= 700, "stay within a viewport")
        }
        checkWheels(check)
        var gate = KeyGate()
        for id in ["threaddial.attention", "threaddial.palette", "threaddial.new"] {
            check(gate.admit(id, "click", now: 0), "first control")
            check(!gate.admit(id, "click", now: 0.3), "no bounce while question advances")
            check(gate.admit(id, "click", now: 0.6), "next explicit choice")
        }
    }

    private static func checkPicker(_ check: (Bool, String) -> Void) {
        let actions: [String: PickerAction] = [
            "threaddial.model": .move(-1), "threaddial.terminal": .move(1),
            "threaddial.previous": .move(-1), "threaddial.next": .move(1),
            "threaddial.page.previous": .provider(-1), "threaddial.page.next": .provider(1),
            "threaddial.map": .choose, "threaddial.attention": .choose, "threaddial.back": .cancel,
        ]
        for key in KeyGate.allowed {
            check(PickerAction(key) == actions[key], "picker key \(key)")
        }
        for key in actions.keys {
            check(KeyGate.allowed.contains(key), "picker receives \(key)")
            let action = PickerAction(key)!
            check(action.threadPageStep(mapVisible: false) == nil, "a closed map stays closed on \(key)")
            let step: Int? = key == "threaddial.page.previous" ? -1 : key == "threaddial.page.next" ? 1 : nil
            check(action.threadPageStep(mapVisible: true) == step, "paging only for side nudges")
            check(
                action.protectAfterClose
                    == ["threaddial.map", "threaddial.attention", "threaddial.back"].contains(key),
                "block second press through a closing picker")
        }
        check(PickerAction("unexpected") == nil, "unknown keys cannot choose models")
        for column in [PickerColumn.models, .reasoning] {
            for role in ["AXStaticText", "AXRadioButton", "AXButton", "AXPopUpButton", "AXGroup", "AXComboBox"] {
                let expected =
                    (column == .models && role == "AXStaticText")
                    || (column == .reasoning && role == "AXRadioButton")
                check(column.accepts(role: role, enabled: true, pressable: true) == expected, "only picker rows")
                check(!column.accepts(role: role, enabled: false, pressable: true), "skip disabled models")
                check(!column.accepts(role: role, enabled: true, pressable: false), "skip inert labels")
            }
        }
    }

    private static func checkWheels(_ check: (Bool, String) -> Void) {
        let display = CGRect(x: 0, y: 24, width: 1400, height: 900)
        let window = CGRect(x: 70, y: 90, width: 980, height: 790)
        let pointer = CGPoint(x: 302, y: 450)
        let contentCenter = CGPoint(x: window.midX, y: window.midY + 22)
        func choose(_ point: CGPoint, accepts: (CGPoint) -> Bool = { _ in true }) -> WheelTarget? {
            WheelTarget.choose(pointer: point, window: window, displays: [display], accepts: accepts)
        }
        guard let target = choose(pointer) else {
            check(false, "missing scroll target")
            return
        }
        check(target.point == pointer, "wheel stays over the pane under the cursor")
        check(choose(.zero)?.point == contentCenter, "cursor on another monitor uses the foreground window")
        check(choose(CGPoint(x: 400, y: 98))?.point == contentCenter, "skip the title bar")
        check(choose(pointer) { $0 != pointer }?.point == contentCenter, "skip an unrelated floating panel")
        check(choose(pointer) { _ in false } == nil, "never scroll a covered application")
        let leftDisplay = CGRect(x: -1200, y: -240, width: 1200, height: 800)
        let leftWindow = CGRect(x: -1420, y: -80, width: 740, height: 710)
        let left = WheelTarget.choose(pointer: pointer, window: leftWindow, displays: [display, leftDisplay]) {
            leftDisplay.contains($0)
        }
        check(
            left.map { leftDisplay.contains($0.point) && leftWindow.contains($0.point) } == true,
            "offscreen portions and negative display coordinates")
        check(
            WheelTarget.choose(pointer: pointer, window: leftWindow, displays: [display]) { _ in true } == nil,
            "no visible region means no wheel")
        check(target.event(0, speed: .lines, mode: .appScroll) == nil, "no phantom motion")
        for mode in [DialMode.browse, .answers] {
            check(target.event(1, speed: .lines, mode: mode) == nil, "navigation never scrolls a window")
        }
        for speed in ReadingStep.allCases {
            for step in [-1, 1] {
                guard let wheel = target.event(step, speed: speed, mode: .appScroll),
                    let t3 = target.event(step, speed: speed, mode: .scroll)
                else {
                    check(false, "missing native wheel event")
                    continue
                }
                let delta = wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
                check(wheel.type == .scrollWheel && wheel.location == pointer, "native wheel at chosen point")
                check(
                    delta == Int64(step) * Int64(speed.pixels(available: target.available)),
                    "reversed wheel outside T3")
                check(
                    t3.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -delta,
                    "T3 retains its original direction at every speed")
                check(
                    wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0 && wheel.flags.isEmpty,
                    "no horizontal gestures or shortcut modifiers")
                if speed == .lines { check(abs(delta) == 108, "default scroll distance") }
            }
        }
    }
}
