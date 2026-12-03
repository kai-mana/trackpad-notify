import Foundation

@main enum ZulipTests {
    static func main() async throws {
        let base = Date().timeIntervalSince1970
        func tap(_ type: String, flags: [String], sender: Int = 2, age: Double = 1) -> Bool {
            ZulipEvent(id: 1, type: "message", flags: flags, message: .init(type: type, sender_id: sender, timestamp: base - age))
                .shouldTap(userID: 1, now: base)
        }
        precondition(tap("private", flags: []))
        precondition(tap("stream", flags: ["mentioned"]))
        precondition(!tap("stream", flags: ["wildcard_mentioned"]))
        precondition(!tap("private", flags: ["read"]))
        precondition(!tap("private", flags: [], sender: 1))
        precondition(!tap("private", flags: [], age: 61))
        print("Zulip DM, mention, self, read and stale-message filters passed.")
        let dm = ZulipEvent.Message(type: "private", sender_id: 2, timestamp: base)
        let batch = [1, 2, 2, 5].map { ZulipEvent(id: $0, type: "message", flags: [], message: dm) }
        var queue = ZulipClient.Queue(queue_id: "fixture", last_event_id: 0)
        precondition(queue.consume(batch, userID: 1, now: base) == 3)
        precondition(queue.consume(batch, userID: 1, now: base) == 0)
        if CommandLine.arguments.contains("--live") {
            let api = ZulipClient(try ZulipAccount.load())
            _ = try await api.userID()
            let queue = try await api.register()
            _ = try await api.events(queue, blocking: false)
            await api.unregister(queue)
            print("Authenticated, registered, and polled the configured Zulip server.")
        }
    }
}
