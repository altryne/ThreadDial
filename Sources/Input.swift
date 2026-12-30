import Foundation

// Work Louder InputKit's loopback WebSocket API. Single in-flight RPC, no raw HID,
// and no install or authorization calls at runtime. All state lives on the main actor.
struct Pairing: Codable, Equatable {
    let serial: String
    let profile: Int
    let layer: Int
    let original: Int
    static func load(from folder: URL = support) throws -> Pairing {
        try JSONDecoder().decode(
            Pairing.self, from: Data(contentsOf: folder.appendingPathComponent("layer.json")))
    }
}
enum MicSignal: Equatable {
    case down
    case up(held: Bool)
    case tap, disconnected
}

enum PadEvent: Equatable {
    case key(String)
    case mic(MicSignal)
}

// Both switches are under one physical cap. Use the first down and the final up,
// including when just one edge is pressed or the two switches release out of order.
struct MicBar {
    static let hold: TimeInterval = 0.350
    private var switches = Set<String>()
    private var downAt: TimeInterval?
    private var lastUp = -TimeInterval.infinity

    mutating func receive(_ key: String, _ event: String, now: TimeInterval) -> MicSignal? {
        switch event {
        case "press":
            guard now - lastUp >= 0.035, switches.insert(key).inserted, switches.count == 1 else { return nil }
            downAt = now
            return .down
        case "release":
            guard switches.remove(key) != nil, switches.isEmpty, let start = downAt else { return nil }
            downAt = nil
            lastUp = now
            return .up(held: now >= start + Self.hold)
        case "click" where switches.isEmpty && now - lastUp >= 0.18:
            lastUp = now
            return .tap
        default: return nil
        }
    }
}
struct KeyGate {
    static let allowed = Set(
        [
            "threaddial.attention", "threaddial.back", "threaddial.new", "threaddial.focus", "threaddial.dictate",
            "threaddial.palette", "threaddial.model", "threaddial.terminal",
            "threaddial.skydive", "threaddial.previous", "threaddial.next", "threaddial.page.next",
            "threaddial.page.previous", "threaddial.map",
        ] + (1...6).map { "threaddial.thread." + String($0) })
    private var released: [String: TimeInterval] = [:]
    private var pressed: [String: TimeInterval] = [:]
    private var last: [String: TimeInterval] = [:]
    private var mic = MicBar()

