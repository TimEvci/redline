import Foundation
import Testing
@testable import RedlineT3

private final class FakeRpc: T3RpcCalling, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [(tag: String, payload: T3Json)] = []
    private let answer: @Sendable (String, T3Json) throws -> T3Json?

    init(_ answer: @escaping @Sendable (String, T3Json) throws -> T3Json?) { self.answer = answer }

    var calls: [(tag: String, payload: T3Json)] { lock.withLock { log } }
    func tags(_ tag: String) -> [T3Json] { calls.filter { $0.tag == tag }.map(\.payload) }

    func exit(_ tag: String, payload: T3Json, timeout: Duration) async throws -> T3Json? {
        lock.withLock { log.append((tag, payload)) }
        return try answer(tag, payload)
    }
}

private enum Native {
    static let environment = "env-1"

    static func success(_ value: T3Json) -> T3Json { .object(["_tag": .string("Success"), "value": value]) }

    static func failure(_ error: T3Json) -> T3Json {
        .object(["_tag": .string("Failure"), "cause": .array([.object(["_tag": .string("Fail"), "error": error])])])
    }

    static func descriptor(_ id: String = environment) -> Reply {
        .json(200, .object(["environmentId": .string(id), "label": .string("Studio"), "serverVersion": .string("0.1.16"),
                            "orchestrationProtocolVersion": .number(2)]))
    }

    static func token(_ scope: String) -> Reply {
        .json(200, .object(["access_token": .string("tok"), "token_type": .string("Bearer"), "expires_in": .number(3600), "scope": .string(scope)]))
    }

    static func session(_ permissions: [String]) -> Reply {
        .json(200, .object(["authenticated": .bool(true), "permissions": .array(permissions.map(T3Json.string))]))
    }

    static func item(_ position: Int, _ type: String, _ text: String, run: String?, message: String? = nil) -> T3Json {
        .object(["position": .number(Double(position)), "item": .object([
            "type": .string(type), "id": .string("i\(position)"), "runId": run.map(T3Json.string) ?? .null,
            "messageId": .string(message ?? "m\(position)"), "text": .string(text), "streaming": .bool(false),
        ])])
    }

    static func bounded(_ thread: String, items: [T3Json], runs: [(String, String, String)], messages: [T3Json] = []) -> Reply {
        .json(200, .object(["projection": .object([
            "thread": .object(["id": .string(thread), "title": .string("Thread")]),
            "visibleTurnItems": .array(items),
            "messages": .array(messages),
            "runs": .array(runs.map { .object(["id": .string($0.0), "userMessageId": .string($0.1), "status": .string($0.2)]) }),
        ])]))
    }

    static func setup(_ answer: @escaping @Sendable (Call, Int) -> Reply?) -> (Script, URLSession, URL) {
        let script = Script { call, index in
            if call.path == "/.well-known/t3/environment" { return answer(call, index) ?? descriptor() }
            return answer(call, index)
        }
        let (session, endpoint) = ScriptedProtocol.session(script)
        var c = URLComponents()
        c.scheme = endpoint.scheme
        c.host = endpoint.host()
        return (script, session, c.url!)
    }

    static func credential(_ origin: URL, permissions: [String] = T3DeviceScope.native) -> T3DeviceCredential {
        T3DeviceCredential(origin: origin, environmentId: environment, environmentLabel: "Studio", serverVersion: "0.1.16",
                           accessToken: "tok", expiresAt: Date().addingTimeInterval(3600), permissions: permissions)
    }

