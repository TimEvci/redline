import Foundation
import Network
import Testing
@testable import RedlineT3

private struct Asked: Sendable {
    let connection: NWConnection
    let requestId: T3Json
    let itemId: String
}

private final class SocketServer: @unchecked Sendable {
    typealias Handler = @Sendable (SocketServer, Asked) -> Void

    private let listener: NWListener
    private let queue = DispatchQueue(label: "socket-server")
    private let handler: Handler
    private let lock = NSLock()
    private var log: [String] = []
    private var held: [Asked] = []
    private var peakHeld = 0
    private var pongs = 0

    var asked: [String] { lock.withLock { log } }
    var pongCount: Int { lock.withLock { pongs } }
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init(_ handler: @escaping Handler) async throws {
        self.handler = handler
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(connection)
        }
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; ready.resume()
                case .failed(let error): listener.stateUpdateHandler = nil; ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    private func receive(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, let data, !data.isEmpty, error == nil else { return }
            if let message = try? JSONDecoder().decode(T3Json.self, from: data) {
                if message["_tag"]?.string == "Pong" { self.lock.withLock { self.pongs += 1 } }
                if let id = message["id"], let item = message["payload"]?["itemId"]?.string {
                    self.lock.withLock { self.log.append(item) }
                    self.handler(self, Asked(connection: connection, requestId: id, itemId: item))
                }
            }
            self.receive(connection)
        }
    }

    var mostHeld: Int { lock.withLock { peakHeld } }

    func hold(_ asked: Asked, until count: Int) {
        let size = lock.withLock {
            held.append(asked)
            peakHeld = max(peakHeld, held.count)
            return held.count
        }
        if size == count { release() }
        if size == 1 { queue.asyncAfter(deadline: .now() + 1) { self.release() } }
    }

    private func release() {
        let ready = lock.withLock {
            defer { held = [] }
            return held
        }
        for one in ready.reversed() { answer(one) }
    }

    func send(_ json: T3Json, on connection: NWConnection) {
        let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: try? JSONEncoder().encode(json), contentContext: context, isComplete: true, completion: .idempotent)
    }

    func answer(_ asked: Asked, padding: Int = 0, status: String = "completed", updatedAt: String = "1") {
        let output: T3Json = .array([
            .object(["type": .string("text"), "text": .string(String(repeating: "x", count: padding))]),
            .object(["type": .string("image"), "mimeType": .string("image/png")]),
        ])
        let value: T3Json = .object(["item": .object([
            "type": .string("dynamic_tool"), "id": .string(asked.itemId), "output": output,
            "status": .string(status), "updatedAt": .string(updatedAt),
        ])])
        send(.object(["_tag": .string("Exit"), "requestId": asked.requestId,
                      "exit": .object(["_tag": .string("Success"), "value": value])]), on: asked.connection)
    }

    func fail(_ asked: Asked) {
        send(.object(["_tag": .string("Exit"), "requestId": asked.requestId, "exit": .object([
            "_tag": .string("Failure"), "cause": .array([.object(["_tag": .string("Fail"), "error": .object([:])])]),
        ])]), on: asked.connection)
    }
}

private func thread(tools: Int, status: String? = nil, updatedAt: String = "1") -> T3Json {
    .object(["threadId": .string("t1"), "items": .array((0..<tools).map { i in
        .object(["position": .number(Double(i)), "item": .object([
            "type": .string("dynamic_tool"), "id": .string("i\(i)"), "toolName": .string("device_screenshot"),
            "status": status.map(T3Json.string) ?? .null, "updatedAt": .string(updatedAt),
        ])])
    } + [.object(["position": .number(Double(tools)), "item": .object([
        "type": .string("user_message"), "id": .string("u1"), "attachments": .array([.object([
            "type": .string("image"), "id": .string("att1"), "name": .string("shot.png"), "mimeType": .string("image/png"),
            "sizeBytes": .number(10),
        ])]),
    ])])])])
}

private func device(tools: Int, server: SocketServer, window: Int = 8, stall: Duration = .seconds(20),
                    cache: T3ToolImageCache? = nil, rows: (@Sendable (Int) -> T3Json)? = nil) -> T3DeviceClient {
    let script = Script { call, index in
        switch call.path {
        case "/api/orchestration/threads/t1/transcript": .json(200, rows?(index) ?? thread(tools: tools))
        case "/api/auth/websocket-ticket/rpc": .json(200, .object(["ticket": .string("t")]))
        default: nil
        }
    }
    let credential = T3DeviceCredential(origin: URL(string: "http://127.0.0.1:\(server.port)")!, environmentId: "env-1",
                                        environmentLabel: "Studio", serverVersion: "0.1.16", accessToken: "device-token",
                                        expiresAt: Date().addingTimeInterval(3600), permissions: ["orchestration:read"])
    return T3DeviceClient(credential: credential, session: ScriptedProtocol.session(script, loopbackPort: server.port),
                          toolWindow: window, toolStall: stall, toolCache: cache)
}

