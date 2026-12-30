import AppKit
import Combine

struct Diagnostic: Codable, Equatable {
    let connection: String, voice: String
    let layer: Int, page: Int, assigned: Int, lit: Int, expected: Int, working: Int, waiting: Int
    let accessibility: Bool
    let keys: [Light]
    let recentPress: String?
    let actionCount: Int
    let previewNumber: Int?
    let selectedNumber: Int?
    let mapVisible: Bool
    let dialMode: String
    let highlightedOption: Int?
    let highlightedModelRow: Int?
    let scrollStep: String
    let mic: String?
}
@MainActor final class Controller: ObservableObject {
    let pad: Pad
    let demo: Bool
    let store = ThreadStore()
    let sky = Skydive()
    let controls = T3Controls()
    let picker = ModelPicker()
    let microphone = Microphone()
    @Published var recording: MicTarget?
    @Published var micTarget: MicTarget?
    private let overlay = MicroOverlay()
    private var mode: DialMode = .appScroll
    @Published var answering = false
    @Published var bank = ThreadBank()
    @Published var connection = "Connecting to Input"
    @Published var voice = VoiceState.off
    @Published var authorized = false
    @Published var note: String?
    @Published var paired = false
    @Published var active = false
    @Published var pinned = false
    @Published var mapVisible = false
    var showPanel: (Bool) -> Void = { _ in }
    var togglePanel: () -> Void = {}
    var closePanel: () -> Void = {}
    var onUpdate: () -> Void = {}
    private var lastDiagnostic: Diagnostic?
    private var timer: Timer?
    private var refreshes = 0
    private var recentPress: String?
    private var actionCount = 0
    private var storeError = false
    private var noteTask: Task<Void, Never>?
    private var requestedFocus: Date?
    private var requestedID: String?
    init(pairing: Pairing, demo: Bool = false) {
        self.demo = demo
        pad = Pad(config: pairing)
        if demo { return }
        micTarget = MicDestination.current?.target
        if let data = try? Data(contentsOf: support.appendingPathComponent("slots.json")),
            let ids = try? JSONDecoder().decode([String].self, from: data), Set(ids).count == ids.count
        {
            bank.saved = ids
        }
        controls.onHighlight = { [weak self] target in self?.overlay.display(target) }
        controls.onMode = { [weak self] mode in self?.mode = mode }
        picker.begin = { [weak self] in
            guard let self else { return }
            self.controls.reset()
            if self.mapVisible { self.closePanel() }
        }
        picker.show = { [weak self] row in self?.overlay.display(row, keepHint: row != nil) }
        picker.hint = { [weak self] message in self?.overlay.show(message) }
        picker.changed = { [weak self] in self?.updateUI() }
        pad.onKey = { [weak self] id in self?.key(id, hardware: true) }
        pad.onMic = { [weak self] signal in self?.mic(signal, hardware: true) }
        microphone.onLog = { log("Mic · " + $0) }
        microphone.onChange = { [weak self] target in
            self?.recording = target
            self?.updateUI()
        }
        microphone.onError = { [weak self] message in
            log("Mic · " + message)
            self?.overlay.show(message)
        }
        pad.onState = { [weak self] in self?.updateUI() }
        sky.onChange = { [weak self] in
            guard let self else { return }
            log("Skydive · " + self.sky.state.rawValue)
            self.updateUI()
        }
        sky.onError = { [weak self] note in self?.announce(note) }
    }
    func start() {
        guard !demo else { return }
        if Desktop.app(Desktop.input) == nil {
            Task { _ = try? await Desktop.show(Desktop.input, activate: false) }
        }
        refresh()
        pad.start()
        let loop = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        loop.tolerance = 0.12
        timer = loop
        RunLoop.main.add(loop, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }
    @objc func willSleep() {
        microphone.receive(.disconnected, at: nil)
    }
    @objc func woke() {
        pad.reconnect()
        refresh()
    }
    func stop() {
        timer?.invalidate()
        pad.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        store.close()
    }
    private func updateFocus(_ target: inout ThreadBank, showing: Bool) {
        guard !target.browsing else { return }
        if let time = requestedFocus, Date().timeIntervalSince(time) < 0.45, let id = requestedID,
            target.saved.contains(id)
        {
            target.selected = id
        } else if showing {
            target.followWindow(Desktop.threadWindowTitle(), syncPage: pinned && !target.manuallyPaged)
        }
    }
    func prepareMap() {
        guard !bank.browsing else { return }
        var next = bank
        updateFocus(&next, showing: true)
        if next != bank {
            bank = next
            updateUI()
        }
    }
    private func refresh() {
        refreshes += 1
        if picker.active || (mapVisible && T3Window.active) { picker.refresh() }
        if micTarget != MicDestination.current?.target { micTarget = MicDestination.current?.target }
        if recording != nil { Task { await microphone.refresh() } }
        controls.recheck()
        let trusted = AXIsProcessTrusted()
        if trusted != authorized {
            authorized = trusted
            sky.refresh()
        }
        if refreshes % 3 == 1 || sky.state.engaged { sky.refresh() }
        do {
            let list = try store.read()
            if storeError {
                storeError = false
                log("T3 thread list recovered")
            }
            var next = bank
            next.update(list)
            updateFocus(&next, showing: mapVisible)
            if next.saved != bank.saved { save(next.saved, to: "slots.json") }
            let vanished = bank.browsing && !next.browsing
            if bank != next { bank = next }
            if vanished { announce("That thread has closed. Turn the dial to choose another.") }
        } catch {
            if !storeError {
                storeError = true
                log("T3 thread data unavailable")
                bank = ThreadBank()
            }
        }
        let question =
            !picker.active && bank.waiting > 0 && T3Window.active
            && (try? T3Window().composer(forDial: true).isAnswer) == true
        if answering != question { answering = question }
        mode = DialMode.resolve(map: mapVisible, active: T3Window.active, options: question)
        if !pad.active || !T3Window.active { controls.reset() }
        updateUI()
    }
    private func updateUI() {
        let text = storeError ? "T3 data unavailable" : pad.status
        if connection != text { connection = text }
        if paired != pad.attached { paired = pad.attached }
        if active != pad.active { active = pad.active }
        if voice != sky.state { voice = sky.state }
        let visible = bank.visible
        let lights = (0..<6).map { visible.indices.contains($0) ? visible[$0].phase.light : Light.off }
        var plan = [String: Light]()
        for (i, light) in lights.enumerated() { plan["threaddial.thread." + String(i + 1)] = light }
        for name in ["palette", "back", "new", "focus", "dictate", "attention"] {
            plan["threaddial." + name] = Light(0xa883ff, 0.35)
        }
        if recording != nil {
            for name in ["focus", "dictate"] { plan["threaddial." + name] = Light(0xff3847, 0.9) }
        }
        plan["threaddial.attention"] = answering ? Phase.waiting.light : Light(0x5ef7b2, 0.44)
        plan["threaddial.back"] = Light(0xff797d, 0.43)
        plan["threaddial.skydive"] = voice.light
        if pad.lightPlan != plan { pad.lightPlan = plan }
        let d = Diagnostic(
            connection: text, voice: voice.rawValue, layer: pad.activeLayer ?? 0, page: bank.page + 1,
            assigned: bank.ordered.count, lit: pad.synced, expected: plan.count, working: bank.working,
            waiting: bank.waiting, accessibility: authorized, keys: lights, recentPress: recentPress,
            actionCount: actionCount, previewNumber: bank.browsing ? bank.focusIndex.map { $0 + 1 } : nil,
            selectedNumber: bank.selected.flatMap { bank.saved.firstIndex(of: $0) }.map { $0 + 1 },
            mapVisible: mapVisible,
            dialMode: mapVisible ? "browse" : picker.active ? picker.column.rawValue : mode.rawValue,
            highlightedOption: controls.highlight.map { $0.index + 1 },
            highlightedModelRow: picker.selection.map { $0.index + 1 }, scrollStep: controls.speed.rawValue,
            mic: recording?.rawValue)
        if d != lastDiagnostic {
            lastDiagnostic = d
            save(d, to: "status.json")
            onUpdate()
        }
    }
    func announce(_ text: String) {
        noteTask?.cancel()
        note = text
        showPanel(true)
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { self?.note = nil }
        }
    }
    func changePage(_ delta: Int) {
        bank.movePage(delta)
        if demo { return }
        updateUI()
        showPanel(false)
    }
    func show(_ target: Conversation) {
        guard let link = target.link(environment: store.environment) else { return }
        controls.reset()
        bank.open(target.id)
        requestedFocus = Date()
        requestedID = target.id
        if !pinned { closePanel() }
        updateUI()
        Task {
            do { try await Desktop.navigate(link) } catch { announce("Couldn’t open the T3 thread") }
        }
    }
    private func mic(_ signal: MicSignal, hardware: Bool) {
        let destination = MicDestination.current
        switch signal {
        case .down, .tap:
            recentPress = (hardware ? "Micro " : "Map ") + "threaddial.dictate"
            actionCount += 1
            log(recentPress!)
            controls.reset()
            if !pinned && mapVisible { closePanel() }
            updateUI()
        case .up(let held):
            log("Mic · " + (held ? "hold released" : "tap"))
        case .disconnected:
            break
        }
        microphone.receive(signal, at: destination)
    }
    func key(_ key: String, hardware: Bool = false) {
        if demo {
            simulate(key)
            return
        }
        if hardware && !pad.active { return }
        if key == "threaddial.dictate" {
            mic(.tap, hardware: hardware)
            return
        }
        guard KeyGate.allowed.contains(key) else { return }
        recentPress = (hardware ? "Micro " : "Map ") + key
        actionCount += 1
        log(recentPress!)
        defer { updateUI() }
        if picker.handle(key) { return }
        if key.hasPrefix("threaddial.thread."), let number = Int(key.suffix(1)) {
            if bank.visible.indices.contains(number - 1) {
                show(bank.visible[number - 1])
            } else {
                showPanel(false)
            }
            return
        }
        switch key {
        case "threaddial.model":
            guard authorized else {
                requestAccess()
                return
            }
            picker.open()
        case "threaddial.map":
            controls.reset()
            if let target = bank.preview { show(target) } else { togglePanel() }
        case "threaddial.previous", "threaddial.next":
            let delta = key == "threaddial.next" ? 1 : -1
            if !mapVisible {
                do { try controls.turn(delta) } catch let error as MicroError {
                    if T3Window.active { overlay.show(error.description) }
                } catch { overlay.show("Couldn’t scroll T3") }
                return
            }
            controls.reset()
            prepareMap()
            if bank.turn(delta) != nil {
                noteTask?.cancel()
                note = nil
                showPanel(false)
            } else {
                announce("No open T3 threads")
            }
        case "threaddial.back" where bank.browsing: cancelBrowsing()
        case "threaddial.attention", "threaddial.back":
            if !authorized {
                requestAccess()
                return
            }
            if bank.browsing {
                overlay.show("Press the dial to open a thread first")
                return
            }
            if !pinned && mapVisible { closePanel() }
            do {
                if key == "threaddial.attention" { try controls.confirm() } else { try controls.clear() }
            } catch let error as MicroError { overlay.show(error.description) } catch {
                overlay.show("Check the T3 composer")
            }
        case "threaddial.new":
            if !authorized {
                requestAccess()
                return
            }
            if !pinned { closePanel() }
            Task {
                do { try await controls.sideChat() } catch let error as MicroError {
                    overlay.show(error.description)
                } catch { overlay.show("Couldn’t open a side chat") }
            }
        case "threaddial.page.next", "threaddial.page.previous":
            if let step = PickerAction(key)?.threadPageStep(mapVisible: mapVisible) { changePage(step) }
        case "threaddial.skydive":
            if !authorized {
                requestAccess()
                return
            }
            Task { await sky.toggle() }
        case "threaddial.focus":
            if !pinned { closePanel() }
            Task { do { _ = try await Desktop.show(Desktop.t3) } catch { announce("Couldn’t open T3 Code") } }
        default:
            controls.reset()
            if !authorized {
                requestAccess()
                return
            }
            if !pinned { closePanel() }
            Task {
                do { try await Desktop.shortcut(key) } catch let error as MicroError {
                    announce(error.description)
                } catch { announce("Couldn’t reach T3 Code") }
            }
        }
    }
    func cancelBrowsing() {
        guard bank.browsing else { return }
        bank.cancelPreview()
        updateUI()
        if !pinned { closePanel() }
    }
    func panelOpened() {
        micTarget = MicDestination.current?.target
        controls.reset()
        prepareMap()
        mapVisible = true
        updateUI()
    }
    func panelClosed() {
        mode = DialMode.resolve(map: false, active: T3Window.active, options: answering)
        mapVisible = false
        bank.returnToLive()
        updateUI()
    }
    func requestAccess() {
        if !pinned { closePanel() }
        if !AXIsProcessTrusted() { Desktop.askForAccess() }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