    static func form(_ body: Data) -> [String: String] {
        var c = URLComponents()
        c.percentEncodedQuery = String(decoding: body, as: UTF8.self)
        return Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?
    var value: String? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

@Suite struct NativePairing {
    @Test func asksForReadOperateAndFileReadAndBindsTheHost() async throws {
        let (script, session, origin) = Native.setup { call, _ in
            switch call.path {
            case "/oauth/token": Native.token("orchestration:read orchestration:operate filesystem:read")
            case "/api/auth/session": Native.session(T3DeviceScope.native)
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        let credential = try await T3DeviceClient.pair(target, profile: .native, session: session)
        let form = Native.form(try #require(script.paths("/oauth/token").first).body)
        #expect(form["scope"] == "orchestration:read orchestration:operate filesystem:read")
        #expect(form["subject_token"] == "PAIRCODE2345")
        #expect(credential.native)
        #expect(credential.readsLinkedFiles)
        #expect(credential.environmentId == Native.environment)
        #expect(credential.origin == origin)
    }

    @Test func aGrantWiderThanAskedIsRefused() async throws {
        let (_, session, origin) = Native.setup { call, _ in
            switch call.path {
            case "/oauth/token": Native.token("orchestration:read orchestration:operate filesystem:read terminal:operate")
            case "/api/auth/session": Native.session(T3DeviceScope.native + ["terminal:operate"])
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        await #expect(throws: T3DeviceError.tooBroad(["orchestration:read", "orchestration:operate", "filesystem:read", "terminal:operate"])) {
            try await T3DeviceClient.pair(target, profile: .native, session: session)
        }
    }

    @Test func aHostThatWithholdsFileReadStillPairsWithoutLinkedFiles() async throws {
        let (_, session, origin) = Native.setup { call, _ in
            switch call.path {
            case "/oauth/token": Native.token("orchestration:read orchestration:operate")
            case "/api/auth/session": Native.session(["orchestration:read", "orchestration:operate"])
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        let credential = try await T3DeviceClient.pair(target, profile: .native, session: session)
        #expect(credential.native)
        #expect(!credential.readsLinkedFiles)
    }

    @Test func aSessionWiderThanItsTokenIsRefused() async throws {
        let (_, session, origin) = Native.setup { call, _ in
            switch call.path {
            case "/oauth/token": Native.token("orchestration:read orchestration:operate")
            case "/api/auth/session": Native.session(T3DeviceScope.native + ["terminal:operate"])
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        await #expect(throws: T3DeviceError.tooBroad(T3DeviceScope.native + ["terminal:operate"])) {
            try await T3DeviceClient.pair(target, profile: .native, session: session)
        }
    }

    @Test func aReadOnlyLinkCannotSignInHalfWorking() async throws {
        let (_, session, origin) = Native.setup { call, _ in
            switch call.path {
            case "/oauth/token": Native.token("orchestration:read")
            case "/api/auth/session": Native.session(["orchestration:read"])
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        await #expect(throws: T3DeviceError.sendNotAllowed) { try await T3DeviceClient.pair(target, profile: .native, session: session) }
    }

    @Test func hostedAndPlainHttpLinksAreRefusedBeforeAnyRequest() async throws {
        let (script, session, origin) = Native.setup { _, _ in nil }
        await #expect(throws: T3DeviceError.notDirect) {
            try await T3DeviceClient.pair(T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: true), profile: .native, session: session)
        }
        await #expect(throws: T3DeviceError.notDirect) {
            try await T3DeviceClient.pair(T3PairingTarget(origin: URL(string: "http://localhost:3773")!, code: "PAIRCODE2345", hosted: false),
                                          profile: .native, session: session)
        }
        #expect(script.calls.isEmpty)
    }

    @Test func aHostThatChangesDuringPairingIsRefused() async throws {
        let (_, session, origin) = Native.setup { call, index in
            switch call.path {
            case "/.well-known/t3/environment": Native.descriptor(index == 0 ? "env-1" : "env-2")
            case "/oauth/token": Native.token("orchestration:read orchestration:operate")
            case "/api/auth/session": Native.session(T3DeviceScope.native)
            default: nil
            }
        }
        let target = T3PairingTarget(origin: origin, code: "PAIRCODE2345", hosted: false)
        await #expect(throws: T3DeviceError.wrongHost) { try await T3DeviceClient.pair(target, profile: .native, session: session) }
    }

    @Test func imagePairingStillAsksForReadOnly() {
        #expect(T3PairingProfile.images(linkedFiles: false).requested == ["orchestration:read"])
        #expect(throws: T3DeviceError.tooBroad(T3DeviceScope.native)) { try T3PairingProfile.images(linkedFiles: false).check(T3DeviceScope.native) }
        #expect(!Native.credential(URL(string: "https://a.example.com")!, permissions: ["orchestration:read"]).native)
    }
}

@Suite struct NativeSend {
    @Test func theDispatchCommandHasTheV0116Shape() {
        let id = T3NativeClient.commandId(threadId: "t1", attachmentId: "att-1")
        #expect(id == T3NativeClient.commandId(threadId: "t1", attachmentId: "att-1"))
        #expect(id != T3NativeClient.commandId(threadId: "t2", attachmentId: "att-1"))
        #expect(UUID(uuidString: id) != nil)
        let command = T3NativeClient.dispatchCommand(id: id, threadId: "t1", message: "Redline review n1", attachmentId: "att-1", image: Fixture.image)
        #expect(command == .object([
            "type": .string("message.dispatch"), "commandId": .string(id), "threadId": .string("t1"), "messageId": .string(id),
            "text": .string("Redline review n1"),
            "attachments": .array([.object(["type": .string("image"), "id": .string("att-1"), "name": .string("review.png"),
                                            "mimeType": .string("image/png"), "sizeBytes": .number(Double(Fixture.png.count))])]),
            "dispatchMode": .object(["type": .string("queue_after_active")]),
            "createdBy": .string("user"), "creationSource": .string("mobile"),
        ]))
    }

    @Test func uploadAddressesStayOnTheHostAndTheUploadRoute() {
        let origin = URL(string: "https://t3.example.com")!
        #expect(T3NativeClient.uploadURL("/api/attachments/upload/abc.def-1_2", origin: origin)?.absoluteString
                == "https://t3.example.com/api/attachments/upload/abc.def-1_2")
        for bad in ["/api/assets/x", "//evil.example.com/api/attachments/upload/x", "https://evil.example.com/api/attachments/upload/x",
                    "/api/attachments/upload/..", "/api/attachments/upload/a/b", "/api/attachments/upload/x?y=1", "/api/attachments/upload/"] {
            #expect(T3NativeClient.uploadURL(bad, origin: origin) == nil, "\(bad)")
        }
    }

    @Test func aReviewUploadsSendsAndReadsTheReplyOfItsRun() async throws {
        let nonce = "n-native"
        let dispatched = Box()
        let rpc = FakeRpc { tag, payload in
            switch tag {
            case T3NativeClient.upload:
                return Native.success(.object(["attachmentId": .string("att-1"), "relativeUrl": .string("/api/attachments/upload/tok.sig"),
                                               "expiresAt": .number(0)]))
            case T3NativeClient.dispatch:
                dispatched.value = payload["messageId"]?.string
                return Native.success(.object(["sequence": .number(7)]))
            default: return nil
            }
        }
        let (script, session, origin) = Native.setup { call, _ in
            guard call.path == "/api/orchestration/threads/t1/bounded" else { return nil }
            guard let id = dispatched.value else { return Native.bounded("t1", items: [], runs: []) }
            return Native.bounded("t1", items: [
                Native.item(1, "user_message", "Redline review \(nonce)", run: "run-9", message: id),
                Native.item(2, "assistant_message", "Moved it.", run: "run-9"),
                Native.item(3, "assistant_message", "Other run.", run: "run-1"),
            ], runs: [("run-9", id, "completed")])
        }
        let api = T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in })
        let trip = try await T3Reviewer(api: api).send(Fixture.draft(nonce), threadId: "t1")
        #expect(trip.sent.runId == "run-9")
        #expect(trip.status == "completed")
        #expect(trip.reply == "Moved it.")
        #expect(rpc.tags(T3NativeClient.upload) == [.object(["type": .string("image"), "name": .string("review.png"),
                                                              "mimeType": .string("image/png"), "sizeBytes": .number(Double(Fixture.png.count))])])
        #expect(rpc.tags(T3NativeClient.dispatch).count == 1)
        let upload = try #require(script.paths("/api/attachments/upload/tok.sig").first)
        #expect(upload.body == Fixture.png)
        #expect(upload.contentType == "image/png")
    }

    @Test func aLostDispatchAnswerIsResolvedFromTheThreadWithoutASecondSend() async throws {
        let nonce = "n-lost"
        let rpc = FakeRpc { tag, _ in
            switch tag {
            case T3NativeClient.dispatch: throw T3DeviceError.transport("The T3 Code socket closed.")
            default: return Native.success(.object(["attachmentId": .string("att-1"), "relativeUrl": .string("/api/attachments/upload/t"),
                                                    "expiresAt": .number(0)]))
            }
        }
        let (_, session, origin) = Native.setup { call, _ in
            guard call.path == "/api/orchestration/threads/t1/bounded" else { return nil }
            return Native.bounded("t1", items: [Native.item(4, "user_message", "Redline review \(nonce)\n\nImage.", run: "run-3")],
                                  runs: [("run-3", "m4", "running")])
        }
        let reviewer = T3Reviewer(api: T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in }))
        let prepared = try await reviewer.prepare(Fixture.draft(nonce), threadId: "t1")
        let sent = try await reviewer.deliver(prepared, draft: Fixture.draft(nonce), threadId: "t1")
        #expect(sent.runId == "run-3")
        #expect(rpc.tags(T3NativeClient.dispatch).count == 1)
    }

    @Test func aLostDispatchThatTheThreadDoesNotShowIsUncertain() async throws {
        let rpc = FakeRpc { tag, _ in
            if tag == T3NativeClient.dispatch { return nil }
            return Native.success(.object(["attachmentId": .string("att-1"), "relativeUrl": .string("/api/attachments/upload/t"), "expiresAt": .number(0)]))
        }
        let (_, session, origin) = Native.setup { call, _ in
            call.path == "/api/orchestration/threads/t1/bounded" ? Native.bounded("t1", items: [], runs: []) : nil
        }
        let reviewer = T3Reviewer(api: T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in }))
        let prepared = try await reviewer.prepare(Fixture.draft("n-gone"), threadId: "t1")
        await #expect(throws: T3ReviewError.uncertainSend(nonce: "n-gone")) {
            try await reviewer.deliver(prepared, draft: Fixture.draft("n-gone"), threadId: "t1")
        }
        #expect(rpc.tags(T3NativeClient.dispatch).count == 1)
    }

    @Test func aRefusedPermissionIsDefiniteAndNeverRetried() async throws {
        let rpc = FakeRpc { tag, _ in
            if tag == T3NativeClient.dispatch {
                return Native.failure(.object(["_tag": .string("EnvironmentAuthorizationError"), "requiredPermission": .string("orchestration:operate")]))
            }
            return Native.success(.object(["attachmentId": .string("att-1"), "relativeUrl": .string("/api/attachments/upload/t"), "expiresAt": .number(0)]))
        }
        let (script, session, origin) = Native.setup { _, _ in nil }
        let reviewer = T3Reviewer(api: T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in }))
        let prepared = try await reviewer.prepare(Fixture.draft("n-deny"), threadId: "t1")
        do {
            _ = try await reviewer.deliver(prepared, draft: Fixture.draft("n-deny"), threadId: "t1")
            Issue.record("send should fail")
        } catch {
            #expect(T3Reviewer.definite(error))
        }
        #expect(script.paths("/api/orchestration/threads/t1/bounded").isEmpty)
    }

    @Test func aDifferentHostStopsTheSendBeforeDispatch() async throws {
        let rpc = FakeRpc { _, _ in Issue.record("no RPC on the wrong host"); return nil }
        let (_, session, origin) = Native.setup { call, _ in
            call.path == "/.well-known/t3/environment" ? Native.descriptor("env-other") : nil
        }
        let api = T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in })
        await #expect(throws: T3Error.unauthorized(resourceMetadata: nil)) { try await api.upload(Fixture.image) }
        await #expect(throws: T3Error.unauthorized(resourceMetadata: nil)) {
            try await api.send(threadId: "t1", message: "m", attachmentId: "att-1", image: Fixture.image)
        }
        #expect(rpc.calls.isEmpty)
    }

    @Test func aRevokedPairingSignsOut() async throws {
        let (_, session, origin) = Native.setup { call, _ in
            call.path == "/api/orchestration/shell" ? .json(401, .object(["credentialFailureReason": .string("session_revoked")])) : nil
        }
        let api = T3NativeClient(credential: Native.credential(origin), session: session, rpc: FakeRpc { _, _ in nil })
        await #expect(throws: T3Error.unauthorized(resourceMetadata: nil)) { try await api.projects() }
    }

    @Test func aSendFindsItsRunFromItsOwnMessageRow() async throws {
        let id = T3NativeClient.commandId(threadId: "t1", attachmentId: "att-1")
        let rpc = FakeRpc { _, _ in Native.success(.object(["sequence": .number(1)])) }
        let (_, session, origin) = Native.setup { call, _ in
            guard call.path == "/api/orchestration/threads/t1/bounded" else { return nil }
            return Native.bounded("t1", items: [Native.item(5, "user_message", "Redline review n", run: "run-5", message: id)], runs: [])
        }
        let api = T3NativeClient(credential: Native.credential(origin), session: session, rpc: rpc, pause: { _ in })
        let sent = try await api.send(threadId: "t1", message: "Redline review n", attachmentId: "att-1", image: Fixture.image)
        #expect(sent.runId == "run-5")
        #expect(sent.messageId == id)
    }

    @Test func aWaitStopsWhenTheRunNeedsAnAnswer() async throws {
        let (_, session, origin) = Native.setup { call, index in
            guard call.path == "/api/orchestration/threads/t1/bounded" else { return nil }
            return Native.bounded("t1", items: [], runs: [("run-1", "m1", index < 2 ? "running" : "waiting")])
        }
        let api = T3NativeClient(credential: Native.credential(origin), session: session, rpc: FakeRpc { _, _ in nil }, pause: { _ in })
        let wait = try await api.wait(threadId: "t1", runId: "run-1")
        #expect(wait.status == "waiting")
        #expect(!wait.timedOut)
    }
}