private func expected(_ tools: [Int], of count: Int) -> [String] { tools.map { "tool:t1:i\($0):0" } + (count >= 0 ? ["att:att1"] : []) }

@Suite(.serialized) struct ToolImageSocket {
    @Test(.timeLimit(.minutes(1))) func requestsGoOutTogetherAndOutOfOrderAnswersKeepTheThreadOrder() async throws {
        let server = try await SocketServer { $0.hold($1, until: 8) }
        let content = try await device(tools: 8, server: server).content(threadId: "t1")
        #expect(server.mostHeld == 8)
        #expect(content.items.map(\.id) == expected(Array(0..<8), of: 8))
    }

    @Test(.timeLimit(.minutes(1))) func noMoreThanTheWindowIsOpenAtOnce() async throws {
        let open = Counter()
        let server = try await SocketServer { server, asked in
            open.add()
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(30)) {
                open.remove()
                server.answer(asked)
            }
        }
        let content = try await device(tools: 20, server: server, window: 4).content(threadId: "t1")
        #expect(content.items.count == 21)
        #expect(open.most == 4)
    }

    @Test(.timeLimit(.minutes(1))) func anAnswerOverOneMegabyteLoads() async throws {
        let server = try await SocketServer { $0.answer($1, padding: $1.itemId == "i1" ? 3_000_000 : 0) }
        let content = try await device(tools: 3, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected([0, 1, 2], of: 3))
    }

    @Test(.timeLimit(.minutes(1))) func anAnswerOverTheLimitCostsOnlyThatItem() async throws {
        let server = try await SocketServer { $0.answer($1, padding: $1.itemId == "i5" ? T3AssetSocket.maxMessageBytes : 0) }
        let content = try await device(tools: 20, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<20).filter { $0 != 5 }, of: 20))
        #expect((1...2).contains(server.asked.filter { $0 == "i5" }.count))
        #expect(Set(server.asked).count == 20)
    }

    @Test(.timeLimit(.minutes(1))) func severalAnswersOverTheLimitCostOnlyThoseItems() async throws {
        let huge: Set<String> = ["i0", "i9", "i10", "i19"]
        let server = try await SocketServer { $0.answer($1, padding: huge.contains($1.itemId) ? T3AssetSocket.maxMessageBytes : 0) }
        let content = try await device(tools: 20, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<20).filter { !huge.contains("i\($0)") }, of: 20))
    }

    @Test(.timeLimit(.minutes(1))) func aRetriedItemIsSentAloneSoItFailsOnlyOnce() async throws {
        let server = try await SocketServer { server, asked in
            if asked.itemId == "i7" { server.send(.object(["_tag": .string("Defect")]), on: asked.connection) }
            else if server.asked.count > 7 { server.answer(asked) }
        }
        let content = try await device(tools: 20, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<20).filter { $0 != 7 }, of: 20))
        #expect(server.asked.filter { $0 == "i7" }.count == 2)
    }

    @Test(.timeLimit(.minutes(1))) func oneFailedItemCostsOneItem() async throws {
        let server = try await SocketServer { $1.itemId == "i2" ? $0.fail($1) : $0.answer($1) }
        let content = try await device(tools: 12, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<12).filter { $0 != 2 }, of: 12))
        #expect(server.asked.count == 12)
    }

    @Test(.timeLimit(.minutes(1))) func aDefectCostsOnlyTheItemThatCausesIt() async throws {
        let server = try await SocketServer { server, asked in
            if asked.itemId == "i3" { server.send(.object(["_tag": .string("Defect")]), on: asked.connection) }
            else { server.answer(asked) }
        }
        let content = try await device(tools: 12, server: server).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<12).filter { $0 != 3 }, of: 12))
    }

    @Test(.timeLimit(.minutes(1))) func anItemThatIsNeverAnsweredIsSkippedAfterTheStallTime() async throws {
        let server = try await SocketServer { if $1.itemId != "i2" { $0.answer($1) } }
        let content = try await device(tools: 12, server: server, stall: .milliseconds(500)).content(threadId: "t1")
        #expect(content.items.map(\.id) == expected((0..<12).filter { $0 != 2 }, of: 12))
    }

    @Test(.timeLimit(.minutes(1))) func aSilentServerGivesUpAndKeepsTheRestOfTheThread() async throws {
        let server = try await SocketServer { _, _ in }
        let start = ContinuousClock.now
        let content = try await device(tools: 40, server: server, stall: .milliseconds(300)).content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:att1"])
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test(.timeLimit(.minutes(1))) func aPingDuringTheBatchIsAnswered() async throws {
        let server = try await SocketServer { server, asked in
            if asked.itemId == "i0" { server.send(.object(["_tag": .string("Ping")]), on: asked.connection) }
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(100)) { server.answer(asked) }
        }
        _ = try await device(tools: 2, server: server).content(threadId: "t1")
        #expect(server.pongCount == 1)
    }

    @Test(.timeLimit(.minutes(1))) func moreThanSixtyFourFramesDoNotEndTheBatch() async throws {
        let server = try await SocketServer { server, asked in
            for _ in 0..<5 { server.send(.object(["_tag": .string("Ping")]), on: asked.connection) }
            server.answer(asked)
        }
        let content = try await device(tools: 40, server: server).content(threadId: "t1")
        #expect(content.items.count == 41)
    }

    @Test(.timeLimit(.minutes(1))) func aDroppedSocketFailsTheLoadAsBefore() async throws {
        let server = try await SocketServer { server, asked in
            if asked.itemId == "i10" { asked.connection.forceCancel() } else { server.answer(asked) }
        }
        await #expect(throws: T3DeviceError.transport("The T3 Code socket closed.")) {
            try await device(tools: 40, server: server).content(threadId: "t1")
        }
    }

    @Test(.timeLimit(.minutes(1))) func cancellingStopsTheLoad() async throws {
        let server = try await SocketServer { if $1.itemId == "i0" { $0.answer($1) } }
        let client = device(tools: 40, server: server)
        let task = Task { try await client.content(threadId: "t1") }
        while server.asked.count < 8 { try await Task.sleep(for: .milliseconds(10)) }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(server.asked.count <= 9)
    }
}

