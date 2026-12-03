import Foundation
import SQLite3

@main
enum DeliveryStoreTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("db")
        var writer: OpaquePointer?
        precondition(sqlite3_open(url.path, &writer) == SQLITE_OK)
        defer { sqlite3_close(writer) }
        func execute(_ sql: String) { precondition(sqlite3_exec(writer, sql, nil, nil, nil) == SQLITE_OK) }
        execute("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT);
            CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INT, uuid BLOB, delivered_date REAL, style INT);
            INSERT INTO app VALUES (1,'com.openai.codex'), (2,'com.example.other'), (3,'org.zulip.zulip-electron');
            INSERT INTO record VALUES (1,1,X'01',100,1);
            """)
        let store = try DeliveryStore(url: url, senders: ["com.openai.codex", "org.zulip.zulip-electron"])
        func read() throws -> [String] { try store.poll().map(\.sender).sorted() }
        func expect(_ values: [String]) throws {
            let got = try read()
            precondition(got == values)
        }
        try expect([])
        execute("INSERT INTO record VALUES (2,2,X'02',200,1),(3,1,X'03',NULL,1),(4,1,X'04',201,0);")
        try expect([])
        execute("UPDATE record SET delivered_date=202 WHERE rec_id=3; INSERT INTO record VALUES (5,3,X'05',202,2);")
        try expect(["com.openai.codex", "org.zulip.zulip-electron"])
        try expect([])
        execute("DELETE FROM record WHERE rec_id=3;")
        try expect([])
        execute("UPDATE record SET delivered_date=300 WHERE rec_id=5;")
        try expect(["org.zulip.zulip-electron"])
        try FileManager.default.moveItem(at: url, to: directory.appendingPathComponent("old"))
        do { _ = try store.poll(); fatalError("Replaced database went undetected") }
        catch StoreError.inaccessible { }
        print("Delivery filtering, baseline, deduplication, redelivery and replacement passed.")
    }
}
