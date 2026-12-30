import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var item: NSStatusItem!
    var panel: NSPanel!
    var controller: Controller!
    var dismiss: Task<Void, Never>?
    var menuRef: NSMenu?
    private var setup: SetupModel?
    private var setupWindow: NSWindow?
    private var demoWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel("ThreadDial")
        item.button?.image = NSImage(
            systemSymbolName: "circle.grid.2x2.fill", accessibilityDescription: "ThreadDial")
        if let pairing = try? Pairing.load(), (try? InputAuthorization().load()) != nil {
            start(pairing)
        } else {
            showSetup()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { setup?.update() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        setup?.installing == true ? .terminateCancel : .terminateNow
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === setupWindow, setup?.installing == true {
            NSSound.beep()
            return false
        }
        return true
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === demoWindow {
            demoWindow = nil
            return
        }
        guard window === setupWindow else { return }
        let completed = setup?.saved
        setup?.cancel()
        setup = nil
        setupWindow = nil
        if let completed { start(completed) }
    }
    private func window<V: View>(title: String, content: V) -> NSWindow {
        let view = NSHostingView(rootView: content)
        let window = NSWindow(
            contentRect: .init(origin: .zero, size: view.fittingSize),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = title
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.094, green: 0.094, blue: 0.122, alpha: 1)
        window.contentView = view
        window.delegate = self
        window.center()
        return window
    }
    @objc func showSetup() {
        guard controller?.recording == nil else {
            controller?.announce("Stop recording before opening setup.")
            return
        }
        if panel?.isVisible == true { hide() }
        if setupWindow == nil {
            let model = SetupModel()
            model.done = { [weak self] _ in
                self?.setupWindow?.close()
                self?.present(false)
            }
            model.canInstall = { [weak self] in self?.controller?.recording == nil }
            model.demo = { [weak self] in self?.showDemo() }
            setup = model
            setupWindow = window(title: "Set up ThreadDial", content: SetupView(model: model))
        }
        NSApp.activate()
        setupWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func showDemo() {
        if demoWindow == nil {
            let sample = Controller.sample()
            sample.closePanel = { [weak self] in self?.demoWindow?.close() }
            let demo = DemoMap(model: sample, close: sample.closePanel).padding(.top, 25)
            demoWindow = window(title: "ThreadDial demo", content: demo)
        }
        NSApp.activate()
        demoWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func login() {
        do { try LoginItem.set(!LoginItem.enabled) } catch {
            controller?.announce("Move ThreadDial to Applications to enable opening at login.")
        }
    }
    @objc func guide() {
        NSWorkspace.shared.open(URL(string: "https://github.com/altryne/ThreadDial#controls")!)
    }

    private func start(_ pairing: Pairing) {
        controller?.stop()
        panel?.orderOut(nil)
        controller = Controller(pairing: pairing)
        let view = NSHostingView(rootView: MicroMap(model: controller, menu: { [weak self] in self?.options() }))
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingSize),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.title = "ThreadDial"
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        controller.showPanel = { [weak self] briefly in self?.present(briefly) }
        controller.closePanel = { [weak self] in self?.hide() }
        controller.togglePanel = { [weak self] in self?.toggle() }
        controller.onUpdate = { [weak self] in self?.drawIcon() }
        controller.start()
        drawIcon()
        log("ThreadDial started")
        if CommandLine.arguments.contains("--map") { present(false) }
        if CommandLine.arguments.contains("--access") && !AXIsProcessTrusted() { Desktop.askForAccess() }
    }
    func applicationWillTerminate(_ notification: Notification) { controller?.stop() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if setupWindow != nil || controller == nil { showSetup() } else { present(false) }
        return true
    }
    func present(_ briefly: Bool) {
        guard controller != nil else {
            showSetup()
            return
        }
        dismiss?.cancel()
        if !panel.isVisible {
            controller.panelOpened()
            let screen = NSScreen.main ?? item.button?.window?.screen
            if let frame = screen?.visibleFrame {
                let w = panel.frame.size.width
                let h = panel.frame.size.height
                let centered = controller.bank.browsing || !controller.pinned
                let anchor = centered ? frame.midX : (item.button?.window?.frame.midX ?? frame.midX)
                let x = min(frame.maxX - w - 12, max(frame.minX + 12, anchor - w / 2))
                let y = centered ? max(frame.minY, frame.minY + (frame.height - h) * 0.64) : frame.maxY - h - 10
                panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
            }
            panel.orderFrontRegardless()
        }
        if briefly {
            dismiss = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_300_000_000)
                if !Task.isCancelled && self?.controller.pinned == false { self?.hide() }
            }
        }
    }
    func hide() {
        dismiss?.cancel()
        panel?.orderOut(nil)
        controller.panelClosed()
    }
    func toggle() {
        if controller == nil || setupWindow != nil {
            showSetup()
            return
        }
        if panel.isVisible { hide() } else { present(false) }
    }
    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        {
            options()
        } else {
            toggle()
        }
    }
    func options() {
        let menu = NSMenu(title: "ThreadDial")
        menuRef = menu
        func add(_ title: String, _ selector: Selector) {
            let option = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            option.target = self
            menu.addItem(option)
        }
        func display() {
            if let button = item.button {
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
            }
        }
        if controller == nil {
            add("Set up ThreadDial…", #selector(showSetup))
            add("Try the demo", #selector(showDemo))
            add("Controls and help", #selector(guide))
            menu.addItem(.separator())
            add("Quit ThreadDial", #selector(quit))
            display()
            return
        }
        let status = NSMenuItem(
            title: controller.connection + (controller.pad.battery.map { " · \($0)%" } ?? ""), action: nil,
            keyEquivalent: "")
        menu.addItem(status)
        add("Show thread map", #selector(showMap))
        add("Open T3 Code", #selector(openT3))
        menu.addItem(.separator())
        if controller.paired {
            add("ThreadDial  ·  Layer \(controller.pad.config.layer)", #selector(useT3))
            menu.items.last?.state = controller.active ? .on : .off
            add("Original  ·  Layer \(controller.pad.config.original)", #selector(useCodex))
            menu.items.last?.state = controller.pad.activeLayer == controller.pad.config.original ? .on : .off
        }
        let dial = NSMenuItem(title: "Scroll per click", action: nil, keyEquivalent: "")
        let speeds = NSMenu()
        for step in ReadingStep.allCases {
            let option = NSMenuItem(title: step.rawValue, action: #selector(setSpeed(_:)), keyEquivalent: "")
            option.target = self
            option.state = controller.controls.speed == step ? .on : .off
            speeds.addItem(option)
        }
        dial.submenu = speeds
        menu.addItem(dial)
        add("Open at login", #selector(login))
        menu.items.last?.state = LoginItem.enabled ? .on : .off
        menu.addItem(.separator())
        add("Open Input", #selector(openInput))
        add("Reconnect keyboard", #selector(reconnect))
        add("Set up ThreadDial…", #selector(showSetup))
        add("Try the demo", #selector(showDemo))
        add("Controls and help", #selector(guide))
        if !controller.authorized { add("Device Control settings…", #selector(access)) }
        menu.addItem(.separator())
        add("Quit ThreadDial", #selector(quit))
        display()
    }
    @objc func setSpeed(_ sender: NSMenuItem) {
        if let step = ReadingStep(rawValue: sender.title) { controller.controls.speed = step }
    }
    @objc func useT3() { controller.pad.select(t3: true) }
    @objc func useCodex() { controller.pad.select(t3: false) }
    @objc func openInput() { Task { _ = try? await Desktop.show(Desktop.input) } }
    @objc func openT3() { controller.key("threaddial.focus") }
    @objc func access() { controller.requestAccess() }
    @objc func reconnect() { controller.pad.reconnect() }
    @objc func showMap() { present(false) }
    @objc func quit() {
        guard let controller else {
            NSApp.terminate(nil)
            return
        }
        Task {
            await controller.microphone.receive(.disconnected, at: nil).value
            NSApp.terminate(nil)
        }
    }
    func drawIcon() {
        let bank = controller.bank
        let connected = controller.pad.active
        let icon = NSImage(size: NSSize(width: 28, height: 18), flipped: false) { rect in
            for (i, point) in [(7, 10), (14, 10), (0, 3), (7, 3), (14, 3), (21, 3)].enumerated() {
                var rgb = connected ? 0x686676 : 0x8d8b98
                if connected && i < bank.visible.count {
                    let phase = bank.visible[i].phase
                    rgb = phase == .working ? 0x56b6ff : phase.light.color
                }
                let color = NSColor(
                    srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
                color.setFill()
                NSBezierPath(
                    roundedRect: NSRect(x: point.0 + 1, y: point.1, width: 5, height: 5), xRadius: 1.7,
                    yRadius: 1.7
                ).fill()
            }
            return true
        }
        icon.isTemplate = false
        item.button?.image = icon
        item.button?.toolTip = "ThreadDial · \(bank.working) working · \(bank.waiting) waiting"
    }
}
@main struct ThreadDial {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
