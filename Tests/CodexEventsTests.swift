import Foundation
import SQLite3

@main
enum CodexEventsTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        var writer: OpaquePointer?
        precondition(sqlite3_open(folder.appendingPathComponent("thread_history_1.sqlite").path, &writer) == SQLITE_OK)
        defer { sqlite3_close(writer) }
        func run(_ sql: String) { precondition(sqlite3_exec(writer, sql, nil, nil, nil) == SQLITE_OK) }
        run("""
            ATTACH DATABASE '\(folder.appendingPathComponent("state_5.sqlite").path)' AS state;
            CREATE TABLE state.threads(id TEXT PRIMARY KEY, originator TEXT, thread_source TEXT);
            INSERT INTO state.threads VALUES ('desk','Codex Desktop','user'),('agent','Codex Desktop','subagent');
            CREATE TABLE thread_turns(thread_id TEXT, status TEXT);
            CREATE TABLE thread_items(thread_id TEXT,item_id TEXT,item_type TEXT,item_json TEXT);
            INSERT INTO thread_turns VALUES ('desk','completed'),('desk','inProgress');
            """)
        let events = try CodexEvents(directory: folder)
        func expect(_ expected: [CodexEvent]) throws {
            let actual = try events.poll()
            precondition(actual == expected)
        }
        try expect([])
        run("""
            INSERT INTO thread_items VALUES ('desk','call1','agentMessage','{"questions":[{"title":"test"}]}'),
            ('agent','call2','agentMessage','{"questions":[{}]}');
            UPDATE thread_turns SET status='completed' WHERE rowid=2;
            INSERT INTO thread_turns VALUES ('agent','completed'),('desk','failed');
            """)
        try expect([.finished,.question("desk/call1")])
        let reply = [["questionItemId": #"["request_user_input_async","call1",0]"#, "answer": "OK"]]
        let body = String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
        let message = ["content": [["text": "<send_user_message_question_reply>\n" + body + "\n</send_user_message_question_reply>"]]]
        let data = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
        run("INSERT INTO thread_items VALUES ('desk','reply','userMessage','\(data)')")
        try expect([.resolved("desk/call1")])
        try expect([])
        print("Desktop completion, question, answer, baseline and subagent filtering passed.")
    }
}
