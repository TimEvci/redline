import Foundation
@testable import RedlineT3

struct Call: Sendable {
    let path: String
    let query: String?
    let method: String
    let tool: String?
    let arguments: T3Json
    let body: Data
    let contentType: String?
    let contentLength: String?

    var key: String { tool ?? (path == "/mcp" ? method : path) }
}

enum Reply: Sendable {
    case result(T3Json)
    case toolError(String)
    case status(Int, [String: String])
    case dropped
    case sse(T3Json)
    case json(Int, T3Json)
}

final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Call] = []
    private let answer: @Sendable (Call, Int) -> Reply?

    init(_ answer: @escaping @Sendable (Call, Int) -> Reply?) { self.answer = answer }

    var calls: [Call] { lock.withLock { log } }
    var initializations: Int { calls.filter { $0.method == "initialize" }.count }
    var uploads: [Call] { calls.filter { $0.path.hasPrefix("/uploads/") } }
    func paths(_ path: String) -> [Call] { calls.filter { $0.path == path } }
    func tools(_ name: String) -> [Call] { calls.filter { $0.tool == name } }

    func handle(_ call: Call) -> Reply {
        let index = lock.withLock {
            log.append(call)
            return log.filter { $0.key == call.key }.count - 1
        }
        if let reply = answer(call, index) { return reply }
        if call.path != "/mcp" { return .status(201, [:]) }
        if call.method == "initialize" { return .status(200, ["mcp-session-id": "session-\(UUID().uuidString)"]) }
        if call.method.hasPrefix("notifications/") { return .status(202, [:]) }
        return .status(500, [:])
    }
}

final class ScriptedProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var scripts: [String: Script] = [:]

    static func session(_ script: Script) -> (URLSession, URL) {
        let host = "t3-\(UUID().uuidString.lowercased()).example.com"
        lock.withLock { scripts[host] = script }
        return (session(), URL(string: "https://\(host)/mcp")!)
    }

    static func session(_ script: Script, loopbackPort: UInt16) -> URLSession {
        lock.withLock { scripts["127.0.0.1:\(loopbackPort)"] = script }
        return session()
    }

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let script = Self.lock.withLock({ Self.scripts[url.port.map { "\(url.host ?? ""):\($0)" } ?? url.host ?? ""] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let body = Self.body(of: request)
        let rpc = (try? JSONDecoder().decode(T3Json.self, from: body)) ?? .null
        let method = rpc["method"]?.string ?? ""
        let params = rpc["params"] ?? .null
        let call = Call(path: url.path, query: url.query, method: method, tool: method == "tools/call" ? params["name"]?.string : nil,
                        arguments: params["arguments"] ?? .null, body: body, contentType: request.value(forHTTPHeaderField: "Content-Type"),
                        contentLength: request.value(forHTTPHeaderField: "Content-Length"))
        let id = rpc["id"] ?? .null
        switch script.handle(call) {
        case .dropped:
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        case .status(let code, let headers) where method == "initialize":
            respond(code, headers.merging(["Content-Type": "application/json"]) { a, _ in a },
                    Self.encode(.object(["jsonrpc": .string("2.0"), "id": id, "result": .object([:])])))
        case .status(let code, let headers):
            respond(code, headers, Data())
        case .result(let structured):
            respond(200, ["Content-Type": "application/json"], Self.encode(.object([
                "jsonrpc": .string("2.0"), "id": id, "result": .object(["structuredContent": structured, "content": .array([])]),
            ])))
        case .sse(let structured):
            let message = Self.encode(.object([
                "jsonrpc": .string("2.0"), "id": id, "result": .object(["structuredContent": structured]),
            ]))
            respond(200, ["Content-Type": "text/event-stream"], Data("event: message\ndata: \(String(decoding: message, as: UTF8.self))\n\n".utf8))
        case .json(let code, let json):
            respond(code, ["Content-Type": "application/json"], Self.encode(json))
        case .toolError(let message):
            respond(200, ["Content-Type": "application/json"], Self.encode(.object([
                "jsonrpc": .string("2.0"), "id": id,
                "result": .object(["isError": .bool(true), "content": .array([.object(["type": .string("text"), "text": .string(message)])])]),
            ])))
        }
    }

    private func respond(_ code: Int, _ headers: [String: String], _ data: Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func encode(_ json: T3Json) -> Data { (try? JSONEncoder().encode(json)) ?? Data() }

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

extension Script {
    static func api(_ answer: @escaping @Sendable (Call, Int) -> Reply?, token: String? = "token") -> (Script, T3Api) {
        let script = Script(answer)
        let (session, endpoint) = ScriptedProtocol.session(script)
        return (script, T3Api(mcp: T3McpClient(endpoint: endpoint, session: session, token: { token }), session: session))
    }
}

enum T3Reply {
    static func upload(_ id: String = "att-1") -> T3Json {
        .object(["attachmentId": .string(id), "relativeUrl": .string("/uploads/\(id)"), "expiresAt": .number(0), "uploadUrl": .null])
    }

    static func sent(_ thread: String = "t1", run: String = "run-1") -> T3Json {
        .object(["threadId": .string(thread), "messageId": .string("msg-1"), "runId": .string(run), "status": .string("running")])
    }

    static func wait(_ status: String, run: String = "run-1") -> T3Json {
        .object(["threadId": .string("t1"), "runId": .string(run), "status": .string(status), "timedOut": .bool(false)])
    }

    static func item(_ position: Int, _ type: String, _ text: String, run: String? = "run-1") -> T3Json {
        .object([
            "position": .number(Double(position)), "itemId": .string("item-\(position)"), "runId": run.map(T3Json.string) ?? .null,
            "messageId": .string("msg-\(position)"), "type": .string(type), "status": .string("completed"), "text": .string(text),
            "textTruncated": .bool(false), "nextTextOffset": .null,
        ])
    }

    static func read(_ items: [T3Json]) -> T3Json {
        .object(["items": .array(items), "nextPosition": .null, "hasMore": .bool(false), "earlierPosition": .null])
    }
}
