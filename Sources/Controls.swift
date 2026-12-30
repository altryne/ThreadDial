import AppKit
import ApplicationServices

// Input stores the original action IDs on the pad. Their positions stay stable
// when the helper is updated, even if an action gets a new name in the map.
enum DialMode: String {
    case browse, appScroll, scroll, answers

    static func resolve(map: Bool, active: Bool, options: Bool) -> Self {
        if map { return .browse }
        if !active { return .appScroll }
        return options ? .answers : .scroll
    }
}

enum ComposerAction {
    case send, answer, refuse

    static func forButton(_ label: String, question: Bool, enabled: Bool, hasText: Bool) -> Self {
        guard enabled else { return .refuse }
        if question {
            return ["Submit answer", "Submit answers", "Next question", "Next", "Submit"].contains(label)
                ? .answer : .refuse
        }
        guard hasText else { return .refuse }
        return ["Submit message", "Send message", "Queue message", "Steer message"].contains(label)
            ? .send : .refuse
    }

    static func isSuggestion(_ label: String, enabled: Bool, hasText: Bool, question: Bool, approval: Bool) -> Bool
    {
        label == "Use suggested prompt" && enabled && !hasText && !question && !approval
    }
    static func isSideChat(_ label: String) -> Bool {
        ["Side chat", "Side chat S"].contains(label)
    }
}

// Use Chromium's accessibility search within the focused T3 window. Never walk
// the message history or look up a submit button by screen coordinates.
extension AXUIElement {
    func text(_ name: String) -> String { attribute(self, name) as? String ?? "" }
    func element(_ name: String) -> AXUIElement? {
        guard let item = attribute(self, name), CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        return (item as! AXUIElement)
    }
    var role: String { text(kAXRoleAttribute) }
    var axName: String {
        let name = text(kAXDescriptionAttribute)
        return name.isEmpty ? text(kAXTitleAttribute) : name
    }
    var classes: [String] { attribute(self, "AXDOMClassList") as? [String] ?? [] }
    var children: [AXUIElement] { attribute(self, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    var enabled: Bool { attribute(self, kAXEnabledAttribute) as? Bool == true }
    var checked: Bool { (attribute(self, kAXValueAttribute) as? NSNumber)?.boolValue == true }
    var focused: Bool { attribute(self, kAXFocusedAttribute) as? Bool == true }
    var frame: CGRect {
        guard let p = attribute(self, kAXPositionAttribute), let s = attribute(self, kAXSizeAttribute),
            CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
        else { return .zero }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return .zero }
        return CGRect(origin: point, size: size)
    }
    func ancestor(limit: Int = 20, _ test: (AXUIElement) -> Bool) -> AXUIElement? {
        var item: AXUIElement? = self
        for _ in 0..<limit {
            guard let node = item else { break }
            if test(node) { return node }
            item = node.element(kAXParentAttribute)
        }
        return nil
    }
    func search(_ key: String, limit: Int = 500) -> [AXUIElement] {
        let pred: Object = ["AXSearchKey": key, "AXDirection": "AXDirectionNext", "AXResultsLimit": limit]
        var result: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                self, "AXUIElementsForSearchPredicate" as CFString, pred as CFDictionary, &result
            ) == .success
        else { return [] }
        return result as? [AXUIElement] ?? []
    }
    func mainWeb(depth: Int = 0) -> AXUIElement? {
        if role == "AXWebArea" { return self }
        guard depth < 8 else { return nil }
        for item in children.prefix(10) {
            if let web = item.mainWeb(depth: depth + 1) { return web }
        }
        return nil
    }
    func press() throws {
        guard enabled, AXUIElementPerformAction(self, kAXPressAction as CFString) == .success else {
            throw MicroError("T3 changed. Try again.")
        }
    }
}

struct T3Window {
    let app: NSRunningApplication
    let root: AXUIElement
    let window: AXUIElement
    let web: AXUIElement

