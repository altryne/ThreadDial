import Foundation

// Test the actual installer with a disposable Input filesystem and a simulated Micro.
// No WebSocket, credentials, T3 installation, login items or hardware are used.
@MainActor private final class SimulatedInput: SetupTransport {
    var calls = [String]()
    var current = 1
    var usb = true
    var count = 1
    var onAdd: ((Object) throws -> Void)?
    var updates = [Int]()
    var serial = "Codex_123-test"

    func request(_ method: String, _ params: Object) async throws -> Any {
        calls.append(method)
        switch method {
        case "requestAuthorization":
            precondition(params["applicationName"] as? String == "ThreadDial")
            return ["applicationId": "sample", "token": "fixture"]
        case "authenticate": return ["authenticated": true]
        case "getDevices":
            return (0..<count).map { i -> Object in ["id": 77 + i, "deviceType": "codex_micro"] }
        case "getDeviceInfo":
            return [
                "deviceType": "codex_micro", "serialNumber": serial, "isUsbConnection": usb,
                "deviceStatus": ["selectedProfileIndex": 0, "selectedLayerIndex": current],
            ] as Object
        case "addLayer":
            precondition(params["deviceId"] as? Int == 77 && params["profileIndex"] as? Int == 0)
            try onAdd?(params["definition"] as! Object)
            return ["added": true]
        case "setActiveProfileLayer":
            precondition(params["deviceId"] as? Int == 77 && params["profileIndex"] as? Int == 0)
            current = params["layerIndex"] as! Int
            updates.append(current)
            return ["changed": true]
        default: fatalError("unexpected method")
        }
    }
}

@MainActor enum LayerTests {
    static func run(_ check: (Bool, String) -> Void) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let files = LayerFiles(
            root: root.appendingPathComponent("app"), devices: root.appendingPathComponent("input"),
            definitionURL: URL(fileURLWithPath: "Resources/Layer.json"))
        let input = SimulatedInput()
        let setup = PairingService(client: input, files: files)
        let folder = files.devices.appendingPathComponent("serial-codex_micro-" + input.serial)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let map = folder.appendingPathComponent("keymap.json")
        let smart = folder.appendingPathComponent("smart_actions.json")
        let old: Object = ["name": "Original", "layout": ["keymap": [["KC_A"]]]]
        var layers = [old]
        var actions = Object()
        func persist() throws {
            let json: Object = ["profiles": [["layers": layers]]]
            try JSONSerialization.data(withJSONObject: json, options: .sortedKeys).write(to: map)
            try JSONSerialization.data(withJSONObject: ["smartActions": actions], options: .sortedKeys).write(
                to: smart)
        }
        func rejects(_ label: String, _ block: () async throws -> Void) async {
            do {
                try await block()
                check(false, label)
            } catch { check(true, label) }
        }
        // Input assigns its own action IDs. Check the actual bindings rather than assuming SA_1 etc.
        func materialize(_ spec: Object) throws {
            var entry = spec["layer"] as! Object
            var layout = entry["layout"] as! Object
            func replace(_ code: String) -> String { "SA_\(Int(code.dropFirst(3))!+41)" }
            for name in ["base", "encoders"] {
                let records = layout.removeValue(forKey: name) as! [[Object]]
                layout[name == "base" ? "keymap" : "encoders"] = records.map { row in
                    row.map { replace($0["keycode"] as! String) }
                }
            }
            var stick = layout["joystick"] as! Object
            let sectors = stick["sectors"] as! [Object]
            stick["sectors"] = sectors.map { item in
                var v = item
                v["k"] = replace(item["k"] as! String)
                return v
            }
            layout["joystick"] = stick
            entry["layout"] = layout
            layers[0]["os"] = 0
            layers.append(entry)
            for a in spec["smartActions"] as! [Object] {
                actions[replace("SA_\(a["id"] as! Int)")] = a
            }
            try persist()
        }

