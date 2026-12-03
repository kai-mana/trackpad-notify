import Foundation
import SQLite3

enum CodexEvent: Equatable {
    case finished
    case question(String)
    case resolved(String)
}

// Read event types and IDs from the local desktop history projection. Never open transcript files.
final class CodexEvents {
    private let db: OpaquePointer
    private let historyURL: URL
    private let historyNumber: NSNumber
    private var lastTurn: Int64 = 0
    private var lastItem: Int64 = 0
    private var pendingTurns = Set<Int64>()

    static var directory: URL {
        if let home = ProcessInfo.processInfo.environment["CODEX_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    init(directory: URL = CodexEvents.directory) throws {
        historyURL = directory.appendingPathComponent("thread_history_1.sqlite")
        guard let number = try FileManager.default.attributesOfItem(atPath: historyURL.path)[.systemFileNumber] as? NSNumber else { throw StoreError.inaccessible }
        historyNumber = number
        var connection: OpaquePointer?
        guard sqlite3_open_v2(historyURL.path, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              let connection else { sqlite3_close(connection); throw StoreError.inaccessible }
        db = connection
        let state = directory.appendingPathComponent("state_5.sqlite").absoluteString + "?mode=ro"
        try rows("ATTACH DATABASE ? AS state", path: state) { _ in }
        try rows("BEGIN") { _ in }
        try rows("SELECT coalesce(max(rowid),0) FROM thread_turns") { lastTurn = sqlite3_column_int64($0, 0) }
        try rows("SELECT coalesce(max(rowid),0) FROM thread_items") { lastItem = sqlite3_column_int64($0, 0) }
        try rows("SELECT t.rowid FROM thread_turns t " + Self.desktopJoin + " AND t.status='inProgress'") {
            pendingTurns.insert(sqlite3_column_int64($0, 0))
        }
        try rows("COMMIT") { _ in }
    }

    deinit { sqlite3_close(db) }

    private static let desktopJoin = """
        JOIN state.threads s ON s.id=t.thread_id
        WHERE s.originator='Codex Desktop' AND s.thread_source='user'
        """

    private func rows(_ sql: String, path: String? = nil, _ visit: (OpaquePointer) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw StoreError.unsupported }
        defer { sqlite3_finalize(statement) }
        if let path { sqlite3_bind_text(statement, 1, path, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW { visit(statement); result = sqlite3_step(statement) }
        guard result == SQLITE_DONE else { throw result == SQLITE_BUSY || result == SQLITE_LOCKED ? StoreError.busy : StoreError.unsupported }
    }

    func poll() throws -> [CodexEvent] {
        guard try FileManager.default.attributesOfItem(atPath: historyURL.path)[.systemFileNumber] as? NSNumber == historyNumber else { throw StoreError.inaccessible }
        var events: [CodexEvent] = []
        var active = pendingTurns
        var turnEnd = lastTurn
        var itemEnd = lastItem
        try rows("BEGIN") { _ in }
        defer { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) }
        try rows("SELECT coalesce(max(rowid),0) FROM thread_turns") { turnEnd = sqlite3_column_int64($0, 0) }
        try rows("SELECT coalesce(max(rowid),0) FROM thread_items") { itemEnd = sqlite3_column_int64($0, 0) }

        // Observe new turns and revisit only turns seen in progress.
        let ids = active.map(String.init).joined(separator: ",")
        try rows("SELECT t.rowid,t.status FROM thread_turns t " + Self.desktopJoin +
                 " AND (t.rowid > \(lastTurn) OR t.rowid IN (\(ids))) ORDER BY t.rowid") { row in
            let id = sqlite3_column_int64(row, 0)
            let status = String(cString: sqlite3_column_text(row, 1))
            if status == "inProgress" { active.insert(id) }
            else {
                active.remove(id)
                if status == "completed" { events.append(.finished) }
            }
        }
        if itemEnd > lastItem {
            let filter = Self.desktopJoin + " AND t.rowid > \(lastItem)"
            // A multi-choice card is one alert, even when it contains several questions.
            let questions = "SELECT t.rowid,t.thread_id,t.item_id,0 FROM thread_items t " + filter +
                " AND t.item_type='agentMessage' AND json_array_length(t.item_json,'$.questions')>0"
            // Only extract the card ID from a structured reply. Answer text stays in SQLite.
            let start = "<send_user_message_question_reply>"
            let end = "</send_user_message_question_reply>"
            let body = "trim(substr(text,\(start.count + 1),length(text)-\(start.count + end.count)))"
            let replies = """
                WITH messages AS (SELECT t.rowid AS n,t.thread_id,
                    trim(json_extract(t.item_json,'$.content[0].text')) AS text FROM thread_items t
                    \(filter) AND t.item_type='userMessage'),
                replies AS (SELECT n,thread_id,CASE WHEN substr(text,1,\(start.count))='\(start)'
                    AND substr(text,-\(end.count))='\(end)' AND json_valid(\(body)) THEN \(body) ELSE '[]' END AS payload FROM messages)
                SELECT DISTINCT n,thread_id,json_extract(card,'$[1]'),1 FROM (
                    SELECT n,thread_id,json_extract(j.value,'$.questionItemId') AS card
                    FROM replies,json_each(payload) j WHERE j.type='object')
                WHERE CASE WHEN json_valid(card) THEN json_extract(card,'$[0]')='request_user_input_async' ELSE 0 END
                """
            try rows("SELECT * FROM (\(questions)) UNION ALL SELECT * FROM (\(replies)) ORDER BY 1") { row in
                guard let item = sqlite3_column_text(row, 2) else { return }
                let key = String(cString: sqlite3_column_text(row, 1)) + "/" + String(cString: item)
                events.append(sqlite3_column_int(row, 3) == 0 ? .question(key) : .resolved(key))
            }
        }
        try rows("COMMIT") { _ in }
        lastItem = itemEnd
        lastTurn = turnEnd
        pendingTurns = active
        return events
    }
}