    @MainActor static var active: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Desktop.t3
    }

    @MainActor init() throws {
        guard AXIsProcessTrusted(), let target = NSWorkspace.shared.frontmostApplication,
            target.bundleIdentifier == Desktop.t3, target.isActive
        else { throw MicroError("Bring T3 Code forward first") }
        app = target
        let root = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.12)
        guard let window = root.element(kAXFocusedWindowAttribute),
            window.text(kAXSubroleAttribute) != "AXDialog",
            let web = window.mainWeb()
        else { throw MicroError("Open a conversation in T3") }
        self.root = root
        self.window = window
        self.web = web
    }

    var focus: AXUIElement? { root.element(kAXFocusedUIElementAttribute) }
    var current: Bool {
        app.isActive && !app.isTerminated && root.element(kAXFocusedWindowAttribute) == window
    }
    func guardCurrent() throws {
        guard current else { throw MicroError("T3 focus changed") }
    }
    // A menu, dialog, embedded web page, or terminal must never receive
    // composer commands. Only native controls inside the actual T3 form qualify.
    func composer(forDial: Bool = false) throws -> Composer {
        let fields = web.search("AXTextFieldSearchKey", limit: 64).filter {
            $0.role == "AXTextArea" && $0.classes.contains("composer-tiptap") && $0.frame.height > 3
        }
        let focus = self.focus
        let focused = fields.first { focus == $0 || $0.focused }
        // If a blank side pane just opened, a visible question in the main
        // pane still gets the dial. A typed draft keeps its own editor.
        let answer = forDial ? fields.first { Composer.isAnswerField($0) } : nil
        let preferAnswer =
            answer != nil
            && (focused == nil || focused == answer || !(focused.map { Composer.hasText($0) } ?? false))
        guard
            let editor = preferAnswer ? answer : (focused ?? (fields.count == 1 || forDial ? fields.first : nil)),
            let surface = editor.ancestor(limit: 15, { $0.classes.contains("group/composer-surface") }),
            let form = editor.ancestor(limit: 12, { $0.text(kAXRoleDescriptionAttribute) == "form" }),
            form.ancestor(limit: 6, { $0 == surface }) != nil
        else { throw MicroError("Focus the T3 message box") }
        return Composer(view: self, editor: editor, form: form, surface: surface)
    }
    func toolbar(_ name: String) -> AXUIElement? {
        web.search("AXButtonSearchKey", limit: 2000).first {
            $0.text(kAXDescriptionAttribute) == name && $0.frame.height > 4
        }
    }
}

struct Composer {
    let view: T3Window
    let editor: AXUIElement
    let form: AXUIElement
    let surface: AXUIElement
    var buttons: [AXUIElement] { form.search("AXButtonSearchKey", limit: 180) }
    var placeholder: String { editor.text(kAXPlaceholderValueAttribute) }
    var hasText: Bool { Self.hasText(editor) }
    static func hasText(_ editor: AXUIElement) -> Bool {
        guard let text = attribute(editor, kAXValueAttribute) as? String else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200b}")))
            .isEmpty
    }
    var isAnswer: Bool { Self.isAnswerField(editor) }
    static func isAnswerField(_ editor: AXUIElement) -> Bool {
        [
            "Choose an option above", "Type your answer",
            "Type your own answer, or leave this blank to use the selected option",
        ].contains(editor.text(kAXPlaceholderValueAttribute))
    }
    var isApproval: Bool {
        placeholder.hasPrefix("Send feedback to decline") || placeholder.hasPrefix("Send a message to decline")
    }
    func validate(navigatingOptions: Bool = false) throws {
        try view.guardCurrent()
        guard editor.role == "AXTextArea", editor.classes.contains("composer-tiptap"),
            editor.ancestor(limit: 13, { $0 == form }) != nil,
            editor.frame.height > 3, !isApproval
        else { throw MicroError("Use T3 to handle this prompt") }
        guard let focus = view.focus, focus != editor else { return }
        if navigatingOptions && isAnswer && focus.role == "AXTextArea" && focus.classes.contains("composer-tiptap")
            && !Self.hasText(focus)
            && focus.ancestor(limit: 15, { $0.classes.contains("group/composer-surface") }) != nil
        {
            return
        }
        guard !["AXTextField", "AXTextArea", "AXComboBox", "AXMenuItem", "AXSearchField"].contains(focus.role),
            focus.ancestor(
                limit: 14,
                {
                    ["AXDialog", "AXApplicationDialog", "AXApplicationAlertDialog"].contains(
                        $0.text(kAXSubroleAttribute))
                        || $0.role == "AXMenu"
                }) == nil
        else { throw MicroError("Focus the T3 message box") }
    }
    func takeFocus() throws {
        try view.guardCurrent()
        guard editor.enabled,
            editor.focused
                || AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                    == .success,
            view.focus == editor
        else { throw MicroError("Focus the T3 message box") }
    }
    func clear() throws {
        try validate()
        guard hasText else { return }
        try takeFocus()
        // Chromium can report a selection before its editor applies it. Set
        // only the focused Tiptap field. No Delete key or clipboard operations.
        guard view.current, view.focus == editor, editor.focused, editor.enabled,
            AXUIElementSetAttributeValue(editor, kAXValueAttribute as CFString, "" as CFString) == .success
        else { throw MicroError("Couldn’t clear that draft") }
    }
    // The Tab badge is an actual button in T3 Code. Press that button directly
    // instead of moving keyboard focus or sending Return from an empty editor.
    func acceptSuggestion() throws {
        try validate()
        guard editor.enabled, !isAnswer, !isApproval, !hasText else { throw MicroError("The draft changed") }
        let candidates = buttons.filter { $0.role == "AXButton" && $0.axName == "Use suggested prompt" }
        guard candidates.count == 1, let button = candidates.first,
            button.frame.height > 3, button.frame.width > 3,
            button.ancestor(limit: 18, { $0 == form }) != nil,
            button.element(kAXWindowAttribute) == view.window
        else { throw MicroError("Nothing to send") }
        try validate()
        guard
            ComposerAction.isSuggestion(
                button.axName, enabled: button.enabled, hasText: hasText,
                question: isAnswer, approval: isApproval)
        else { throw MicroError("The suggestion changed. Check the draft.") }
        try button.press()
    }

    func submit(question: Bool) throws {
        try validate()
        let nonempty = hasText
        let targets = buttons.filter {
            $0.role == "AXButton"
                && ComposerAction.forButton($0.axName, question: question, enabled: $0.enabled, hasText: nonempty)
                    != .refuse
        }
        guard targets.count == 1, let submit = targets.first, submit.frame.height > 3 else {
            throw MicroError(
                question
                    ? "Turn the dial to choose an answer"
                    : nonempty ? "Wait for the T3 send button" : "Nothing to send")
        }
        try view.guardCurrent()
        guard question == isAnswer, question || hasText,
            ComposerAction.forButton(submit.axName, question: question, enabled: submit.enabled, hasText: nonempty)
                != .refuse
        else { throw MicroError("The T3 prompt changed") }
        try submit.press()
    }
}

