import AppKit
import ApplicationServices

enum PickerAction: Equatable {
    case move(Int)
    case provider(Int)
    case choose, cancel

    init?(_ key: String) {
        switch key {
        case "threaddial.model", "threaddial.previous": self = .move(-1)
        case "threaddial.terminal", "threaddial.next": self = .move(1)
        case "threaddial.page.previous": self = .provider(-1)
        case "threaddial.page.next": self = .provider(1)
        case "threaddial.map", "threaddial.attention": self = .choose
        case "threaddial.back": self = .cancel
        default: return nil
        }
    }

    // A closing menu must not turn a second press into Send, Clear or Open Map.
    var protectAfterClose: Bool { self == .choose || self == .cancel }

    // Once the picker has declined a sideways nudge, only an already visible
    // thread map may act on it.
    func threadPageStep(mapVisible: Bool) -> Int? {
        guard mapVisible, case .provider(let step) = self else { return nil }
        return step
    }
}

enum PickerColumn: String {
    case models, reasoning

    func accepts(role: String, enabled: Bool, pressable: Bool) -> Bool {
        enabled && pressable && role == (self == .models ? "AXStaticText" : "AXRadioButton")
    }
}

// T3's picker is a portal outside the composer form. Restrict navigation to
// the named dialog and its model list or Reasoning group. In particular, skip
// the nested favorite buttons, provider setup, service tier and permissions.
struct ModelMenu {
    let view: T3Window
    let dialog: AXUIElement
    let field: AXUIElement

    @MainActor static func current() -> Self? {
        guard T3Window.active, let view = try? T3Window() else { return nil }
        let fields = view.web.search("AXTextFieldSearchKey", limit: 64)
        for field in fields where field.role == "AXComboBox" {
            guard field.text(kAXPlaceholderValueAttribute) == "Search models...",
                let dialog = field.ancestor(
                    limit: 14,
                    {
                        $0.text(kAXSubroleAttribute) == "AXApplicationDialog" && $0.axName == "Choose model"
                    }), dialog.frame.height > 20
            else { continue }
            return Self(view: view, dialog: dialog, field: field)
        }
        return nil
    }

    var currentWindow: Bool {
        view.current && field.ancestor(limit: 14, { $0 == dialog }) != nil
            && dialog.axName == "Choose model" && dialog.frame.height > 20
    }

    func rows(_ column: PickerColumn) -> PickerList? {
        let container: AXUIElement?
        switch column {
        case .models:
            container = dialog.search("AXListSearchKey", limit: 12).first {
                $0.role == "AXList" && $0.axName == "Models"
            }
        case .reasoning:
            container = dialog.children.flatMap(\.children).flatMap { child in
                child.role == "AXRadioGroup" ? [child] : child.children
            }.first { $0.role == "AXRadioGroup" && $0.axName == "Reasoning" }
        }
        guard let container, container.ancestor(limit: 14, { $0 == dialog }) != nil else { return nil }
        var items = [AXUIElement]()
        func visit(_ parent: AXUIElement, depth: Int) {
            guard depth < 7 else { return }
            for child in parent.children {
                let role = child.role
                if role == "AXGroup" {
                    visit(child, depth: depth + 1)
                } else if role == "AXStaticText" || role == "AXRadioButton" {
                    var actions: CFArray?
                    let pressable =
                        AXUIElementCopyActionNames(child, &actions) == .success
                        && (actions as? [String])?.contains(kAXPressAction) == true
                    if column.accepts(role: role, enabled: child.enabled, pressable: pressable) {
                        items.append(child)
                    }
                }
            }
        }
        visit(container, depth: 0)
        return PickerList(menu: self, column: column, container: container, rows: items)
    }
}

struct PickerList {
    let menu: ModelMenu
    let column: PickerColumn
    let container: AXUIElement
    let rows: [AXUIElement]