@Suite struct NativeReading {
    @Test func theShellListsLiveThreadsAndMarksSettledOnes() throws {
        let shell = T3Json.object([
            "projects": .array([.object(["id": .string("p1"), "title": .string("Redline")])]),
            "threads": .array([
                .object(["id": .string("a"), "projectId": .string("p1"), "title": .string("A"), "updatedAt": .string("2026-12-02"),
                         "pendingRuntimeRequest": .object(["id": .string("r")])]),
                .object(["id": .string("b"), "projectId": .string("p1"), "title": .string("B"), "updatedAt": .string("2026-12-03"),
                         "settledAt": .string("2026-12-03")]),
                .object(["id": .string("c"), "projectId": .string("p1"), "title": .string("C"), "archivedAt": .string("2026-12-01")]),
            ]),
        ])
        #expect(try T3NativeClient.projects(fromShell: shell) == [T3Project(id: "p1", title: "Redline")])
        let threads = try T3NativeClient.threads(fromShell: shell)
        #expect(threads.map(\.threadId) == ["b", "a"])
        #expect(threads.map(\.settled) == [true, false])
        #expect(threads[1].blocked)
    }

    @Test func omittedTextComesFromTheMessages() throws {
        let json = T3Json.object(["projection": .object([
            "thread": .object(["id": .string("t1")]),
            "visibleTurnItems": .array([.object(["position": .number(1), "item": .object([
                "type": .string("assistant_message"), "id": .string("i1"), "runId": .string("r1"), "messageId": .string("m1"),
                "text": .string(""), "textOmitted": .bool(true), "streaming": .bool(false),
            ])])]),
            "messages": .array([.object(["id": .string("m1"), "text": .string("Full reply")])]),
        ])])
        let snapshot = try T3NativeClient.snapshot(json, threadId: "t1")
        #expect(snapshot.items.map(\.text) == ["Full reply"])
        #expect(throws: T3DeviceError.self) { try T3NativeClient.snapshot(json, threadId: "other") }
    }

    @Test func rpcFailuresKeepTheirPermission() {
        #expect(T3RpcOutcome.parse(Native.success(.number(1))) == .success(.number(1)))
        #expect(T3RpcOutcome.parse(Native.failure(.object(["requiredPermission": .string("orchestration:operate")]))) == .forbidden("orchestration:operate"))
        #expect(T3RpcOutcome.parse(Native.failure(.object(["_tag": .string("OrchestrationDispatchCommandError"), "message": .string("busy")])))
                == .failed(tag: "OrchestrationDispatchCommandError", message: "busy"))
        if case .failed = T3RpcOutcome.parse(nil) {} else { Issue.record("no exit must not count as success") }
    }
}
