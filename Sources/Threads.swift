import Foundation
import SQLite3

let home = FileManager.default.homeDirectoryForCurrentUser
let support = home.appendingPathComponent("Library/Application Support/ThreadDial", isDirectory: true)
let t3Data = home.appendingPathComponent(".t3/userdata", isDirectory: true)
typealias Object = [String: Any]
func jsonFile(_ url: URL) throws -> Object {
    guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Object else {
        throw MicroError("Invalid JSON in " + url.lastPathComponent)
    }
    return object
}
struct MicroError: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}
func save<T: Encodable>(_ value: T, to file: String) {
    do {
        let url = support.appendingPathComponent(file)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    } catch { log("Unable to save " + file) }
}
func log(_ text: String) {
    FileHandle.standardError.write(Data(("\(ISO8601DateFormatter().string(from:Date())) \(text)\n").utf8))
}
struct Light: Equatable, Codable {
    let color: Int
    let brightness: Double
    let effect: Int
    let speed: Double
    init(_ color: Int, _ brightness: Double = 0.85, effect: Int = 1, speed: Double = 0.55) {
        self.color = color
        self.brightness = brightness
        self.effect = effect
        self.speed = speed
    }
    // The Micro on firmware 0.7.0 rejects effect 0 for individual Smart Actions.
    // Solid black with zero brightness is accepted by the hardware.
    static let off = Light(0, 0, effect: 1)
    var params: Object { ["color": color, "brightness": brightness, "effect": effect, "speed": speed] }
}
enum Phase: String, Codable {
    case working = "Working"
    case waiting = "Needs input"
    case finished = "Done"
    case error = "Failed"
    case idle = "Idle"
    var priority: Int {
        switch self {
        case .waiting: return 2
        case .working: return 1
        default: return 0
        }
    }
    var light: Light {
        switch self {
        case .working: return Light(0x1473ff, 1, effect: 4, speed: 0.76)
        case .waiting: return Light(0xff8d09, 1, effect: 6, speed: 0.6)
        case .finished: return Light(0x11e985, 0.68)
        case .error: return Light(0xff2445)
        case .idle: return Light(0xc6d6eb, 0.18)
        }
    }
    static func classify(_ state: String, needsReply: Bool, lastSeen: String, completed: String) -> Phase {
        if needsReply || state == "waiting" { return .waiting }
        switch state {
        case "starting", "queued", "preparing", "running": return .working
        case "failed": return .error
        case "completed" where lastSeen < completed: return .finished
        default: return .idle
        }
    }
}
struct Conversation: Equatable {
    let id: String
    let title: String
    let phase: Phase
    let activity: String
    let visited: String
    var project: String = "No project"
    var branch: String = ""
    func link(environment: String) -> URL? {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        guard !environment.isEmpty, !id.isEmpty,
            let a = environment.addingPercentEncoding(withAllowedCharacters: allowed),
            let b = id.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        return URL(string: "t3code://threads/\(a)/\(b)")
    }
}
struct ThreadBank: Equatable {
    static let width = 6
    var ordered: [Conversation] = []
    var saved: [String] = []
    var page = 0
    var selected: String?
    private(set) var previewID: String?
    private var originPage: Int?
    private(set) var manuallyPaged = false
    var browsing: Bool { previewID != nil }
    var preview: Conversation? { previewID.flatMap { id in ordered.first { $0.id == id } } }
    var focusIndex: Int? {
        if let previewID, let index = saved.firstIndex(of: previewID) { return index }
        if let selected, let index = saved.firstIndex(of: selected), !manuallyPaged || index / 6 == page {
            return index
        }
        return ordered.isEmpty ? nil : page * 6
    }
    func offset(_ step: Int) -> Conversation? {
        guard let focusIndex, !ordered.isEmpty else { return nil }
        let count = ordered.count
        return ordered[(focusIndex + step % count + count) % count]
    }
    var pages: Int { max(1, (ordered.count + 5) / 6) }
    var visible: [Conversation] { Array(ordered.dropFirst(page * 6).prefix(6)) }
    var working: Int { ordered.filter { $0.phase == .working }.count }
    var waiting: Int { ordered.filter { $0.phase == .waiting }.count }
    mutating func update(_ input: [Conversation]) {
        // Rank by turn timestamps, never by the constantly changing token stream.
        let ranked = input.sorted { a, b in
            if a.phase.priority != b.phase.priority { return a.phase.priority > b.phase.priority }
            return a.activity == b.activity ? a.id < b.id : a.activity > b.activity
        }
        var next = [Conversation]()
        for start in stride(from: 0, to: ranked.count, by: 6) {
            let group = Array(ranked[start..<min(start + 6, ranked.count)])
            let oldSlots = saved.dropFirst(start).prefix(group.count)
            let old = Set(oldSlots)
            var incoming = group.filter { !old.contains($0.id) }.makeIterator()
            for i in 0..<group.count {
                if saved.indices.contains(start + i),
                    let previous = group.first(where: { $0.id == saved[start + i] })
                {
                    next.append(previous)
                } else if let item = incoming.next() {
                    next.append(item)
                }
            }
        }
        // Keep the dial's order steady while browsing, even if a turn finishes.
        // All states stay live. New work joins the end until the user opens or cancels.
        if browsing {
            let byID = Dictionary(uniqueKeysWithValues: input.map { ($0.id, $0) })
            let original = Set(saved)
            next = saved.compactMap { byID[$0] } + ranked.filter { !original.contains($0.id) }
        }
        let mostRecent = input.max { $0.visited < $1.visited }
        if let recent = mostRecent, !recent.visited.isEmpty,
            recent.visited > (ordered.map(\.visited).max() ?? "")
        {
            selected = recent.id
        }
        ordered = next
        saved = next.map(\.id)
        page = min(page, pages - 1)
        if let selected, !saved.contains(selected) { self.selected = nil }
        if let previewID {
            if let position = saved.firstIndex(of: previewID) { page = position / 6 } else { cancelPreview() }
        }
    }
    mutating func followWindow(_ title: String?, syncPage: Bool) {
        guard !browsing, let title, !title.isEmpty else { return }
        let exact = ordered.filter { $0.project + " / " + $0.title == title }
        let matches =
            exact.isEmpty ? ordered.filter { title == $0.title || title.hasSuffix(" / " + $0.title) } : exact
        guard matches.count == 1, let match = matches.first, let index = saved.firstIndex(of: match.id) else {
            return
        }
        selected = match.id
        if syncPage { page = index / 6 }
    }
    mutating func turn(_ delta: Int) -> Conversation? {
        guard let target = offset(delta), let position = saved.firstIndex(of: target.id) else { return nil }
        if !browsing { originPage = page }
        previewID = target.id
        page = position / 6
        return target
    }
    mutating func cancelPreview() {
        if let originPage { page = min(originPage, pages - 1) }
        originPage = nil
        previewID = nil
    }
    mutating func open(_ id: String) {
        guard let index = saved.firstIndex(of: id) else { return }
        originPage = nil
        previewID = nil
        selected = id
        manuallyPaged = false
        page = index / 6
    }
    // A closed picker always leaves the physical keys on the six live slots.
    // The dial still starts at the thread open in T3, even on a later page.
    mutating func returnToLive() {
        cancelPreview()
        manuallyPaged = false
        page = 0
    }
    mutating func movePage(_ delta: Int) {
        let oldSlot = (focusIndex ?? 0) % 6
        manuallyPaged = true
        page = (page + pages + delta) % pages
        if browsing && !ordered.isEmpty { previewID = ordered[min(page * 6 + oldSlot, ordered.count - 1)].id }
    }

}
final class ThreadStore {
    private var handle: OpaquePointer?
    private var query: OpaquePointer?
    let folder: URL
    private var inode: UInt64?
    private(set) var environment = ""
    init(folder: URL = t3Data) { self.folder = folder }
    deinit { close() }
    func close() {
        if let q = query { sqlite3_finalize(q) }
        if let db = handle { sqlite3_close_v2(db) }
        handle = nil
        query = nil
        inode = nil
    }
    private static let sql = """
        SELECT t.thread_id, t.title, coalesce(r.status,'idle'),
            coalesce(r.completed_at,r.requested_at,t.created_at),
            coalesce(json_extract(t.payload_json,'$.lastVisitedAt'),''),
            coalesce(r.completed_at,''),
            EXISTS(SELECT 1 FROM orchestration_v2_projection_runtime_requests req
                   WHERE req.thread_id=t.thread_id AND req.status='pending'),
            coalesce(nullif(p.title,''),'No project'), coalesce(json_extract(t.payload_json,'$.branch'),'')
        FROM orchestration_v2_projection_threads t
        LEFT JOIN projection_projects p ON p.project_id=t.project_id
        LEFT JOIN orchestration_v2_projection_runs r ON r.run_id=(
                SELECT rr.run_id FROM orchestration_v2_projection_runs rr
                WHERE rr.thread_id=t.thread_id AND rr.status<>'rolled_back'
                ORDER BY rr.ordinal DESC LIMIT 1)
        WHERE t.deleted_at IS NULL AND t.archived_at IS NULL
          AND (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json,'$.settledAt') END) IS NULL
          AND (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json,'$.lineage.relationshipToParent') END) IS NOT 'subagent'
          AND (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json,'$.lineage.sideChat') END) IS NOT 1
          AND (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json,'$.lineage.workflowStep') END) IS NOT 1
          AND json_extract(t.payload_json,'$.handoff.state') IS NOT 'departed'
          AND coalesce(julianday(json_extract(t.payload_json,'$.snoozedUntil')),0) <= julianday('now')
        """
    private func connect() throws {
        let path = folder.appendingPathComponent("statev2.sqlite").path
        let current = (try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? NSNumber)?
            .uint64Value
        if query != nil && current == inode { return }
        close()
        environment = try String(contentsOf: folder.appendingPathComponent("environment-id"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !environment.isEmpty,
            sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else {
            close()
            throw MicroError("T3 data unavailable")
        }
        sqlite3_busy_timeout(handle, 100)
        sqlite3_exec(handle, "PRAGMA query_only=ON; PRAGMA cache_size=-2048;", nil, nil, nil)
        guard sqlite3_prepare_v2(handle, Self.sql, -1, &query, nil) == SQLITE_OK else {
            close()
            throw MicroError("T3 thread schema unavailable")
        }
        inode = current
    }
    func read() throws -> [Conversation] {
        try connect()
        guard let q = query else { throw MicroError("T3 database is unavailable") }
        defer { sqlite3_reset(q) }
        func string(_ col: Int32) -> String { sqlite3_column_text(q, col).map { String(cString: $0) } ?? "" }
        var results = [Conversation]()
        while true {
            let rc = sqlite3_step(q)
            if rc == SQLITE_DONE { return results }
            guard rc == SQLITE_ROW else { throw MicroError("Cannot refresh T3 threads") }
            let title = string(1)
            let seen = string(4)
            let phase = Phase.classify(
                string(2), needsReply: sqlite3_column_int(q, 6) != 0, lastSeen: seen, completed: string(5))
            results.append(
                Conversation(
                    id: string(0), title: title.isEmpty ? "New thread" : title, phase: phase, activity: string(3),
                    visited: seen, project: string(7), branch: string(8)))
        }
    }
}