    var nativeIndex: Int? {
        let focus = menu.view.focus
        return rows.firstIndex(where: { $0 == focus })
            ?? rows.firstIndex(where: {
                column == .models ? (attribute($0, kAXSelectedAttribute) as? Bool == true) : $0.checked
            })
    }
    func identity(_ row: AXUIElement) -> Int {
        var h = Hasher()
        h.combine(row.axName)
        h.combine(row.text(kAXValueAttribute))
        return h.finalize()
    }
}

struct ModelHighlight: RowHighlight {
    let list: PickerList
    let index: Int
    let identity: Int
    var count: Int { list.rows.count }
    var row: AXUIElement { list.rows[index] }

    init(_ list: PickerList, index: Int) {
        self.list = list
        self.index = index
        identity = list.identity(list.rows[index])
    }
    func matches(_ next: PickerList) -> Bool {
        next.menu.dialog == list.menu.dialog && next.column == list.column
            && next.container == list.container && next.rows.indices.contains(index)
            && next.rows[index] == row && next.identity(row) == identity
    }
    var visibleRect: CGRect? {
        guard list.menu.view.current, row.enabled, list.identity(row) == identity else { return nil }
        let rect = row.frame.intersection(list.container.frame).intersection(list.menu.dialog.frame)
        return !rect.isNull && rect.height > 5 ? rect : nil
    }
}

@MainActor final class ModelPicker {
    private(set) var selection: ModelHighlight?
    private(set) var column: PickerColumn = .models
    private var dialog: AXUIElement?
    private var opening = false
    private var pendingMoves = 0
    private var pendingCancel = false
    private var settling: Task<Void, Never>?
    private var ignoreUntil: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var active: Bool { opening || dialog != nil }
    var show: (ModelHighlight?) -> Void = { _ in }
    var hint: (String) -> Void = { _ in }
    var changed: () -> Void = {}
    var begin: () -> Void = {}

    private func mark(_ item: ModelHighlight?) {
        selection = item
        show(item)
        changed()
    }

    private func entered(_ menu: ModelMenu) {
        guard menu.dialog != dialog else { return }
        dialog = menu.dialog
        column = .models
        begin()
        mark(nil)
    }

    private func leave() {
        guard dialog != nil else { return }
        settling?.cancel()
        settling = nil
        dialog = nil
        column = .models
        ignoreUntil = now + 0.45
        mark(nil)
    }

    func refresh() {
        guard !opening, settling == nil else { return }
        guard let menu = ModelMenu.current() else {
            leave()
            return
        }
        entered(menu)
        if let selection, selection.visibleRect == nil { mark(nil) }
    }

    // On opening, consume the next few encoder pulses while T3 renders its
    // popup. Never replay an early confirm against the composer.
    func open() {
        guard !opening else { return }
        opening = true
        begin()
        pendingMoves = 0
        pendingCancel = false
        Task {
            defer {
                opening = false
                changed()
            }
            do {
                _ = try await Desktop.focusT3()
                if ModelMenu.current() == nil {
                    let view = try T3Window()
                    if let focus = view.focus, focus.role == "AXTextArea",
                        !focus.classes.contains("composer-tiptap")
                    {
                        try view.composer().takeFocus()
                    }
                    try await Desktop.shortcut("threaddial.model")
                }
                for _ in 0..<26 {
                    try await Task.sleep(nanoseconds: 45_000_000)
                    guard T3Window.active else { break }
                    if let menu = ModelMenu.current() {
                        entered(menu)
                        if pendingCancel {
                            close(menu)
                            return
                        }
                        guard let choices = menu.rows(.models), !choices.rows.isEmpty else { continue }
                        highlight(choices, step: pendingMoves)
                        hint("↕ or dial   Models      ↔   Providers      ✓   Choose      ×   Close")
                        return
                    }
                }
                hint("Check Choose model in T3")
            } catch { hint("Open a T3 conversation to choose a model") }
            ignoreUntil = now + 0.5
        }
    }

