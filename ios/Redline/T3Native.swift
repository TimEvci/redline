import CryptoKit
import Foundation

protocol T3RpcCalling: Sendable {
    func exit(_ tag: String, payload: T3Json, timeout: Duration) async throws -> T3Json?
}

struct T3SocketRpc: T3RpcCalling {
    let client: T3DeviceClient

    func exit(_ tag: String, payload: T3Json, timeout: Duration) async throws -> T3Json? {
        let socket = T3AssetSocket(client: client)
        defer { socket.close() }
        return try await socket.exit(tag, payload: payload, timeout: timeout)
    }
}

enum T3RpcOutcome: Equatable, Sendable {
    case success(T3Json)
    case forbidden(String)
    case failed(tag: String, message: String)

    static func parse(_ exit: T3Json?) -> T3RpcOutcome {
        guard let exit else { return .failed(tag: "", message: "T3 Code sent no answer.") }
        if exit["_tag"]?.string == "Success" { return .success(exit["value"] ?? .null) }
        if case .array(let causes)? = exit["cause"] {
            for cause in causes where cause["_tag"]?.string == "Fail" {
                guard let error = cause["error"] else { continue }
                if let scope = error["requiredPermission"]?.string ?? error["requiredScope"]?.string { return .forbidden(scope) }
                return .failed(tag: error["_tag"]?.string ?? "", message: error["message"]?.string ?? "T3 Code refused the request.")
            }
        }
        return .failed(tag: "", message: "T3 Code could not finish the request.")
    }
}

final class T3NativeClient: T3Backend, @unchecked Sendable {
    static let upload = "attachments.createUploadUrl"
    static let dispatch = "orchestration.dispatchCommand"
    static let imageMimes: Set<String> = ["image/gif", "image/jpeg", "image/png", "image/webp"]
    static let maxImageBytes = 10 * 1024 * 1024
    static let uploadPrefix = "/api/attachments/upload/"

    let device: T3DeviceClient
    private let rpc: any T3RpcCalling
    private let session: URLSession
    private let pause: @Sendable (Duration) async throws -> Void

    init(credential: T3DeviceCredential, session: URLSession = .shared, rpc: (any T3RpcCalling)? = nil,
         pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        device = T3DeviceClient(credential: credential, session: session)
        self.rpc = rpc ?? T3SocketRpc(client: device)
        self.session = session
        self.pause = pause
    }

    var origin: URL { device.credential.origin }

    func projects() async throws -> [T3Project] {
        try await mapped {
            try await self.device.verifyHost()
            return try Self.projects(fromShell: try await self.device.send(self.device.authorized("api/orchestration/shell")))
        }
    }

    func allThreads(settled: Bool, max: Int) async throws -> [T3Thread] {
        try await mapped {
            let shell = try await self.device.send(self.device.authorized("api/orchestration/shell"))
            return Array(try Self.threads(fromShell: shell).filter { ($0.settled == true) == settled }.prefix(max))
        }
    }

    func threads(projectId: String) async throws -> [T3Thread] {
        try await allThreads(settled: false, max: .max).filter { $0.projectId == projectId }
    }

