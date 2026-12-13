import Foundation

enum T3Json: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([T3Json])
    case object([String: T3Json])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([T3Json].self) { self = .array(v) }
        else { self = .object(try c.decode([String: T3Json].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    func field(_ key: String) throws -> T3Json {
        guard let value = self[key] else { throw T3Error.protocolViolation("missing \(key) in \(self)") }
        return value
    }

    subscript(key: String) -> T3Json? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var string: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(self))
    }

    static func from<T: Encodable>(_ value: T) throws -> T3Json {
        try JSONDecoder().decode(T3Json.self, from: JSONEncoder().encode(value))
    }
}

enum T3Error: Error, Equatable, Sendable {
    case unauthorized(resourceMetadata: URL?)
    case sessionLost
    case http(Int, String)
    case rpc(Int, String)
    case tool(code: String, message: String)
    case protocolViolation(String)
    case uploadRejected(Int, String)
    case unavailable(String)
}

protocol T3Backend: Sendable {
    func projects() async throws -> [T3Project]
    func allThreads(settled: Bool, max: Int) async throws -> [T3Thread]
    func threads(projectId: String) async throws -> [T3Thread]
    func upload(_ image: T3Image) async throws -> String
    func send(threadId: String, message: String, attachmentId: String, image: T3Image) async throws -> T3Sent
    func wait(threadId: String, runId: String, rounds: Int) async throws -> T3Wait
    func recentItems(threadId: String, pages: Int) async throws -> [T3Item]
    func fullText(threadId: String, item: T3Item) async throws -> String
    func reply(threadId: String, runId: String) async throws -> String?
    func findSent(threadId: String, nonce: String) async throws -> T3Item?
}

extension T3Backend {
    func allThreads(settled: Bool = false) async throws -> [T3Thread] { try await allThreads(settled: settled, max: 600) }
    func wait(threadId: String, runId: String) async throws -> T3Wait { try await wait(threadId: threadId, runId: runId, rounds: 40) }
    func recentItems(threadId: String) async throws -> [T3Item] { try await recentItems(threadId: threadId, pages: 4) }
}

final class T3McpClient: @unchecked Sendable {
    static let protocolVersion = "2025-06-18"

    let endpoint: URL
    private let session: URLSession
    private let token: @Sendable () -> String?
    private var sessionId: String?
    private var initialized = false
    private var nextId = 1
    private let lock = NSLock()

    init(endpoint: URL, session: URLSession = .shared, token: @escaping @Sendable () -> String?) {
        self.endpoint = endpoint
        self.session = session
        self.token = token
    }

    func callTool(_ name: String, retryLostSession: Bool = true, _ arguments: [String: T3Json]) async throws -> T3Json {
        if !isInitialized() { try await initialize() }
        do {
            return try await toolResult(rpc("tools/call", ["name": .string(name), "arguments": .object(arguments)]))
        } catch T3Error.sessionLost {
            guard retryLostSession else { throw T3Error.sessionLost }
            try await initialize()
            return try await toolResult(rpc("tools/call", ["name": .string(name), "arguments": .object(arguments)]))
        }
    }

    func initialize() async throws {
        resetSession()
        let params: [String: T3Json] = [
            "protocolVersion": .string(Self.protocolVersion),
            "capabilities": .object([:]),
            "clientInfo": .object(["name": .string("Redline"), "version": .string("1")]),
        ]
        _ = try await rpc("initialize", params)
        initialized = true
        try await notify("notifications/initialized")
    }

    private func currentSession() -> String? {
        lock.lock(); defer { lock.unlock() }
        return sessionId
    }