    mutating func action(
        for params: Object, activeDevice: Int?, now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> PadEvent? {
        guard let device = activeDevice, device > 0, params["deviceId"] as? Int == device,
            let key = params["identifier"] as? String, let event = params["action"] as? String
        else { return nil }
        if key == "threaddial.focus" || key == "threaddial.dictate" {
            return mic.receive(key, event, now: now).map(PadEvent.mic)
        }
        return admit(key, event, now: now) ? .key(key) : nil
    }
    mutating func admit(_ id: String, _ event: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime)
        -> Bool
    {
        guard Self.allowed.contains(id) else { return false }
        if event == "release" {
            if pressed.removeValue(forKey: id) != nil { released[id] = now }
            return false
        }
        guard event == "press" || event == "click" else { return false }
        let fast = ["threaddial.previous", "threaddial.next"].contains(id)
        // A long hold can generate a click at release, well past the debounce interval.
        if !fast && event == "click" {
            if let release = released[id], now - release < 0.18 { return false }
            if pressed[id] != nil { return false }
        }
        if event == "press" {
            if !fast, let previous = pressed[id], now - previous < 1.5 { return false }
            pressed[id] = now
        }
        let minimum =
            ["threaddial.skydive", "threaddial.attention", "threaddial.new", "threaddial.palette"].contains(id)
            ? 0.48 : (fast ? 0.008 : 0.12)
        if let time = last[id], now - time < minimum { return false }
        last[id] = now
        return true
    }
}
@MainActor final class Pad {
    let config: Pairing
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var requestID = 0
    private var inflight: (id: Int, name: String, until: Date, receive: (Any?, Int?) -> Void)?
    private var earliest = Date.distantPast
    private var retryDelay: Double = 1
    private var refresh = Date.distantPast
    private var repaint = Date.distantPast
    private var nextDiscovery = false
    private var candidates = [Int]()
    private var gate = KeyGate()
    private var timer: Timer?
    private var requestTimer: Timer?
    private var connected = false
    private var activeProfile: Int?
    private var deviceID: Int?
    private var switching: Int?
    private var blockedUntil = [String: Date]()
    private var sent = [String: Light]()
    private var revision = 0
    private(set) var applied = 0
    private(set) var battery: Int?
    private(set) var activeLayer: Int?
    private(set) var status = "Connecting to Input"
    var onKey: (String) -> Void = { _ in }
    var onMic: (MicSignal) -> Void = { _ in }
    var onState: () -> Void = {}
    var lightPlan = [String: Light]() {
        didSet { if oldValue != lightPlan { schedule() } }
    }
    var active: Bool { deviceID != nil && activeProfile == config.profile && activeLayer == config.layer }
    var attached: Bool { deviceID != nil }
    init(config: Pairing) {
        self.config = config
        let s = URLSessionConfiguration.ephemeral
        s.timeoutIntervalForRequest = 10
        s.urlCache = nil
        s.httpCookieStorage = nil
        s.connectionProxyDictionary = [:]
        session = URLSession(configuration: s)
    }
    func start() {
        if timer == nil {
            timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer!, forMode: .common)
        }
        tick()
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        requestTimer?.invalidate()
        requestTimer = nil
        inflight = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        connected = false
        resetDevice()
    }
    private func setStatus(_ next: String) {
        if status != next {
            status = next
            log("Input · " + next)
            onState()
        }
    }
    private func begin() {
        do {
            guard let credentials = try InputAuthorization().load() else {
                throw MicroError("No credentials")
            }
            let ws = session.webSocketTask(with: InputConnection.endpoint)
            socket = ws
            ws.resume()
            listen(ws)
            rpc("authenticate", credentials) { [weak self] value, code in
                guard let self else { return }
                guard (value as? Object)?["authenticated"] as? Bool == true else {
                    self.fail("Authorize ThreadDial in Input", minDelay: 30)
                    return
                }
                self.connected = true
                self.retryDelay = 1
                self.nextDiscovery = true
                self.setStatus("Finding Codex Micro")
            }
        } catch { fail("Input setup missing", minDelay: 30) }
    }
    private func listen(_ ws: URLSessionWebSocketTask) {
        Task { [weak self] in
            do {
                while ws === self?.socket {
                    let message = try await ws.receive()
                    guard self?.socket === ws else { return }
                    guard case .string(let s) = message,
                        let obj = try JSONSerialization.jsonObject(with: Data(s.utf8)) as? Object
                    else { continue }
                    self?.received(obj)
                }
            } catch { if self?.socket === ws { self?.fail("Waiting for Input") } }
        }
    }
    private func fail(_ reason: String, minDelay: Double = 0) {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        inflight = nil
        connected = false
        requestTimer?.invalidate()
        requestTimer = nil
        earliest = Date().addingTimeInterval(max(minDelay, retryDelay))
        retryDelay = min(12, retryDelay * 2)
        resetDevice()
        setStatus(reason)
    }
    private func resetDevice() {
        let wasActive = active
        deviceID = nil
        activeLayer = nil
        activeProfile = nil
        battery = nil
        candidates.removeAll()
        switching = nil
        gate = KeyGate()
        if wasActive { onMic(.disconnected) }
        invalidateLights()
    }
    func reconnect() {
        fail("Reconnecting")
        earliest = .distantPast
        tick()
    }
    func invalidateLights() {
        sent.removeAll()
        blockedUntil.removeAll()
        revision += 1
        repaint = Date().addingTimeInterval(300)
    }
    private func rpc(_ method: String, _ params: Object, _ done: @escaping (Any?, Int?) -> Void) {
        guard let ws = socket, inflight == nil else { return }
        requestID += 1
        let outgoing: Object = ["jsonrpc": "2.0", "method": method, "id": requestID, "params": params]
        guard let data = try? JSONSerialization.data(withJSONObject: outgoing),
            let text = String(data: data, encoding: .utf8)
        else { return }
        inflight = (requestID, method, Date().addingTimeInterval(6), done)
        earliest = Date().addingTimeInterval(0.275)
        Task { [weak self] in
            do { try await ws.send(.string(text)) } catch {
                if self?.socket === ws { self?.fail("Waiting for Input") }
            }
        }
    }
    private func received(_ obj: Object) {
        guard obj["jsonrpc"] as? String == "2.0" else { return }
        if let id = obj["id"] as? Int {
            guard let current = inflight, current.id == id else { return }
            inflight = nil
            let code = (obj["error"] as? Object)?["code"] as? Int
            if let code { log("Input · \(current.name) error \(code)") }
            current.receive(obj["result"], code)
            schedule()
            return
        }
        guard connected, let params = obj["params"] as? Object else { return }
        switch obj["method"] as? String {
        case "devicesUpdated":
            nextDiscovery = true
            if let available = params["devices"] as? [Object], let id = deviceID,
                !available.contains(where: { $0["id"] as? Int == id })
            {
                resetDevice()
                setStatus("Micro disconnected")
            }
        case "deviceInfoChanged":
            if let id = params["deviceId"] as? Int, let info = params["deviceInfo"] as? Object {
                accept(id, info)
            }
        case "keyTriggered":
            let current = active ? deviceID : nil
            switch gate.action(for: params, activeDevice: current) {
            case .key(let key): onKey(key)
            case .mic(let signal): onMic(signal)
            case nil: break
            }
        default: break
        }
        schedule()
    }
    private func accept(_ id: Int, _ info: Object) {
        guard info["deviceType"] as? String == "codex_micro", info["serialNumber"] as? String == config.serial,
            let details = info["deviceStatus"] as? Object
        else {
            // Input can reuse a numeric device ID after a reconnect. Always recheck the paired serial.
            if id == deviceID {
                resetDevice()
                refresh = .distantPast
                setStatus("Waiting for the paired Micro")
            }
            return
        }
        let profile = details["selectedProfileIndex"] as? Int
        let layer = details["selectedLayerIndex"] as? Int
        let old = active
        if deviceID != id || activeProfile != profile || activeLayer != layer {
            gate = KeyGate()
            if old { onMic(.disconnected) }
            invalidateLights()
        }
        activeProfile = profile
        activeLayer = layer
        deviceID = id
        battery = details["batteryPercentage"] as? Int
        refresh = Date().addingTimeInterval(18)
        let source = info["isUsbConnection"] as? Bool == true ? "USB" : "Bluetooth"
        setStatus(active ? "ThreadDial · " + source : "Layer \(layer ?? 0) · " + source)
        if active != old { onState() }
    }
    func select(t3: Bool) {
        guard attached, activeProfile == config.profile else { return }
        switching = t3 ? config.layer : config.original
        schedule()
    }
    private func tick() {
        if let req = inflight {
            if Date() > req.until { fail("Input timed out") }
            return
        }
        if socket == nil {
            if Date() >= earliest { begin() }
            return
        }
        guard connected else { return }
        schedule()
    }
    private func schedule() {
        guard connected, inflight == nil, requestTimer == nil else { return }
        let delay = earliest.timeIntervalSinceNow
        if delay > 0.001 {
            requestTimer = Timer(timeInterval: delay + 0.002, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.requestTimer = nil
                    self?.pump()
                }
            }
            RunLoop.main.add(requestTimer!, forMode: .common)
        } else {
            pump()
        }
    }
    private func pump() {
        guard inflight == nil, connected else { return }
        if nextDiscovery || (deviceID == nil && Date() >= refresh && candidates.isEmpty) {
            nextDiscovery = false
            refresh = Date().addingTimeInterval(8)
            rpc("getDevices", [:]) { [weak self] obj, _ in
                guard let self else { return }
                let ids = (obj as? [Object] ?? []).compactMap {
                    $0["deviceType"] as? String == "codex_micro" ? $0["id"] as? Int : nil
                }
                if let old = self.deviceID, !ids.contains(old) { self.resetDevice() }
                self.candidates = ids
                if ids.isEmpty { self.setStatus("Waiting for Codex Micro") }
            }
            return
        }
        if !candidates.isEmpty || (deviceID != nil && Date() >= refresh) {
            guard let id = candidates.isEmpty ? deviceID : candidates.removeFirst() else { return }
            refresh = Date().addingTimeInterval(12)
            rpc("getDeviceInfo", ["deviceId": id]) { [weak self] obj, code in
                guard let self else { return }
                if let info = obj as? Object {
                    self.accept(id, info)
                } else {
                    self.resetDevice()
                    self.setStatus("Waiting for Codex Micro")
                }
            }
            return
        }
        guard let id = deviceID else { return }
        if let target = switching {
            switching = nil
            guard activeProfile == config.profile else { return }
            rpc("setActiveProfileLayer", ["deviceId": id, "profileIndex": config.profile, "layerIndex": target]) {
                [weak self] _, _ in
                self?.refresh = .distantPast
            }
            return
        }
        guard active else { return }
        if Date() >= repaint { invalidateLights() }
        // Give live microphone feedback priority over routine thread changes.
        let keys = lightPlan.keys.sorted { lhs, rhs in
            func priority(_ s: String) -> Int {
                if s == "threaddial.skydive" || s == "threaddial.focus" || s == "threaddial.dictate" { return 0 }
                return s.hasPrefix("threaddial.thread.") ? 1 : 2
            }
            return (priority(lhs), lhs) < (priority(rhs), rhs)
        }
        let now = Date()
        guard
            let key = keys.first(where: { sent[$0] != lightPlan[$0] && (blockedUntil[$0] ?? .distantPast) < now }),
            let light = lightPlan[key]
        else { return }
        let rev = revision
        var params = light.params
        params["deviceId"] = id
        params["identifier"] = key
        params["isRegex"] = false
        rpc("setKeyLighting", params) { [weak self] obj, code in
            guard let self, rev == self.revision else { return }
            if (obj as? Object)?["applied"] as? Bool == true {
                self.sent[key] = light
                self.applied += 1
                self.blockedUntil[key] = nil
            } else {
                self.blockedUntil[key] = Date().addingTimeInterval(code == -32017 ? 2 : 20)
            }
            self.onState()
        }
    }
    var synced: Int { lightPlan.filter { sent[$0.key] == $0.value }.count }
}
