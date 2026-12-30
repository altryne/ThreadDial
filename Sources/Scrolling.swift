import AppKit
import ApplicationServices

// Quartz event and accessibility coordinates are global, in points from the top left.
struct WheelTarget {
    let point: CGPoint
    let available: CGFloat

    static func choose(
        pointer: CGPoint, window: CGRect, displays: [CGRect],
        accepts: (CGPoint) -> Bool
    ) -> Self? {
        guard window.width >= 40, window.height >= 48 else { return nil }
        let title = min(44, window.height * 0.12)
        let content = CGRect(
            x: window.minX, y: window.minY + title,
            width: window.width, height: window.height - title)
        let intersections: [CGRect] = displays.map { content.intersection($0) }
        var regions = intersections.filter { !$0.isNull && $0.width >= 40 && $0.height >= 40 }
        regions.sort { lhs, rhs in
            let leftArea: CGFloat = lhs.width * lhs.height
            let rightArea: CGFloat = rhs.width * rhs.height
            return leftArea > rightArea
        }
        if let region = regions.first(where: { $0.contains(pointer) }), accepts(pointer) {
            return Self(point: pointer, available: region.height)
        }
        // A pointer on another display or a browser toolbar should not require
        // reaching for the mouse. Use a visible part of the foreground window.
        for region in regions {
            let center = CGPoint(x: region.midX, y: region.midY)
            if accepts(center) { return Self(point: center, available: region.height) }
        }
        return nil
    }

    func event(_ step: Int, speed: ReadingStep, mode: DialMode) -> CGEvent? {
        guard step == 1 || step == -1 else { return nil }
        let direction: Int32
        switch mode {
        case .scroll: direction = -Int32(step)
        case .appScroll: direction = Int32(step)
        case .browse, .answers: return nil
        }
        guard let source = CGEventSource(stateID: .privateState),
            let wheel = CGEvent(
                scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
                wheel1: direction * speed.pixels(available: available), wheel2: 0, wheel3: 0)
        else { return nil }
        wheel.location = point
        // A held modifier must not zoom a web page or turn this into a horizontal swipe.
        wheel.flags = []
        return wheel
    }

    func post(_ step: Int, speed: ReadingStep, mode: DialMode) {
        guard let wheel = event(step, speed: speed, mode: mode), let before = CGEvent(source: nil)?.location else {
            return
        }
        wheel.post(tap: .cgSessionEventTap)
        guard before != point else { return }
        // Session wheels can reposition the pointer. Restore it only if macOS
        // moved it to our exact target and the user hasn't moved it since.
        for _ in 0..<5 {
            if let after = CGEvent(source: nil)?.location {
                if abs(after.x - point.x) < 0.6, abs(after.y - point.y) < 0.6 {
                    CGWarpMouseCursorPosition(before)
                    break
                }
                if after != before { break }
            }
            usleep(300)
        }
    }
}

@MainActor enum AppScroll {
    static func turn(_ step: Int, speed: ReadingStep) {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
            app.isActive, app.processIdentifier > 0, app.processIdentifier != getpid(),
            app.bundleIdentifier != Desktop.t3,
            let pointer = CGEvent(source: nil)?.location,
            let top = NSScreen.screens.first?.frame.maxY
        else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(root, 0.09)
        AXUIElementSetMessagingTimeout(system, 0.09)
        guard let window = root.element(kAXFocusedWindowAttribute) ?? root.element(kAXMainWindowAttribute)
        else { return }
        let bounds = window.frame
        let displays = NSScreen.screens.map {
            let frame = $0.visibleFrame
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        func belongsToWindow(_ point: CGPoint) -> Bool {
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
                let hit
            else { return false }
            if let owner = hit.element(kAXWindowAttribute) {
                guard owner == window else { return false }
            } else {
                var pid: pid_t = 0
                guard AXUIElementGetPid(hit, &pid) == .success, pid == app.processIdentifier else { return false }
            }
            // A browser's address field and toolbar buttons are children of
            // the toolbar. Leave the page's own controls scrollable.
            let limit = point.y < bounds.minY + 150 ? 6 : 1
            var item: AXUIElement? = hit
            for _ in 0..<limit {
                guard let node = item else { break }
                switch node.role {
                case "AXMenu", "AXMenuItem", "AXMenuBar", "AXToolbar", "AXTabGroup", "AXMenuBarItem":
                    return false
                case "AXWebArea", "AXScrollArea", "AXWindow": return true
                default: if limit > 1 { item = node.element(kAXParentAttribute) }
                }
            }
            return true
        }
        guard
            let target = WheelTarget.choose(
                pointer: pointer, window: bounds,
                displays: displays, accepts: belongsToWindow),
            app.isActive, !app.isTerminated,
            (root.element(kAXFocusedWindowAttribute) ?? root.element(kAXMainWindowAttribute)) == window
        else { return }
        target.post(step, speed: speed, mode: .appScroll)
    }
}