    private func isInitialized() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return initialized
    }

    private func setSession(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        sessionId = value
    }

    private func resetSession() {
        lock.lock(); defer { lock.unlock() }
        sessionId = nil
        initialized = false
    }

    private func takeId() -> Int {
        lock.lock(); defer { lock.unlock() }
        nextId += 1
        return nextId - 1
    }

    private func request(_ body: T3Json) throws -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let s = currentSession() {
            req.setValue(s, forHTTPHeaderField: "mcp-session-id")
            req.setValue(Self.protocolVersion, forHTTPHeaderField: "mcp-protocol-version")
        }
        if let t = token() { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONEncoder().encode(body)
        return req
    }

    private func send(_ body: T3Json) async throws -> (Data, HTTPURLResponse) {
        let req = try request(body)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw T3Error.protocolViolation("not HTTP") }
        // Why: MCP 2025-06-18 says a server answers 404 to a request that carries an ended session id, and did not process it.
        if http.statusCode == 404, req.value(forHTTPHeaderField: "mcp-session-id") != nil {
            resetSession()
            throw T3Error.sessionLost
        }
        if http.statusCode == 401 {
            throw T3Error.unauthorized(resourceMetadata: Self.resourceMetadata(http.value(forHTTPHeaderField: "WWW-Authenticate")))
        }
        guard (200..<300).contains(http.statusCode) else {
            throw T3Error.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        if let s = http.value(forHTTPHeaderField: "mcp-session-id") {
            setSession(s)
        }
        return (data, http)
    }

    private func notify(_ method: String) async throws {
        _ = try await send(.object(["jsonrpc": .string("2.0"), "method": .string(method)]))
    }

    private func rpc(_ method: String, _ params: [String: T3Json]) async throws -> T3Json {
        let id = takeId()
        let (data, http) = try await send(.object([
            "jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method), "params": .object(params),
        ]))
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        let messages = type.contains("text/event-stream") ? Self.sseMessages(data) : [try JSONDecoder().decode(T3Json.self, from: data)]
        guard let reply = messages.first(where: { $0["id"] == .number(Double(id)) }) else {
            throw T3Error.protocolViolation("no reply for request \(id)")
        }
        if let error = reply["error"] {
            let code: Int
            if case .number(let n) = error["code"] { code = Int(n) } else { code = 0 }
            throw T3Error.rpc(code, error["message"]?.string ?? "")
        }
        guard let result = reply["result"] else { throw T3Error.protocolViolation("reply without result") }
        return result
    }

    private func toolResult(_ result: T3Json) throws -> T3Json {
        let structured = result["structuredContent"] ?? Self.firstTextJson(result)
        if result["isError"] == .bool(true) {
            let text = Self.firstText(result) ?? "tool failed"
            throw T3Error.tool(code: structured?["code"]?.string ?? "error", message: structured?["message"]?.string ?? text)
        }
        guard let structured else { throw T3Error.protocolViolation("tool result without structured content") }
        return structured
    }

    private static func firstText(_ result: T3Json) -> String? {
        guard case .array(let parts)? = result["content"] else { return nil }
        return parts.lazy.compactMap { $0["type"] == .string("text") ? $0["text"]?.string : nil }.first
    }

    private static func firstTextJson(_ result: T3Json) -> T3Json? {
        firstText(result).flatMap { try? JSONDecoder().decode(T3Json.self, from: Data($0.utf8)) }
    }

    static func sseMessages(_ data: Data) -> [T3Json] {
        var out: [T3Json] = []
        var buffer: [String] = []
        let flush = {
            if !buffer.isEmpty, let json = try? JSONDecoder().decode(T3Json.self, from: Data(buffer.joined(separator: "\n").utf8)) {
                out.append(json)
            }
            buffer.removeAll()
        }
        for raw in String(decoding: data, as: UTF8.self).components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            if line.isEmpty { flush() }
            else if line.hasPrefix("data:") { buffer.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
        }
        flush()
        return out
    }

    static func resourceMetadata(_ header: String?) -> URL? {
        guard let header, let range = header.range(of: "resource_metadata=\"") else { return nil }
        let rest = header[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return URL(string: String(rest[..<end]))
    }
}