struct AnswerList {
    let composer: Composer
    let heading: AXUIElement
    let rows: [AXUIElement]
    let targets: [AXUIElement]
    let collapsed: Bool

    init?(_ composer: Composer) {
        let controls = composer.buttons
        guard
            let heading = controls.first(where: {
                ["Hide the question and its options", "Show the question and its options"].contains(
                    $0.text(kAXHelpAttribute))
            }), heading.role == "AXButton", heading.frame.height > 2
        else { return nil }
        self.composer = composer
        self.heading = heading
        collapsed = heading.text(kAXHelpAttribute) == "Show the question and its options"
        // A question row is an aria-pressed button inside the labelled answer
        // group. Never include model controls, dismiss buttons or approvals.
        let box = heading.element(kAXParentAttribute)
        let toggles = controls.filter { button in
            guard button.role == "AXCheckBox",
                ["AXToggleButton", "AXToggle"].contains(button.text(kAXSubroleAttribute)),
                let group = button.element(kAXParentAttribute),
                group.text(kAXSubroleAttribute) == "AXApplicationGroup",
                group.ancestor(limit: 6, { $0 == box }) != nil
            else { return false }
            return button.enabled
        }
        rows = toggles
        let primary = controls.first { control in
            control.role == "AXButton"
                && ComposerAction.forButton(
                    control.axName, question: true, enabled: control.enabled, hasText: false) == .answer
        }
        // One snapshot per turn. A change in the selection between two AX
        // reads must never turn a valid cursor index into an out-of-range one.
        if let primary, toggles.contains(where: { $0.checked }) {
            targets = toggles + [primary]
        } else {
            targets = toggles
        }
    }
    var nativeIndex: Int? {
        rows.firstIndex(where: { $0.focused }) ?? rows.firstIndex(where: { $0.checked })
    }
    func identity(for row: AXUIElement) -> Int {
        var id = Hasher()
        id.combine(heading.axName)
        id.combine(row.axName)
        id.combine(rows.count)
        return id.finalize()
    }
}

struct Highlight: RowHighlight {
    let view: T3Window
    let editor: AXUIElement
    let heading: AXUIElement
    let row: AXUIElement
    let identity: Int
    let index: Int
    let count: Int

