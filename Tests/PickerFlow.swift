import AppKit

// Stand-ins for the public accessibility calls used in ModelPicker.swift.
// Compiled separately, with no Input, T3, microphone, or keyboard access.
final class AXUIElement: Equatable {
    static func == (lhs: AXUIElement, rhs: AXUIElement) -> Bool { lhs === rhs }
    let role: String
    var axName: String
    var children: [AXUIElement] = []
    weak var parent: AXUIElement?
    var enabled = true, checked = false, selected = false, canPress = true
    var frame = CGRect(x: 0, y: 0, width: 310, height: 32)
    var classes: [String] = []
    var presses = 0
    var onPress: () -> Void = {}
    init(_ role: String, _ name: String = "", _ children: [AXUIElement] = []) {
        self.role = role
        axName = name
        self.children = children
        for child in children { child.parent = self }
    }
    func text(_ key: String) -> String {
        if key == kAXSubroleAttribute, axName == "Choose model" { return "AXApplicationDialog" }
        if key == kAXPlaceholderValueAttribute, role == "AXComboBox" { return "Search models..." }
        return ""
    }
    func ancestor(limit: Int, _ test: (AXUIElement) -> Bool) -> AXUIElement? {
        if test(self) { return self }
        return limit == 0 ? nil : parent?.ancestor(limit: limit - 1, test)
    }
    func search(_ key: String, limit: Int) -> [AXUIElement] {
        let wanted = key == "AXListSearchKey" ? "AXList" : "AXComboBox"
        return (role == wanted ? [self] : []) + children.flatMap { $0.search(key, limit: limit) }
    }
    func press() throws {
        presses += 1
        onPress()
    }
}
func attribute(_ el: AXUIElement, _ key: String) -> Any? { key == kAXSelectedAttribute ? el.selected : nil }
func AXUIElementCopyActionNames(_ el: AXUIElement, _ names: inout CFArray?) -> AXError {
    names = (el.canPress ? [kAXPressAction] : []) as CFArray
    return .success
}
func AXUIElementPerformAction(_ el: AXUIElement, _ name: CFString) -> AXError {
    precondition((name as String) == "AXScrollToVisible")
    return .success
}
struct T3Window {
    static var active = true, isCurrent = true
    static var root = AXUIElement("AXWebArea")
    static var focused: AXUIElement?
    var focus: AXUIElement? { Self.focused }
    var web: AXUIElement { Self.root }
    var current: Bool { Self.isCurrent }
    let app = 0
    init() throws {}
    func composer() -> Self { self }
    func takeFocus() throws { fatalError("Unexpected composer interaction") }
}
enum Desktop {
    static var calls = [Int]()
    static func focusT3() async throws {}
    static func shortcut(_ key: String) async throws { fatalError("Unexpected T3 shortcut") }
    static func chord(_ key: Int, flags: CGEventFlags, app: Int) -> Bool {
        calls.append(key)
        if key == 53 {
            precondition(flags.isEmpty)
            T3Window.root = AXUIElement("AXWebArea")
        } else {
            precondition([125, 126].contains(key) && flags == [.maskShift, .maskCommand])
        }
        return true
    }
}
@main @MainActor struct Flow {
    static func settle() async throws {
        for _ in 0..<100 {
            if completed?() == true { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Picker did not settle")
    }
    static var completed: (() -> Bool)?
    static func main() async throws {
        let a = AXUIElement("AXStaticText", "A")
        let b = AXUIElement("AXStaticText", "B")
        a.selected = true
        let disabled = AXUIElement("AXStaticText", "Unavailable")
        disabled.enabled = false
        let title = AXUIElement("AXStaticText", "Title")
        title.canPress = false
        let star = AXUIElement("AXButton", "Add to favorites")
        let permissions = AXUIElement("AXPopUpButton", "Permissions")
        let models = AXUIElement("AXList", "Models", [AXUIElement("AXGroup", "", [a, star, disabled, title, b])])
        let low = AXUIElement("AXRadioButton", "Low")
        let high = AXUIElement("AXRadioButton", "High")
        low.checked = true
        let reasoning = AXUIElement("AXRadioGroup", "Reasoning", [low, high])
        let tier = AXUIElement("AXRadioButton", "Premium")
        let field = AXUIElement("AXComboBox")
        let toolbar = AXUIElement(
            "AXGroup", "",
            [field, models, AXUIElement("AXRadioGroup", "Service Tier", [tier]), reasoning, permissions])
        let dialog = AXUIElement("AXGroup", "Choose model", [toolbar])
        let helper = ModelPicker()
        guard !helper.handle("threaddial.page.next") else { fatalError("Not in picker") }
        T3Window.root = AXUIElement("AXWebArea", "", [dialog])
        T3Window.focused = a
        b.onPress = { T3Window.focused = low }
        let other = [star, disabled, title, permissions, tier]
        func use(_ key: String) { precondition(helper.handle("threaddial." + key)) }
        func expect(_ row: AXUIElement) {
            guard let outline = helper.selection, outline.row == row, outline.visibleRect != nil,
                outline.count == 2
            else { fatalError("Missing \(row.axName)") }
        }
        completed = { helper.selection != nil }
        defer { completed = nil }
        helper.open()
        use("attention")
        use("next")
        try await settle()
        expect(b)
        precondition(a.presses + b.presses == 0)
        use("page.next")
        use("next")
        try await settle()
        expect(b)
        use("page.previous")
        try await settle()
        expect(a)
        precondition(Desktop.calls == [125, 126])
        use("terminal")
        expect(b)
        b.axName = "Renamed model"
        use("attention")
        precondition(a.presses + b.presses == 0)
        expect(a)
        use("next")
        expect(b)
        T3Window.isCurrent = false
        use("map")
        precondition(a.presses + b.presses == 0)
        T3Window.isCurrent = true
        use("model")
        use("terminal")
        expect(b)
        use("attention")
        use("attention")
        try await settle()
        precondition(b.presses == 1 && a.presses == 0 && helper.column == .reasoning)
        expect(low)
        use("next")
        expect(high)
        use("map")
        completed = { !helper.active }
        try await settle()
        precondition(high.presses == 1 && low.presses == 0 && !helper.active)
        precondition(Desktop.calls == [125, 126, 53])
        use("attention")
        use("back")
        use("map")
        precondition(other.allSatisfy { $0.presses == 0 })

        // Cancelling before the first row renders must not select or send.
        let reopen = ModelPicker()
        T3Window.root = AXUIElement("AXWebArea", "", [dialog])
        T3Window.focused = a
        reopen.open()
        precondition(reopen.handle("threaddial.back"))
        completed = { !reopen.active }
        try await settle()
        precondition(Desktop.calls == [125, 126, 53, 53])
        precondition(a.presses == 0 && b.presses == 1 && low.presses == 0 && high.presses == 1)
        precondition(reopen.handle("threaddial.attention"))
        precondition(reopen.handle("threaddial.back"))
        print(
            "Passed picker flow with simulated model, reasoning, provider navigation, invalidated selection, focus loss, and repeat presses."
        )
    }
}
