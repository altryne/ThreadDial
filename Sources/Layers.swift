import Foundation

// The public Input API can append a layer but cannot export the previous keymap.
// Read Input's local JSON for backups and verification. All writes to the pad go
// through Input. Never modify Input's own files, even when recovering a setup.
struct MicroDevice: Equatable {
    let id: Int
    let serial: String
    let profile: Int
    let active: Int
    let usb: Bool

    static func parse(id: Int, info: Object) throws -> MicroDevice {
        guard id > 0, info["deviceType"] as? String == "codex_micro",
            let serial = info["serialNumber"] as? String,
            serial.range(of: "^[A-Za-z0-9_-]{1,160}$", options: .regularExpression) != nil,
            let state = info["deviceStatus"] as? Object,
            let profile = state["selectedProfileIndex"] as? Int, profile >= 0,
            let layer = state["selectedLayerIndex"] as? Int, layer > 0
        else { throw MicroError("Wait for Input to finish loading the Codex Micro, then try again.") }
        return MicroDevice(
            id: id, serial: serial, profile: profile, active: layer,
            usb: info["isUsbConnection"] as? Bool == true)
    }
}

struct LayerPlan: Equatable {
    let device: MicroDevice
    let pairing: Pairing
    let adding: Bool
    // Changes between inspection and the user accepting the plan require a new review.
    let keymap: Data
    let smartActions: Data
}

struct LayerFiles {
    var root = support
    var devices = home.appendingPathComponent("Library/Application Support/input/devices")
    var definitionURL = Bundle.main.url(forResource: "Layer", withExtension: "json")

    private struct Pending: Codable {
        var pairing: Pairing
        var backup: UUID
        var requested: Date
    }
    private var pendingURL: URL { root.appendingPathComponent("adding-layer.json") }