    init(_ choices: AnswerList, index: Int) {
        self.view = choices.composer.view
        self.editor = choices.composer.editor
        self.heading = choices.heading
        let targets = choices.targets
        self.row = targets[index]
        self.identity = choices.identity(for: row)
        self.index = index
        self.count = targets.count
    }
    func matches(_ list: AnswerList) -> Bool {
        let targets = list.targets
        return view.current && editor == list.composer.editor && heading == list.heading
            && targets.indices.contains(index) && targets[index] == row && row.enabled
            && list.identity(for: row) == identity
    }

    var visibleRect: CGRect? {
        guard view.current, row.enabled, heading.frame.height > 2, row.frame.height > 4 else { return nil }
        return row.frame
    }
}

enum ReadingStep: String, CaseIterable {
    case lines = "A few lines"
    case half = "Half a page"
    case page = "A full page"
    func pixels(available: CGFloat) -> Int32 {
        let height = max(48, available)
        switch self {
        case .lines: return Int32(min(108, height * 0.65))
        case .half: return Int32(height * 0.5)
        case .page: return Int32(max(40, height - 40))
        }
    }
}

@MainActor final class T3Controls {
    var speed: ReadingStep {
        get { ReadingStep(rawValue: UserDefaults.standard.string(forKey: "ReadingStep") ?? "") ?? .lines }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ReadingStep") }
    }
    var onHighlight: (Highlight?) -> Void = { _ in }
    var onMode: (DialMode) -> Void = { _ in }
    private(set) var highlight: Highlight?
    private var lastCommit = Date.distantPast
    private var ignoreConfirmUntil = Date.distantPast
    private var openingSide = false
    private var openingQuestion = false

    func reset() {
        guard highlight != nil else { return }
        highlight = nil
        onHighlight(nil)
    }
    func recheck() {
        if let highlight, highlight.visibleRect == nil {
            ignoreConfirmUntil = Date().addingTimeInterval(1.2)
            reset()
        }
    }
    func turn(_ step: Int) throws {
        guard T3Window.active else {
            reset()
            onMode(.appScroll)
            AppScroll.turn(step, speed: speed)
            return
        }
        let view = try T3Window()
        let composer = try view.composer(forDial: true)
        if let answers = AnswerList(composer), !answers.rows.isEmpty || answers.collapsed {
            onMode(.answers)
            try composer.validate(navigatingOptions: true)
            if answers.collapsed {
                guard !openingQuestion else { return }
                openingQuestion = true
                do { try answers.heading.press() } catch {
                    openingQuestion = false
                    throw error
                }
                Task {
                    defer { openingQuestion = false }
                    for _ in 0..<12 {
                        try? await Task.sleep(nanoseconds: 35_000_000)
                        guard view.current, let current = try? view.composer(forDial: true),
                            current.editor == composer.editor,
                            let list = AnswerList(current)
                        else { return }
                        if !list.collapsed && !list.rows.isEmpty {
                            try? move(step, in: list)
                            return
                        }
                    }
                }
            } else {
                try move(step, in: answers)
            }
            return
        }
        reset()
        onMode(.scroll)
        try scroll(step, in: composer)
    }

    private func move(_ step: Int, in list: AnswerList) throws {
        let targets = list.targets
        let start = highlight.flatMap { $0.matches(list) ? $0.index : nil } ?? list.nativeIndex
        guard let index = ChoiceCursor.turn(step, from: start, count: targets.count) else { return }
        let target = targets[index]
        // AXScrollToVisible scrolls the answer list without invoking the button.
        // AXPress is intentionally reserved for an explicit checkmark tap.
        if target.frame.height < 24 || (target.element(kAXParentAttribute)?.frame.height ?? 0) < 20 {
            _ = AXUIElementPerformAction(target, "AXScrollToVisible" as CFString)
        }
        let next = Highlight(list, index: index)
        ignoreConfirmUntil = .distantPast
        highlight = next
        onHighlight(next)
    }