    func handle(_ key: String) -> Bool {
        guard let action = PickerAction(key) else { return false }
        if opening {
            if case .move(let step) = action { pendingMoves += step }
            if action == .cancel { pendingCancel = true }
            return true
        }
        guard let menu = ModelMenu.current() else {
            leave()
            return now < ignoreUntil && action.protectAfterClose
        }
        entered(menu)
        if settling != nil && action != .cancel {
            if case .move(let step) = action { pendingMoves += step }
            return true
        }
        switch action {
        case .cancel:
            close(menu)
        case .provider(let step):
            guard menu.currentWindow else { return true }
            column = .models
            mark(nil)
            // T3's own provider navigation skips unavailable providers.
            if Desktop.chord(step > 0 ? 125 : 126, flags: [.maskCommand, .maskShift], app: menu.view.app) {
                settle(menu, afterChoice: false)
            } else {
                hint("Couldn’t switch providers in T3")
            }
        case .move(let step):
            if let list = menu.rows(column), !list.rows.isEmpty {
                highlight(list, step: step)
            } else {
                hint("No available models here. Use ← or → to change provider.")
            }
        case .choose:
            choose(menu)
        }
        return true
    }

    private func highlight(_ list: PickerList, step: Int) {
        guard !list.rows.isEmpty else { return }
        let start = selection.flatMap { $0.matches(list) ? $0.index : nil } ?? list.nativeIndex
        let position = step == 0 ? (start ?? 0) : ChoiceCursor.turn(step, from: start, count: list.rows.count)
        guard let position else { return }
        let item = ModelHighlight(list, index: position)
        if !list.container.frame.contains(item.row.frame) || item.row.frame.height < 20 {
            _ = AXUIElementPerformAction(item.row, "AXScrollToVisible" as CFString)
        }
        mark(item)
    }

    private func choose(_ menu: ModelMenu) {
        guard let list = menu.rows(column), !list.rows.isEmpty else {
            hint("Choose a model in T3")
            return
        }
        guard let selection, selection.matches(list), let rect = selection.visibleRect, rect.height > 12,
            menu.currentWindow, selection.row.ancestor(limit: 9, { $0 == list.container }) != nil
        else {
            highlight(list, step: 0)
            hint("Press again to choose the outlined row")
            return
        }
        // Never send Return. Only the exact validated option can be pressed.
        do { try selection.row.press() } catch {
            hint("The model list changed. Turn the dial again.")
            return
        }
        mark(nil)
        settle(menu, afterChoice: true)
    }

    private func settle(_ original: ModelMenu, afterChoice: Bool) {
        settling?.cancel()
        pendingMoves = 0
        settling = Task {
            try? await Task.sleep(nanoseconds: 160_000_000)
            if Task.isCancelled { return }
            settling = nil
            guard let menu = ModelMenu.current(), menu.dialog == original.dialog else {
                leave()
                return
            }
            if afterChoice && column == .reasoning {
                close(menu)
                return
            }
            if afterChoice, let effort = menu.rows(.reasoning), !effort.rows.isEmpty,
                let focus = menu.view.focus, effort.rows.contains(focus)
            {
                column = .reasoning
                highlight(effort, step: pendingMoves)
                hint("Reasoning   ·   Turn to adjust   ·   ✓ to choose   ·   × to close")
                return
            }
            if let list = menu.rows(.models), !list.rows.isEmpty {
                highlight(list, step: pendingMoves)
            } else {
                hint("No available models here. Use ← or → to change provider.")
            }
        }
    }

    private func close(_ menu: ModelMenu) {
        settling?.cancel()
        settling = nil
        guard menu.currentWindow else {
            leave()
            return
        }
        guard Desktop.chord(53, flags: [], app: menu.view.app) else {
            hint("Press Escape in T3 to close Choose Model")
            return
        }
        leave()
    }
}