        try persist()
        let auth = try await setup.authorize(saved: nil)
        check(auth?["applicationId"] == "sample", "first launch asks for authorization")
        let next = try await setup.authorize(saved: auth)
        check(
            next == nil && input.calls == ["requestAuthorization", "authenticate"],
            "returning launch reuses authentication")
        await rejects("ignore incomplete approvals") {
            _ = try InputAuthorization.credentials(["token": "fixture"])
        }
        input.count = 0
        await rejects("disconnected device") { _ = try await setup.inspect() }
        input.count = 2
        await rejects("ambiguous devices") { _ = try await setup.inspect() }
        input.count = 1
        input.serial = "../untrusted"
        await rejects("serial cannot escape the device directory") { _ = try await setup.inspect() }
        input.serial = "Codex_123-test"
        layers = Array(repeating: old, count: 6)
        try persist()
        await rejects("full profile preserved") { _ = try await setup.inspect() }
        layers = [old, ["name": "ThreadDial"]]
        try persist()
        await rejects("name collision cannot hijack an unrelated layer") { _ = try await setup.inspect() }
        layers = [old]
        try persist()
        let original = try Data(contentsOf: map)
        let plan = try await setup.inspect()
        check(plan.adding && plan.pairing.original == 1 && plan.pairing.layer == 2, "append preview")
        layers.append(old)
        try persist()
        await rejects("user edit invalidates preview") { _ = try await setup.install(plan) }
        check(!input.calls.contains("addLayer"), "no writes before confirmation")
        layers = [old]
        try persist()
        input.onAdd = { _ in throw MicroError("simulated disconnect") }
        await rejects("lost add response") { _ = try await setup.install(plan) }
        await rejects("double add blocked while syncing") { _ = try await setup.inspect() }
        let backups = try fm.contentsOfDirectory(
            at: files.root.appendingPathComponent("Backups"), includingPropertiesForKeys: nil)
        let bytes = try Data(contentsOf: backups[0].appendingPathComponent("keymap.json"))
        check(backups.count == 1 && bytes == original, "preserve exact bytes before changing the pad")
        let attrs = try fm.attributesOfItem(atPath: backups[0].appendingPathComponent("smart_actions.json").path)
        check(attrs[.posixPermissions] as? Int == 0o600, "private backups")
        try materialize(files.definition)
        let before = layers[0]
        layers[0]["name"] = "An edit"
        try persist()
        await rejects("do not activate after original changes") { _ = try await setup.inspect() }
        layers[0] = before
        let valid = actions
        actions["SA_42"] = actions["SA_43"]
        try persist()
        await rejects("swapped key fails verification") { _ = try await setup.inspect() }
        actions = valid
        try persist()
        let recovered = try await setup.inspect()
        check(!recovered.adding && recovered.pairing == plan.pairing, "recover accepted request")
        let paired = try await setup.install(recovered)
        let stored = try Pairing.load(from: files.root)
        check(paired == stored && input.updates == [2], "activation saved after device confirmation")
        check(input.calls.filter { $0 == "addLayer" }.count == 1, "never duplicate a recovered layer")
        let existing = try await setup.inspect()
        let reused = try await setup.install(existing)
        check(reused == paired && !existing.adding && input.updates == [2], "no writes when already active")

        // Ordinary fresh install, including the edge where Input activates it immediately.
        layers = [old]
        actions = [:]
        input.current = 1
        input.usb = false
        try persist()
        input.onAdd = { definition in
            try materialize(definition)
            input.current = 2
        }
        let fresh = try await setup.inspect()
        let complete = try await setup.install(fresh)
        input.onAdd = nil
        check(!fresh.device.usb && complete.original == 1 && complete.layer == 2, "first setup over Bluetooth")
        check(input.updates == [2], "already selected layer not activated twice")
        check(
            !fm.fileExists(atPath: files.root.appendingPathComponent("adding-layer.json").path),
            "request journal cleared")
    }
}
