import Foundation

enum ZulipError: Error { case config, credentials, expiredQueue, connection }

struct ZulipAccount {
    let site: URL
    let authorization: String

    static func load(file: URL? = nil) throws -> Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let urls = file.map { [$0] } ?? [home.appendingPathComponent(".config/zulip/zuliprc"), home.appendingPathComponent(".zuliprc")]
        guard let url = urls.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else { throw ZulipError.config }
        var inAPI = false
        var fields = [String: String]()
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inAPI = line.lowercased() == "[api]"; continue }
            guard inAPI, !line.hasPrefix("#"), !line.hasPrefix(";"), let split = line.firstIndex(of: "=") else { continue }
            fields[line[..<split].trimmingCharacters(in: .whitespaces)] =
                line[line.index(after: split)...].trimmingCharacters(in: .whitespaces)
        }
        guard let email = fields["email"], !email.isEmpty, let key = fields["key"], !key.isEmpty,
              let site = fields["site"].flatMap(URL.init(string:)), site.scheme == "https", site.host != nil,
              site.user == nil, site.password == nil, site.query == nil, site.fragment == nil else { throw ZulipError.config }
        return Self(site: site, authorization: "Basic " + Data("\(email):\(key)".utf8).base64EncodedString())
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

struct ZulipEvent: Decodable {
    struct Message: Decodable { let type: String; let sender_id: Int; let timestamp: Double }
    let id: Int
    let type: String
    let flags: [String]?
    let message: Message?

    func shouldTap(userID: Int, now: Double) -> Bool {
        guard type == "message", let message, message.sender_id != userID,
              !(flags ?? []).contains("read"), now - message.timestamp < 60 else { return false }
        return message.type == "private" || message.type == "direct" || (flags ?? []).contains("mentioned")
    }
}

final class ZulipClient {
    struct Queue: Decodable {
        let queue_id: String
        var last_event_id: Int

        mutating func consume(_ batch: [ZulipEvent], userID: Int, now: Double) -> Int {
            var count = 0
            for event in batch where event.id > last_event_id {
                if event.shouldTap(userID: userID, now: now) { count += 1 }
                last_event_id = event.id
            }
            return count
        }
    }
    private struct Failure: Decodable { let code: String? }
    private let account: ZulipAccount
    private let session: URLSession

    init(_ account: ZulipAccount) {
        self.account = account
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 180
        config.httpCookieStorage = nil
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    private func request<T: Decodable>(_ path: String, method: String = "GET", parameters: [URLQueryItem] = []) async throws -> T {
        let endpoint = account.site.appendingPathComponent("api/v1").appendingPathComponent(path)
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        if !parameters.isEmpty { components.queryItems = parameters }
        var req = URLRequest(url: method == "POST" ? endpoint : components.url!)
        req.httpMethod = method
        req.setValue(account.authorization, forHTTPHeaderField: "Authorization")
        req.setValue("TrackpadNotify/0.1", forHTTPHeaderField: "User-Agent")
        if method == "POST" {
            req.httpBody = components.percentEncodedQuery?.data(using: .utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401, 403: throw ZulipError.credentials
        case 400:
            if (try? JSONDecoder().decode(Failure.self, from: data))?.code == "BAD_EVENT_QUEUE_ID" { throw ZulipError.expiredQueue }
            throw ZulipError.connection
        default: throw ZulipError.connection
        }
    }

    func userID() async throws -> Int {
        struct Profile: Decodable { let user_id: Int }
        let profile: Profile = try await request("users/me")
        return profile.user_id
    }
    func register() async throws -> Queue {
        try await request("register", method: "POST", parameters: [
            URLQueryItem(name: "event_types", value: "[\"message\"]"),
            URLQueryItem(name: "fetch_event_types", value: "[]")
        ])
    }
    func events(_ queue: Queue, blocking: Bool = true) async throws -> [ZulipEvent] {
        struct Batch: Decodable { let events: [ZulipEvent] }
        let batch: Batch = try await request("events", parameters: [
            URLQueryItem(name: "queue_id", value: queue.queue_id),
            URLQueryItem(name: "last_event_id", value: String(queue.last_event_id)),
            URLQueryItem(name: "dont_block", value: blocking ? "false" : "true")
        ])
        return batch.events
    }
    func unregister(_ queue: Queue) async {
        struct Ack: Decodable { let result: String }
        let _: Ack? = try? await request("events", method: "DELETE", parameters: [URLQueryItem(name: "queue_id", value: queue.queue_id)])
    }
}

@MainActor
final class ZulipListener {
    var issue: String?
    private var task: Task<Void, Never>?
    func restart(enabled: Bool, file: URL?, tap: @escaping (Int) -> Void) {
        task?.cancel()
        task = nil
        issue = nil
        guard enabled else { return }
        task = Task {
            var delay = 2
            while !Task.isCancelled {
                var registered: ZulipClient.Queue?
                var client: ZulipClient?
                do {
                    let api = ZulipClient(try ZulipAccount.load(file: file))
                    client = api
                    let user = try await api.userID()
                    var queue = try await api.register()
                    registered = queue
                    try Task.checkCancellation()
                    issue = nil
                    while !Task.isCancelled {
                        let batch = try await api.events(queue)
                        try Task.checkCancellation()
                        delay = 2
                        let now = Date().timeIntervalSince1970
                        let count = queue.consume(batch, userID: user, now: now)
                        if count > 0 { tap(count) }
                    }
                } catch {
                    if !Task.isCancelled {
                        switch error {
                        case ZulipError.config: issue = "Choose Zulip Credentials…"
                        case ZulipError.credentials: issue = "Replace Zulip Credentials…"
                        default: issue = "Reconnecting to Zulip"
                        }
                    }
                }
                if let client, let registered {
                    // A separate task can close the server queue even if the listener was cancelled.
                    Task { await client.unregister(registered) }
                }
                guard !Task.isCancelled else { return }
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 60)
            }
        }
    }
}