struct T3Project: Decodable, Equatable, Sendable {
    let id: String
    let title: String
}

struct T3Thread: Decodable, Equatable, Sendable, Identifiable {
    let threadId: String
    let projectId: String
    let title: String
    let status: String
    let model: String
    let link: String?
    let waitingForInput: Bool?
    let updatedAt: String?
    let settled: Bool?
    let pinned: Bool?

    var id: String { threadId }
    var blocked: Bool { waitingForInput == true || status == "waiting" }
}

struct T3ThreadPage: Decodable, Equatable, Sendable {
    let threads: [T3Thread]
    let nextCursor: Int?
    let total: Int
}

struct T3Upload: Decodable, Equatable, Sendable {
    let attachmentId: String
    let relativeUrl: String
    let expiresAt: Double
    let uploadUrl: String?
}

struct T3Sent: Decodable, Equatable, Sendable {
    let threadId: String
    let messageId: String
    let runId: String
    let status: String
}

struct T3Wait: Decodable, Equatable, Sendable {
    let threadId: String
    let runId: String?
    let status: String
    let timedOut: Bool
}

struct T3Item: Decodable, Equatable, Sendable {
    let position: Int
    let itemId: String
    let runId: String?
    let messageId: String?
    let type: String
    let status: String
    let text: String?
    let textTruncated: Bool
    let nextTextOffset: Int?
}

struct T3Read: Decodable, Equatable, Sendable {
    let items: [T3Item]
    let nextPosition: Int?
    let hasMore: Bool
    let earlierPosition: Int?
}

struct T3Image: Equatable, Sendable {
    let name: String
    let mimeType: String
    let bytes: Data
}

final class T3Api: T3Backend, @unchecked Sendable {
    static let terminal: Set<String> = ["completed", "interrupted", "failed", "cancelled", "rolled_back", "idle"]
    static let needsInput = "waiting"

    let mcp: T3McpClient
    private let session: URLSession

    init(mcp: T3McpClient, session: URLSession = .shared) {
        self.mcp = mcp
        self.session = session
    }

    func projects() async throws -> [T3Project] {
        var all: [T3Project] = []
        var cursor: Int?
        repeat {
            var args: [String: T3Json] = ["limit": .number(100)]
            if let cursor { args["cursor"] = .number(Double(cursor)) }
            let page = try await mcp.callTool("t3_project_list", args)
            all += try page.field("projects").decode([T3Project].self)
            let next = try page.field("nextCursor")
            cursor = next == .null ? nil : try next.decode(Int.self)
        } while cursor != nil
        return all
    }

    func threadPage(titleContains: String? = nil, settled: Bool = false, cursor: Int? = nil, limit: Int = 100) async throws -> T3ThreadPage {
        var args: [String: T3Json] = ["allProjects": .bool(true), "settled": .bool(settled), "limit": .number(Double(limit))]
        if let cursor { args["cursor"] = .number(Double(cursor)) }
        if let titleContains, !titleContains.isEmpty { args["titleContains"] = .string(String(titleContains.prefix(256))) }
        return try await mcp.callTool("t3_thread_list", args).decode(T3ThreadPage.self)
    }

    func allThreads(settled: Bool = false, max: Int = 600) async throws -> [T3Thread] {
        var all: [T3Thread] = []
        var cursor: Int?
        repeat {
            let page = try await threadPage(settled: settled, cursor: cursor)
            all += page.threads
            guard let next = page.nextCursor, next != cursor, all.count < max, !page.threads.isEmpty else { break }
            cursor = next
        } while true
        return all
    }

    func threads(projectId: String) async throws -> [T3Thread] {
        let page = try await mcp.callTool("t3_thread_list", ["projectId": .string(projectId), "limit": .number(100)])
        return try page.field("threads").decode([T3Thread].self)
    }