    private func scroll(_ step: Int, in composer: Composer) throws {
        let view = composer.view
        let editor = composer.editor.frame
        let high = view.window.frame.minY + 64
        let available = composer.surface.frame.minY - high
        guard available > 44, editor.width > 60, view.current,
            let original = CGEvent(source: nil)?.location
        else { return }
        let chat = CGRect(x: editor.minX, y: high, width: editor.width, height: available)
        // macOS can drop wheel events sent directly to an Electron PID.
        // Hit-test the visible transcript immediately before posting a wheel.
        // Reject overlays, other apps, the sidebar, terminals and nested panes.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.09)
        func isTimeline(_ point: CGPoint) -> Bool {
            guard chat.contains(point) else { return false }
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
                let hit
            else { return false }
            var owner: pid_t = 0
            guard AXUIElementGetPid(hit, &owner) == .success, owner == view.app.processIdentifier,
                hit.element(kAXWindowAttribute) == view.window,
                let timeline = hit.ancestor(limit: 36, { $0.classes.contains("messages-timeline-scroll") })
            else { return false }
            return timeline.frame.contains(point)
        }
        let anchor = CGPoint(x: editor.minX + min(26, editor.width * 0.10), y: high + available * 0.55)
        let middle = CGPoint(x: editor.midX, y: high + available * 0.44)
        guard let point = [original, anchor, middle].first(where: isTimeline), view.current else { return }
        WheelTarget(point: point, available: available).post(step, speed: speed, mode: .scroll)
    }

    func confirm() throws {
        guard Date().timeIntervalSince(lastCommit) > 0.42, Date() >= ignoreConfirmUntil else { return }
        let prior = highlight
        defer { reset() }
        let composer = try T3Window().composer(forDial: prior != nil)
        try composer.validate(navigatingOptions: prior != nil)
        let list = AnswerList(composer)
        if let prior {
            guard let list, prior.matches(list), let frame = prior.visibleRect, frame.height > 4 else {
                throw MicroError("The question changed. Turn the dial again.")
            }
            lastCommit = Date()
            ignoreConfirmUntil = Date().addingTimeInterval(0.72)
            try prior.row.press()
        } else if let list, !composer.hasText,
            let index = list.rows.firstIndex(where: { $0.focused && !$0.checked })
        {
            lastCommit = Date()
            try list.rows[index].press()
        } else if list == nil && !composer.isAnswer && !composer.hasText {
            try composer.acceptSuggestion()
            lastCommit = Date()
            // Consume a switch bounce or fast double-click before the draft can be sent.
            ignoreConfirmUntil = Date().addingTimeInterval(0.72)
        } else {
            try composer.submit(question: list != nil || composer.isAnswer)
            lastCommit = Date()
        }
    }

    func clear() throws {
        reset()
        try T3Window().composer().clear()
    }

    func sideChat() async throws {
        guard !openingSide else { return }
        openingSide = true
        defer { openingSide = false }
        reset()
        _ = try await Desktop.focusT3()
        let view = try T3Window()
        let title = view.window.text(kAXTitleAttribute)
        guard let toggle = view.toolbar("Toggle right panel") else { throw MicroError("Open a T3 thread first") }
        if !toggle.checked { try toggle.press() }
        var openedMenu = false
        for i in 0..<26 {
            try await Task.sleep(nanoseconds: 45_000_000)
            try view.guardCurrent()
            guard view.window.text(kAXTitleAttribute) == title else { throw MicroError("Thread changed") }
            if let choice = view.sideChatChoice(inMenu: openedMenu) {
                guard choice.enabled else { break }
                try choice.press()
                return
            }
            if i >= 3 && !openedMenu, let add = view.toolbar("Add panel surface") {
                guard add.role == "AXPopUpButton" || add.role == "AXButton" else { break }
                try add.press()
                openedMenu = true
            }
        }
        throw MicroError("Side chats need a main thread with at least one message")
    }
}

extension T3Window {
    func sideChatChoice(inMenu: Bool = false) -> AXUIElement? {
        if inMenu {
            func isSideItem(_ item: AXUIElement) -> Bool {
                item.role == "AXMenuItem" && ComposerAction.isSideChat(item.axName) && item.frame.height > 3
            }
            if let menu = focus?.ancestor(limit: 8, { $0.role == "AXMenu" }),
                let choice = menu.children.first(where: isSideItem)
            {
                return choice
            }
            // The Add button can retain keyboard focus when opened via AX.
            // Restrict the fallback to actual menu items in its popup.
            return web.search("AXControlSearchKey", limit: 2000).reversed().first {
                isSideItem($0) && $0.ancestor(limit: 6, { $0.role == "AXMenu" }) != nil
            }
        }
        return web.search("AXButtonSearchKey", limit: 2000).reversed().first { el in
            guard el.role == "AXButton", ComposerAction.isSideChat(el.axName), el.frame.height > 3 else {
                return false
            }
            return el.ancestor(limit: 7, { $0.text(kAXDescriptionAttribute) == "Open a surface" }) != nil
        }
    }
}