    static func prepare(_ folder: URL) throws {
        let files = FileManager.default
        try files.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw MicroError("The ThreadDial data folder must be a regular folder.")
        }
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    private func store(_ data: Data, at url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func pending() throws -> Pending? {
        guard FileManager.default.fileExists(atPath: pendingURL.path) else { return nil }
        return try JSONDecoder().decode(Pending.self, from: Data(contentsOf: pendingURL))
    }

    var definition: Object {
        get throws {
            guard let definitionURL, let d = try? jsonFile(definitionURL),
                d["name"] as? String == "ThreadDial", d["devices"] as? [String] == ["codex_micro"],
                let layer = d["layer"] as? Object, layer["name"] as? String == "ThreadDial",
                let layout = layer["layout"] as? Object, let actions = d["smartActions"] as? [Object],
                actions.count == 20
            else { throw MicroError("Download a fresh copy of ThreadDial. The layer is missing.") }
            var lookup = Object()
            for action in actions {
                guard let id = action["id"] as? Int else { throw Self.invalid }
                lookup["SA_\(id)"] = action
            }
            let ids = try Self.actions(layout, lookup, exported: true)
            guard Set(ids) == KeyGate.allowed else { throw Self.invalid }
            return d
        }
    }

    private static let invalid = MicroError(
        "The ThreadDial layer does not match this version. Check its keys in Input or rename it to keep it separate."
    )
    private static let changed = MicroError(
        "The pad or its profile changed. Check Input and reconnect before continuing.")

    private static func actions(_ layout: Object, _ actions: Object, exported: Bool) throws -> [String] {
        func keys(_ name: String) throws -> [[String]] {
            if !exported, let rows = layout[name] as? [[String]] { return rows }
            guard let rows = layout[name] as? [[Object]] else { throw invalid }
            return try rows.map { row in
                try row.map { item in
                    guard let key = item["keycode"] as? String else { throw invalid }
                    return key
                }
            }
        }
        let base = try keys(exported ? "base" : "keymap")
        let dial = try keys("encoders")
        guard base.map(\.count) == [2, 4, 4, 3], dial.map(\.count) == [3],
            let stick = layout["joystick"] as? Object, stick["type"] as? String == "RADIAL",
            let sectors = stick["sectors"] as? [Object], sectors.count == 4
        else { throw invalid }
        let angles = [0.625, 0.875, 0.125, 0.375]
        var keysInOrder = base.flatMap { $0 } + dial.flatMap { $0 }
        for (i, sector) in sectors.enumerated() {
            guard sector["a1"] as? Double == angles[i], sector["a2"] as? Double == angles[(i + 1) % 4],
                let key = sector["k"] as? String
            else { throw invalid }
            keysInOrder.append(key)
        }
        return try keysInOrder.map { key in
            guard let action = actions[key] as? Object, action["type"] as? String == "API",
                let payload = action["payload"] as? Object, let id = payload["id"] as? String
            else { throw invalid }
            return id
        }
    }

    private func layers(_ raw: Data, _ profile: Int) throws -> [Object] {
        guard let doc = try JSONSerialization.jsonObject(with: raw) as? Object,
            let profiles = doc["profiles"] as? [Object], profiles.indices.contains(profile),
            let layers = profiles[profile]["layers"] as? [Object], !layers.isEmpty
        else { throw Self.changed }
        return layers
    }

    private func read(_ device: MicroDevice) throws -> (Data, Data) {
        let dir = devices.appendingPathComponent("serial-codex_micro-" + device.serial)
        guard let map = try? Data(contentsOf: dir.appendingPathComponent("keymap.json")),
            let actions = try? Data(contentsOf: dir.appendingPathComponent("smart_actions.json"))
        else { throw MicroError("Open your Codex Micro in Input and wait for its keymap to load, then retry.") }
        return (map, actions)
    }

    private func verify(_ layer: Object, actions: Data) throws {
        let spec = try definition
        guard let layout = layer["layout"] as? Object,
            let data = try JSONSerialization.jsonObject(with: actions) as? Object,
            let existing = data["smartActions"] as? Object,
            let expected = (spec["layer"] as? Object)?["layout"] as? Object,
            let exported = spec["smartActions"] as? [Object]
        else { throw Self.invalid }
        var table = Object()
        for action in exported {
            guard let id = action["id"] as? Int else { throw Self.invalid }
            table["SA_\(id)"] = action
        }
        guard try Self.actions(layout, existing, exported: false) == Self.actions(expected, table, exported: true)
        else { throw Self.invalid }
    }

    private func backupURL(_ id: UUID) -> URL {
        root.appendingPathComponent("Backups").appendingPathComponent(id.uuidString)
    }

    func inspect(_ device: MicroDevice) throws -> LayerPlan {
        let (map, actions) = try read(device)
        let current = try layers(map, device.profile)
        guard device.active <= current.count else { throw Self.changed }
        let rows = current.indices.filter { current[$0]["name"] as? String == "ThreadDial" }
        guard rows.count <= 1 else { throw Self.invalid }
        let index = rows.first ?? current.count
        let adding = rows.isEmpty
        if adding && current.count >= 6 {
            throw MicroError("This profile is full. Choose a profile with a free layer in Input.")
        }
        let previous = try? Pairing.load(from: root)
        var original = device.active
        if !adding {
            try verify(current[index], actions: actions)
            if original == index + 1 {
                if let previous, previous.serial == device.serial, previous.profile == device.profile,
                    previous.original > 0, previous.original <= current.count, previous.original != original
                {
                    original = previous.original
                } else {
                    original = current.indices.first { $0 != index }.map { $0 + 1 } ?? original
                }
            }
        }
        if let pending = try pending() {
            let plan = pending.pairing
            guard plan.serial == device.serial, plan.profile == device.profile, plan.layer == index + 1 else {
                throw MicroError(
                    "Finish setup on the original Micro and profile first. Your backup is still in ThreadDial’s data folder."
                )
            }
            let archive = backupURL(pending.backup)
            let before = try layers(
                Data(contentsOf: archive.appendingPathComponent("keymap.json")), device.profile)
            func normalized(_ row: Object) -> NSDictionary {
                var result = row
                if result["os"] == nil { result["os"] = 0 }
                return result as NSDictionary
            }
            guard before.count == index, before.map(normalized) == current.prefix(index).map(normalized) else {
                throw MicroError(
                    "The original layers changed. ThreadDial kept your backup and will not activate a new layer.")
            }
            if adding && Date().timeIntervalSince(pending.requested) < 125 {
                throw MicroError(
                    "Input is still saving the layer. Wait up to two minutes, then reconnect. No second layer will be added."
                )
            }
            original = plan.original
        }
        let pairing = Pairing(serial: device.serial, profile: device.profile, layer: index + 1, original: original)
        return LayerPlan(device: device, pairing: pairing, adding: adding, keymap: map, smartActions: actions)
    }

    func backUp(_ plan: LayerPlan) throws {
        guard plan.adding else { return }
        try Self.prepare(root)
        let id = UUID()
        let dest = backupURL(id)
        try Self.prepare(dest)
        try store(plan.keymap, at: dest.appendingPathComponent("keymap.json"))
        try store(plan.smartActions, at: dest.appendingPathComponent("smart_actions.json"))
        let note = Pending(pairing: plan.pairing, backup: id, requested: Date())
        try store(JSONEncoder().encode(note), at: pendingURL)
    }

    func finish(_ plan: LayerPlan) throws {
        guard !plan.adding else { throw Self.invalid }
        try Self.prepare(root)
        try store(JSONEncoder().encode(plan.pairing), at: root.appendingPathComponent("layer.json"))
        if FileManager.default.fileExists(atPath: pendingURL.path) {
            try FileManager.default.removeItem(at: pendingURL)
        }
    }
}
