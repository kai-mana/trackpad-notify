import Foundation
import SQLite3

struct Delivery: Hashable {
    let sender: String
    let row: Int64
    let uuid: String
    let date: Double
}

enum StoreError: Error { case inaccessible, unsupported, busy }

final class DeliveryStore {
    static let systemURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    private let db: OpaquePointer
    private var query: OpaquePointer?
    private var previous: Set<Delivery>?
    private var version: Int32?
    private let path: String
    private let fileNumber: NSNumber

    init(url: URL, senders: [String]) throws {
        path = url.path
        guard let number = (try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? NSNumber else { throw StoreError.inaccessible }
        fileNumber = number
        var connection: OpaquePointer?
        guard sqlite3_open_v2(path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw StoreError.inaccessible
        }
        db = connection
        let placeholders = senders.map { _ in "?" }.joined(separator: ",")
        let sql = """
            SELECT a.identifier, r.rec_id, hex(r.uuid), r.delivered_date
            FROM app a JOIN record r ON a.app_id = r.app_id
            WHERE a.identifier COLLATE NOCASE IN (\(placeholders)) AND r.delivered_date > 0 AND r.style IN (1,2)
            """
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { throw StoreError.unsupported }
        for (index, sender) in senders.enumerated() {
            sqlite3_bind_text(query, Int32(index + 1), sender, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
    }

    deinit {
        sqlite3_finalize(query)
        sqlite3_close(db)
    }

    // Establish a baseline on startup, wake, source changes and reconnection.
    func poll() throws -> Set<Delivery> {
        let number = (try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? NSNumber
        guard number == fileNumber else { throw StoreError.inaccessible }
        var pragma: OpaquePointer?
        defer { sqlite3_finalize(pragma) }
        guard sqlite3_prepare_v2(db, "PRAGMA data_version", -1, &pragma, nil) == SQLITE_OK,
              sqlite3_step(pragma) == SQLITE_ROW else { throw StoreError.busy }
        let current = sqlite3_column_int(pragma, 0)
        guard current != version else { return [] }
        var snapshot = Set<Delivery>()
        defer { sqlite3_reset(query) }
        var step = sqlite3_step(query)
        while step == SQLITE_ROW {
            snapshot.insert(Delivery(sender: String(cString: sqlite3_column_text(query, 0)),
                                     row: sqlite3_column_int64(query, 1),
                                     uuid: String(cString: sqlite3_column_text(query, 2)),
                                     date: sqlite3_column_double(query, 3)))
            step = sqlite3_step(query)
        }
        guard step == SQLITE_DONE else { throw StoreError.busy }
        let fresh = previous.map { snapshot.subtracting($0) } ?? []
        previous = snapshot
        version = current
        return fresh
    }
}