    func upload(_ image: T3Image) async throws -> String {
        guard Self.imageMimes.contains(image.mimeType), (1...Self.maxImageBytes).contains(image.bytes.count) else {
            throw T3Error.uploadRejected(0, "T3 Code accepts PNG, JPEG, GIF or WebP up to 10 MB.")
        }
        let prepared = try await mapped {
            try await self.device.verifyHost()
            let exit = try await self.rpc.exit(Self.upload, payload: Self.uploadRequest(image), timeout: .seconds(20))
            return try Self.value(exit)
        }
        guard let attachmentId = prepared["attachmentId"]?.string, !attachmentId.isEmpty,
              let url = Self.uploadURL(prepared["relativeUrl"]?.string, origin: origin) else {
            throw T3Error.protocolViolation("bad upload URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(image.mimeType, forHTTPHeaderField: "Content-Type")
        req.setValue(String(image.bytes.count), forHTTPHeaderField: "Content-Length")
        let (data, response) = try await session.upload(for: req, from: image.bytes)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw T3Error.uploadRejected(status, String(decoding: data, as: UTF8.self)) }
        return attachmentId
    }

    func send(threadId: String, message: String, attachmentId: String, image: T3Image) async throws -> T3Sent {
        let id = Self.commandId(threadId: threadId, attachmentId: attachmentId)
        let command = Self.dispatchCommand(id: id, threadId: threadId, message: message, attachmentId: attachmentId, image: image)
        try await mapped { try await self.device.verifyHost() }
        let exit: T3Json?
        do {
            exit = try await rpc.exit(Self.dispatch, payload: command, timeout: .seconds(60))
        } catch let error as T3DeviceError where error.endsPairing {
            throw T3Error.unauthorized(resourceMetadata: nil)
        } catch {
            throw T3Error.unavailable("Redline could not confirm the send.")
        }
        switch T3RpcOutcome.parse(exit) {
        case .success: break
        case .forbidden(let scope): throw T3Error.tool(code: "insufficient_scope", message: T3DeviceError.insufficientScope(scope).message)
        case .failed(_, let message): throw T3Error.unavailable(message)
        }
        for attempt in 0..<15 {
            if attempt > 0 { try await pause(.seconds(1)) }
            guard let window = try? await snapshot(threadId: threadId) else { continue }
            let row = window.items.first { $0.type == "user_message" && $0.messageId == id }?.runId
            if let run = window.runs.first(where: { $0.userMessageId == id || $0.id == row }) {
                return T3Sent(threadId: threadId, messageId: id, runId: run.id, status: run.status)
            }
            if let row { return T3Sent(threadId: threadId, messageId: id, runId: row, status: "queued") }
        }
        return T3Sent(threadId: threadId, messageId: id, runId: "", status: "queued")
    }

    func wait(threadId: String, runId: String, rounds: Int) async throws -> T3Wait {
        let deadline = ContinuousClock.now + .seconds(45 * max(rounds, 1))
        var interval = Duration.seconds(1)
        var last: String?
        while true {
            if let run = try await snapshot(threadId: threadId).runs.first(where: { $0.id == runId }) {
                last = run.status
                if T3Api.terminal.contains(run.status) || run.status == T3Api.needsInput {
                    return T3Wait(threadId: threadId, runId: runId, status: run.status, timedOut: false)
                }
            }
            guard ContinuousClock.now + interval < deadline else {
                return T3Wait(threadId: threadId, runId: runId, status: last ?? "unknown", timedOut: true)
            }
            try await pause(interval)
            interval = min(interval * 2, .seconds(4))
        }
    }

    func recentItems(threadId: String, pages: Int) async throws -> [T3Item] {
        try await snapshot(threadId: threadId).items
    }

    func fullText(threadId: String, item: T3Item) async throws -> String { item.text ?? "" }

    func reply(threadId: String, runId: String) async throws -> String? {
        let parts = try await snapshot(threadId: threadId).items
            .filter { $0.type == "assistant_message" && $0.runId == runId }
            .compactMap(\.text).filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    func findSent(threadId: String, nonce: String) async throws -> T3Item? {
        try await snapshot(threadId: threadId).items.last { $0.type == "user_message" && ($0.text ?? "").contains(nonce) }
    }

    struct Snapshot: Equatable, Sendable {
        struct Run: Equatable, Sendable {
            let id: String
            let userMessageId: String
            let status: String
        }

        let items: [T3Item]
        let runs: [Run]
    }

    func snapshot(threadId: String) async throws -> Snapshot {
        guard let url = T3ThreadPath.bounded(origin: origin, threadId: threadId) else { throw T3Error.tool(code: "not_found", message: "No such thread.") }
        return try await mapped { try Self.snapshot(try await self.device.send(self.device.authorized(url)), threadId: threadId) }
    }

    private func mapped<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        do { return try await body() } catch let error as T3DeviceError { throw Self.translate(error) }
    }

    static func translate(_ error: T3DeviceError) -> T3Error {
        if error.endsPairing { return .unauthorized(resourceMetadata: nil) }
        switch error {
        case .insufficientScope: return .tool(code: "insufficient_scope", message: error.message)
        case .notFound: return .tool(code: "not_found", message: error.message)
        default: return .unavailable(error.message)
        }
    }

    static func value(_ exit: T3Json?) throws -> T3Json {
        switch T3RpcOutcome.parse(exit) {
        case .success(let value): return value
        case .forbidden(let scope): throw T3DeviceError.insufficientScope(scope)
        case .failed(_, let message): throw T3DeviceError.transport(message)
        }
    }

    static func uploadRequest(_ image: T3Image) -> T3Json {
        .object(["type": .string("image"), "name": .string(image.name), "mimeType": .string(image.mimeType),
                 "sizeBytes": .number(Double(image.bytes.count))])
    }

    static func uploadURL(_ relative: String?, origin: URL) -> URL? {
        guard let relative, relative.count <= 4096, relative.hasPrefix(uploadPrefix) else { return nil }
        let token = relative.dropFirst(uploadPrefix.count)
        guard !token.isEmpty, token != ".", token != "..",
              token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_.-".contains($0)) }),
              let url = URL(string: relative, relativeTo: origin)?.absoluteURL, T3Pairing.sameOrigin(url, origin) else { return nil }
        return url
    }

    static func commandId(threadId: String, attachmentId: String) -> String {
        var bytes = Array(SHA256.hash(data: Data("redline\u{1F}\(threadId)\u{1F}\(attachmentId)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])).uuidString.lowercased()
    }

    static func dispatchCommand(id: String, threadId: String, message: String, attachmentId: String, image: T3Image) -> T3Json {
        .object([
            "type": .string("message.dispatch"),
            "commandId": .string(id),
            "threadId": .string(threadId),
            "messageId": .string(id),
            "text": .string(message),
            "attachments": .array([.object([
                "type": .string("image"), "id": .string(attachmentId), "name": .string(image.name),
                "mimeType": .string(image.mimeType), "sizeBytes": .number(Double(image.bytes.count)),
            ])]),
            "dispatchMode": .object(["type": .string("queue_after_active")]),
            "createdBy": .string("user"),
            "creationSource": .string("mobile"),
        ])
    }

    static func projects(fromShell json: T3Json) throws -> [T3Project] {
        guard case .array(let projects)? = json["projects"] else { throw T3DeviceError.malformed("a project list") }
        return projects.compactMap { p in
            guard let id = p["id"]?.string, let title = p["title"]?.string else { return nil }
            return T3Project(id: id, title: title)
        }
    }

    static func threads(fromShell json: T3Json) throws -> [T3Thread] {
        guard case .array(let threads)? = json["threads"] else { throw T3DeviceError.malformed("a thread list") }
        let present = { (value: T3Json?) in value.map { $0 != .null } ?? false }
        return threads.compactMap { t -> T3Thread? in
            guard let id = t["id"]?.string, let projectId = t["projectId"]?.string, let title = t["title"]?.string,
                  !present(t["archivedAt"]) else { return nil }
            let status = t["status"]?.string ?? "idle"
            return T3Thread(threadId: id, projectId: projectId, title: title, status: status,
                            model: t["modelSelection"]?["model"]?.string ?? "", link: nil,
                            waitingForInput: present(t["pendingRuntimeRequest"]) || status == T3Api.needsInput,
                            updatedAt: t["updatedAt"]?.string, settled: present(t["settledAt"]), pinned: present(t["pinnedAt"]))
        }.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
    }

    static func snapshot(_ json: T3Json, threadId: String) throws -> Snapshot {
        guard let projection = json["projection"], projection["thread"]?["id"]?.string == threadId,
              case .array(let rows)? = projection["visibleTurnItems"] else { throw T3DeviceError.malformed("a thread window") }
        var texts: [String: String] = [:]
        if case .array(let messages)? = projection["messages"] {
            for m in messages { if let id = m["id"]?.string, let text = m["text"]?.string { texts[id] = text } }
        }
        let items = rows.enumerated().compactMap { index, row -> T3Item? in
            let item = row["item"] ?? .null
            guard let type = item["type"]?.string, let itemId = item["id"]?.string else { return nil }
            let position = if case .number(let n)? = row["position"] { Int(n) } else { index }
            let messageId = item["messageId"]?.string
            let inline = item["text"]?.string
            let omitted = item["textOmitted"].map { $0 != .null && $0 != .bool(false) } ?? false
            let text = omitted || inline == nil ? messageId.flatMap { texts[$0] } ?? inline : inline
            return T3Item(position: position, itemId: itemId, runId: item["runId"]?.string, messageId: messageId, type: type,
                          status: item["streaming"] == .bool(true) ? "streaming" : "completed", text: text,
                          textTruncated: false, nextTextOffset: nil)
        }.sorted { $0.position < $1.position }
        var runs: [Snapshot.Run] = []
        if case .array(let list)? = projection["runs"] {
            runs = list.compactMap { r in
                guard let id = r["id"]?.string, let message = r["userMessageId"]?.string, let status = r["status"]?.string else { return nil }
                return Snapshot.Run(id: id, userMessageId: message, status: status)
            }
        }
        return Snapshot(items: items, runs: runs)
    }
}