    func upload(_ image: T3Image) async throws -> String {
        let prepared = try await mcp.callTool("t3_attachment_prepare_upload", ["upload": .object([
            "type": .string("image"), "name": .string(image.name), "mimeType": .string(image.mimeType),
            "sizeBytes": .number(Double(image.bytes.count)),
        ])]).decode(T3Upload.self)
        guard let url = prepared.uploadUrl.flatMap(URL.init(string:)) ?? URL(string: prepared.relativeUrl, relativeTo: mcp.endpoint) else {
            throw T3Error.protocolViolation("bad upload URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(image.mimeType, forHTTPHeaderField: "Content-Type")
        req.setValue(String(image.bytes.count), forHTTPHeaderField: "Content-Length")
        let (data, response) = try await session.upload(for: req, from: image.bytes)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw T3Error.uploadRejected(status, String(decoding: data, as: UTF8.self)) }
        return prepared.attachmentId
    }

    func send(threadId: String, message: String, attachmentId: String, image: T3Image) async throws -> T3Sent {
        try await mcp.callTool("t3_thread_send_attachments", retryLostSession: false, [
            "threadId": .string(threadId),
            "message": .string(message),
            "attachments": .array([.object([
                "type": .string("image"), "id": .string(attachmentId), "name": .string(image.name),
                "mimeType": .string(image.mimeType), "sizeBytes": .number(Double(image.bytes.count)),
            ])]),
        ]).decode(T3Sent.self)
    }

    func wait(threadId: String, runId: String, rounds: Int = 40) async throws -> T3Wait {
        var last: T3Wait?
        for _ in 0..<rounds {
            let w = try await mcp.callTool("t3_thread_wait", [
                "threadId": .string(threadId), "runId": .string(runId), "timeoutMs": .number(45000),
            ]).decode(T3Wait.self)
            last = w
            if !w.timedOut, Self.terminal.contains(w.status) || w.status == Self.needsInput { return w }
        }
        guard let last else { throw T3Error.protocolViolation("no wait result") }
        return last
    }

    func read(threadId: String, beforePosition: Int? = nil, limit: Int = 50) async throws -> T3Read {
        var args: [String: T3Json] = ["threadId": .string(threadId), "view": .string("messages"), "limit": .number(Double(limit))]
        if let beforePosition { args["beforePosition"] = .number(Double(beforePosition)) }
        return try await mcp.callTool("t3_thread_read", args).decode(T3Read.self)
    }

    func fullText(threadId: String, item: T3Item) async throws -> String {
        var text = item.text ?? ""
        var offset = item.nextTextOffset
        var truncated = item.textTruncated
        while truncated, let at = offset {
            let page = try await mcp.callTool("t3_thread_read", [
                "threadId": .string(threadId), "itemId": .string(item.itemId), "textOffset": .number(Double(at)),
            ]).decode(T3Read.self)
            guard let next = page.items.first(where: { $0.itemId == item.itemId }) else { break }
            text += next.text ?? ""
            truncated = next.textTruncated
            offset = next.nextTextOffset
        }
        return text
    }

    func recentItems(threadId: String, pages: Int = 4) async throws -> [T3Item] {
        var items: [T3Item] = []
        var before: Int?
        for _ in 0..<pages {
            let page = try await read(threadId: threadId, beforePosition: before)
            items += page.items
            guard let earlier = page.earlierPosition else { break }
            before = earlier
        }
        return items.sorted { $0.position < $1.position }
    }

    func reply(threadId: String, runId: String) async throws -> String? {
        let replies = try await recentItems(threadId: threadId).filter { $0.type == "assistant_message" && $0.runId == runId }
        guard !replies.isEmpty else { return nil }
        var parts: [String] = []
        for item in replies { parts.append(try await fullText(threadId: threadId, item: item)) }
        return parts.joined(separator: "\n\n")
    }

    func findSent(threadId: String, nonce: String) async throws -> T3Item? {
        try await recentItems(threadId: threadId).last { $0.type == "user_message" && ($0.text ?? "").contains(nonce) }
    }
}
