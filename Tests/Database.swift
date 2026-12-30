import Foundation
import SQLite3

// Exercise the reader on an isolated database, including live changes from a second connection.
enum DatabaseChecks {
    static func run(_ check: (Bool, String) -> Void) throws {
        let fs = FileManager.default
        let dir = fs.temporaryDirectory.appendingPathComponent("thread-dial-\(UUID())")
        try fs.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: dir) }
        let path = dir.appendingPathComponent("statev2.sqlite")
        let env = dir.appendingPathComponent("environment-id")
        let store = ThreadStore(folder: dir)
        defer { store.close() }
        var db: OpaquePointer?
        func write(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw MicroError("Test fixture failed: " + String(cString: sqlite3_errmsg(db)))
            }
        }
        func create(_ environment: String) throws {
            try (environment + "\n").write(to: env, atomically: true, encoding: .utf8)
            guard sqlite3_open(path.path, &db) == SQLITE_OK else { throw MicroError("Cannot create fixture") }
            try write(
                """
                CREATE TABLE projection_projects (project_id TEXT PRIMARY KEY, title TEXT);
                INSERT INTO projection_projects VALUES ('p','Test project');
                CREATE TABLE orchestration_v2_projection_threads (
                    thread_id TEXT PRIMARY KEY, title TEXT, created_at TEXT, deleted_at TEXT, archived_at TEXT, payload_json TEXT, project_id TEXT DEFAULT 'p'
                );
                CREATE TABLE orchestration_v2_projection_runs (
                    thread_id TEXT, run_id TEXT PRIMARY KEY, ordinal INTEGER, status TEXT, requested_at TEXT, completed_at TEXT
                );
                CREATE TABLE orchestration_v2_projection_runtime_requests (thread_id TEXT, status TEXT);
                """)
        }
        func list() throws -> [String: Conversation] {
            Dictionary(uniqueKeysWithValues: try store.read().map { ($0.id, $0) })
        }
        try create("local")
        defer { sqlite3_close_v2(db) }
        try write(
            """
            INSERT INTO orchestration_v2_projection_threads(thread_id,title,created_at,deleted_at,archived_at,payload_json) VALUES
            ('live','Active','2026',null,null,'{"branch":"feature/preview"}'),
            ('idle','','2025',null,null,'{}'),
            ('done','Unseen','2025',null,null,'{"lastVisitedAt":"2025"}'),
            ('past','Awake now','2025',null,null,'{"snoozedUntil":"2001-01-01T00:00:00.000Z"}'),
            ('child','Child','2025',null,null,'{"lineage":{"relationshipToParent":"subagent"}}'),
            ('side','Side chat','2025',null,null,'{"lineage":{"sideChat":true}}'),
            ('step','Step','2025',null,null,'{"lineage":{"workflowStep":true}}'),
            ('away','Handoff','2025',null,null,'{"handoff":{"state":"departed"}}'),
            ('deleted','Deleted','2025','2026',null,'{}'),
            ('archived','Archived','2025',null,'2026','{}'),
            ('settled','Settled','2025',null,null,'{"settledAt":"2026-01-20T00:00:00.000Z"}'),
            ('asleep','Snoozed','2025',null,null,'{"snoozedUntil":"2999-01-20T00:00:00.000Z"}');
            INSERT INTO orchestration_v2_projection_runs VALUES
            ('live','r1',1,'failed','2021','2022'),
            ('live','r2',2,'running','2023',null),
            ('live','r3',3,'rolled_back','2024','2025'),
            ('done','r4',1,'completed','2025','2026'),
            ('child','r5',1,'running','2024',null);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('live','resolved'), ('idle','cancelled');
            """)
        let first = try list()
        check(store.environment == "local", "environment newline trimmed")
        check(
            first["live"]?.project == "Test project" && first["live"]?.branch == "feature/preview",
            "preview context")
        check(
            Set(first.keys) == ["live", "idle", "done", "past"], "filter hidden, departed, archived and child work"
        )
        check(
            first["live"]?.phase == .working && first["live"]?.activity == "2023", "use latest non-rolled-back run"
        )
        check(first["done"]?.phase == .finished, "unread result from database")
        check(first["idle"]?.phase == .idle && first["idle"]?.title == "New thread", "thread without a run")
        try write("INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('live','pending')")
        check(try list()["live"]?.phase == .waiting, "question changes the key on the next read")
        try write(
            """
            UPDATE orchestration_v2_projection_runtime_requests SET status='resolved' WHERE status='pending';
            UPDATE orchestration_v2_projection_threads SET payload_json='{"lastVisitedAt":"2027"}' WHERE thread_id='done';
            UPDATE orchestration_v2_projection_threads SET archived_at='2026' WHERE thread_id='past';
            """)
        let resumed = try list()
        check(resumed["live"]?.phase == .working, "resolved question resumes blue pulse")
        check(resumed["done"]?.phase == .idle, "seen result no longer green")
        check(resumed["past"] == nil, "archived work drops from the map")
        try write(
            "UPDATE orchestration_v2_projection_runs SET status='completed', completed_at='2027' WHERE run_id='r2'"
        )
        check(try list()["live"]?.phase == .finished, "live run ends and changes to green")
        sqlite3_close_v2(db)
        db = nil
        try fs.moveItem(at: path, to: dir.appendingPathComponent("old.sqlite"))
        try create("replacement")
        try write(
            "INSERT INTO orchestration_v2_projection_threads(thread_id,title,created_at,deleted_at,archived_at,payload_json) VALUES ('other','Other','2026',null,null,'{}')"
        )
        let last = try list()
        check(
            Set(last.keys) == ["other"] && store.environment == "replacement",
            "reconnect when T3 replaces its database")
    }
}