@Suite(.serialized) struct ToolImageCache {
    @Test(.timeLimit(.minutes(1))) func finishedItemsAreNotAskedForAgain() async throws {
        let server = try await SocketServer { $0.answer($1) }
        let client = device(tools: 3, server: server, cache: T3ToolImageCache()) { _ in thread(tools: 3, status: "completed") }
        let first = try await client.content(threadId: "t1")
        let second = try await client.content(threadId: "t1")
        #expect(second == first)
        #expect(second.items.count == 4)
        #expect(server.asked.count == 3)
    }

    @Test(.timeLimit(.minutes(1))) func runningItemsAreAskedForAgain() async throws {
        let server = try await SocketServer { $0.answer($1, status: "running") }
        let client = device(tools: 3, server: server, cache: T3ToolImageCache()) { _ in thread(tools: 3, status: "running") }
        _ = try await client.content(threadId: "t1")
        _ = try await client.content(threadId: "t1")
        #expect(server.asked.count == 6)
    }

    @Test(.timeLimit(.minutes(1))) func aChangedItemIsAskedForAgain() async throws {
        let server = try await SocketServer { $0.answer($1, updatedAt: "1") }
        let client = device(tools: 1, server: server, cache: T3ToolImageCache()) { index in
            thread(tools: 1, status: "completed", updatedAt: index == 0 ? "1" : "2")
        }
        _ = try await client.content(threadId: "t1")
        _ = try await client.content(threadId: "t1")
        _ = try await client.content(threadId: "t1")
        #expect(server.asked.count == 3)
    }

    @Test(.timeLimit(.minutes(1))) func aFailedItemIsAskedForAgainAndANewCacheStartsEmpty() async throws {
        let server = try await SocketServer { server, asked in
            if server.asked.count == 1 { server.fail(asked) } else { server.answer(asked) }
        }
        let rows: @Sendable (Int) -> T3Json = { _ in thread(tools: 1, status: "completed") }
        let cache = T3ToolImageCache()
        let client = device(tools: 1, server: server, cache: cache, rows: rows)
        #expect(try await client.content(threadId: "t1").items.count == 1)
        #expect(try await client.content(threadId: "t1").items.count == 2)
        _ = try await device(tools: 1, server: server, cache: T3ToolImageCache(), rows: rows).content(threadId: "t1")
        #expect(server.asked.count == 3)
    }

    @Test func windowedRowsKeepWhatTheCacheNeeds() throws {
        let row = T3Json.object(["item": .object(["type": .string("dynamic_tool"), "id": .string("i1"),
                                                   "status": .string("completed"), "updatedAt": .string("7")])])
        let slim = try #require(T3ThreadContent.slim(row))
        #expect(T3ThreadContent.finishedAt(try #require(slim["item"])) == "7")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var now = 0
    private var peak = 0
    var most: Int { lock.withLock { peak } }
    func add() { lock.withLock { now += 1; peak = max(peak, now) } }
    func remove() { lock.withLock { now -= 1 } }
}
