import Foundation
import Security

// Only the scoped Input credentials go into the login keychain. They are never
// included in layer backups, preferences, or error messages.
struct InputAuthorization {
    let service: String
    init(service: String = "com.altryne.ThreadDial.Input") { self.service = service }
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: "Input",
        ]
    }
    private static let error = MicroError("Unlock your login keychain to let ThreadDial remember Input access.")
    static func credentials(_ response: Any?) throws -> [String: String] {
        guard let values = response as? Object, let id = values["applicationId"] as? String, !id.isEmpty,
            let token = values["token"] as? String, !token.isEmpty
        else {
            throw MicroError(
                "Input did not approve the connection. Click Connect and approve ThreadDial in Input.")
        }
        return ["applicationId": id, "token": token]
    }
    func load() throws -> [String: String]? {
        var find = query
        find[kSecReturnData as String] = true
        find[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let result = SecItemCopyMatching(find as CFDictionary, &item)
        if result == errSecItemNotFound { return nil }
        guard result == errSecSuccess, let data = item as? Data else { throw Self.error }
        return try Self.credentials(JSONSerialization.jsonObject(with: data))
    }
    func save(_ credentials: [String: String]) throws {
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(credentials),
            kSecAttrLabel as String: "ThreadDial · Input",
        ]
        let result = SecItemAdd(query.merging(values) { _, b in b } as CFDictionary, nil)
        if result == errSecDuplicateItem {
            guard SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecSuccess else {
                throw Self.error
            }
        } else if result != errSecSuccess {
            throw Self.error
        }
    }
    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error }
    }
}

@MainActor protocol SetupTransport {
    func request(_ method: String, _ params: Object) async throws -> Any
}

@MainActor final class InputConnection: SetupTransport {
    static let endpoint = URL(string: "ws://127.0.0.1:19147/input")!
    private let session: URLSession
    private let socket: URLSessionWebSocketTask
    private var sequence = 0
    private var nextSend = Date.distantPast
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 125
        config.timeoutIntervalForResource = 180
        session = URLSession(configuration: config)
        socket = session.webSocketTask(with: Self.endpoint)
        socket.maximumMessageSize = 512 * 1024
        socket.resume()
    }
    func close() {
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
    func request(_ method: String, _ params: Object) async throws -> Any {
        let wait = nextSend.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        try Task.checkCancellation()
        sequence += 1
        let id = sequence
        let envelope: Object = ["jsonrpc": "2.0", "method": method, "params": params, "id": id]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let seconds: UInt64 = method == "requestAuthorization" ? 29 : (method == "addLayer" ? 120 : 9)
        let deadline = Task { [weak socket] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            socket?.cancel(with: .goingAway, reason: nil)
        }
        defer { deadline.cancel() }
        do {
            nextSend = Date().addingTimeInterval(0.275)
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
            while true {
                try Task.checkCancellation()
                guard case .string(let text) = try await socket.receive(),
                    let message = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object,
                    message["jsonrpc"] as? String == "2.0", message["id"] as? Int == id
                else { continue }
                if let result = message["result"] { return result }
                throw MicroError("Input declined the request.")
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if let urlError = error as? URLError, urlError.code == .cannotConnectToHost {
                throw MicroError("Open Input and enable its WebSocket API, then click Connect.")
            }
            switch method {
            case "authenticate": throw MicroError("Input access expired. Choose Authorize again to reconnect.")
            case "requestAuthorization":
                throw MicroError(
                    "Approve ThreadDial in Input within 30 seconds. If no prompt appears, check Input’s WebSocket API."
                )
            case "addLayer":
                throw MicroError(
                    "Couldn’t confirm the new layer. Wait for Input to finish saving, then reconnect to check it.")
            default: throw MicroError("Input didn't respond. Check the connection to your Micro and try again.")
            }
        }
    }
}

@MainActor struct PairingService {
    let client: any SetupTransport
    var files = LayerFiles()

    func authorize(saved: [String: String]?) async throws -> [String: String]? {
        if let saved {
            let response = try await client.request("authenticate", saved) as? Object
            guard response?["authenticated"] as? Bool == true else {
                throw MicroError("Input access expired. Choose Authorize again to reconnect.")
            }
            return nil
        }
        let approval = try await client.request("requestAuthorization", ["applicationName": "ThreadDial"])
        return try InputAuthorization.credentials(approval)
    }
    private func device() async throws -> MicroDevice {
        let all = try await client.request("getDevices", [:]) as? [Object] ?? []
        let available = all.filter { $0["deviceType"] as? String == "codex_micro" }
        guard !available.isEmpty else {
            throw MicroError("Connect your Codex Micro via USB and open it in Input. Then try again.")
        }
        guard available.count == 1, let id = available.first?["id"] as? Int else {
            throw MicroError("Leave just the Codex Micro you want to pair connected, then try again.")
        }
        return try await info(id)
    }
    private func info(_ id: Int) async throws -> MicroDevice {
        let raw = try await client.request("getDeviceInfo", ["deviceId": id]) as? Object ?? [:]
        return try MicroDevice.parse(id: id, info: raw)
    }
    func inspect() async throws -> LayerPlan {
        try files.inspect(await device())
    }
    func install(_ proposed: LayerPlan) async throws -> Pairing {
        let current = try await inspect()
        guard current == proposed else { throw MicroError("The layout changed. Reconnect to preview it again.") }
        let pad = proposed.device
        let plan = proposed.pairing
        var verified = proposed
        if proposed.adding {
            let definition = try files.definition
            try files.backUp(proposed)
            let result =
                try await client.request(
                    "addLayer",
                    [
                        "deviceId": pad.id, "profileIndex": pad.profile, "definition": definition,
                    ]) as? Object
            guard result?["added"] as? Bool == true else {
                throw MicroError("Input didn’t confirm the new layer. Wait for sync and reconnect.")
            }
            var problem: Error?
            for _ in 0..<60 {
                do {
                    let snapshot = try files.inspect(pad)
                    if !snapshot.adding, snapshot.pairing == plan {
                        verified = snapshot
                        break
                    }
                } catch { problem = error }
                try await Task.sleep(nanoseconds: 500_000_000)
            }
            guard !verified.adding else {
                throw problem ?? MicroError("Waiting for Input to sync. Reconnect after it finishes.")
            }
        }
        let ready = try await info(pad.id)
        guard ready.serial == pad.serial, ready.profile == pad.profile,
            [pad.active, plan.layer].contains(ready.active)
        else {
            throw MicroError("The pad or its profile changed. Reconnect to continue.")
        }
        let final = try files.inspect(ready)
        guard !final.adding, final.pairing == verified.pairing else {
            throw MicroError("Input changed the layout. Reconnect to review it.")
        }
        if ready.active != plan.layer {
            let response =
                try await client.request(
                    "setActiveProfileLayer",
                    [
                        "deviceId": pad.id, "profileIndex": pad.profile, "layerIndex": plan.layer,
                    ]) as? Object
            guard response?["changed"] as? Bool == true else {
                throw MicroError("Choose ThreadDial in Input, then reconnect.")
            }
        }
        for _ in 0..<12 {
            let check = try await info(pad.id)
            guard check.serial == pad.serial, check.profile == pad.profile else { break }
            if check.active == plan.layer {
                try files.finish(verified)
                return plan
            }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        throw MicroError(
            "Select the ThreadDial layer in Input, then reconnect. Your original layer is still available.")
    }
}
