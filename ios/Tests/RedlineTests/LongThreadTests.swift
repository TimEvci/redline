import Foundation
import Testing
@testable import RedlineT3

private func credential(_ endpoint: URL) -> T3DeviceCredential {
    var c = URLComponents()
    c.scheme = "https"
    c.host = endpoint.host
    return T3DeviceCredential(origin: c.url!, environmentId: "env-1", environmentLabel: "Studio", serverVersion: "0.1.16",
                              accessToken: "device-token", expiresAt: Date().addingTimeInterval(3600), permissions: ["orchestration:read"])
}

private func image(_ id: String, at position: Int) -> T3Json {
    .object(["position": .number(Double(position)), "sourceThreadId": .string("t1"), "sourceItemId": .string("u\(id)"),
             "item": .object(["type": .string("user_message"), "id": .string("u\(id)"), "attachments": .array([
                 .object(["type": .string("image"), "id": .string(id), "name": .string("\(id).png"), "mimeType": .string("image/png"),
                          "sizeBytes": .number(10)]),
             ])])])
}

private let tooLarge = Reply.json(400, .object(["reason": .string("thread_transcript_too_large")]))

private func bounded(_ rows: [T3Json], cursor: String?, thread: String = "t1") -> Reply {
    .json(200, .object([
        "snapshotSequence": .number(9),
        "projection": .object(["thread": .object(["id": .string(thread), "title": .string("Long")]), "updatedAt": .string("2026-12-13"),
                               "visibleTurnItems": .array(rows)]),
        "historyCursor": cursor.map(T3Json.string) ?? .null, "hasMoreHistory": .bool(cursor != nil),
    ]))
}

private func page(_ rows: [T3Json], next: String?) -> Reply {
    .json(200, .object(["snapshotSequence": .number(9), "items": .array(rows), "nextCursor": next.map(T3Json.string) ?? .null,
                        "hasMoreHistory": .bool(next != nil)]))
}

private func tool(_ id: String, at position: Int) -> T3Json {
    .object(["position": .number(Double(position)), "item": .object([
        "type": .string("dynamic_tool"), "id": .string(id), "threadId": .string("t1"), "toolName": .string("device_screenshot"),
        "output": .string(String(repeating: "x", count: 4096)),
    ])])
}

private func client(toolImages: T3DeviceClient.ToolImageReader? = nil,
                    _ answer: @escaping @Sendable (Call, Int) -> Reply?) -> (Script, T3DeviceClient) {
    let script = Script(answer)
    let (session, endpoint) = ScriptedProtocol.session(script)
    return (script, T3DeviceClient(credential: credential(endpoint), session: session, toolImages: toolImages))
}

private let historyPath = "/api/orchestration/threads/t1/history"

@Suite struct LongThread {
    @Test func aThreadOverTheTranscriptLimitLoadsItsNewestImagesFromBoundedPages() async throws {
        let (script, device) = client { call, index in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 900)], cursor: "c1")
            case "/api/orchestration/threads/t1/history":
                index == 0 ? page([image("mid", at: 500)], next: "c2") : page([image("old", at: 10)], next: nil)
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.threadId == "t1")
        #expect(content.items.map(\.id) == ["att:old", "att:mid", "att:new"])
        #expect(script.paths(historyPath).map(\.query) == ["cursor=c1", "cursor=c2"])
        #expect(content.title == "Long")
        #expect(!content.partial)
    }

    @Test func aSmallThreadStillReadsOnlyTheTranscript() async throws {
        let (script, device) = client { call, _ in
            call.path == "/api/orchestration/threads/t1/transcript"
                ? .json(200, .object(["threadId": .string("t1"), "items": .array([image("a", at: 1)])])) : nil
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:a"])
        #expect(!content.partial)
        #expect(script.calls.map(\.path) == ["/api/orchestration/threads/t1/transcript"])
    }

    @Test func aWindowForAnotherThreadIsRejected() async throws {
        let (_, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("x", at: 1)], cursor: nil, thread: "t2")
            default: nil
            }
        }
        await #expect(throws: T3DeviceError.malformed("a thread window for another thread")) { try await device.content(threadId: "t1") }
    }

    @Test func aWindowWithoutRowsIsAnErrorNotAnEmptyThread() async throws {
        let (_, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded":
                .json(200, .object(["projection": .object(["thread": .object(["id": .string("t1")])]), "hasMoreHistory": .bool(false)]))
            default: nil
            }
        }
        await #expect(throws: T3DeviceError.malformed("a thread window")) { try await device.content(threadId: "t1") }
    }

    @Test func pagingStopsAtThePageCapAndStaysPartialUntilLoadOlder() async throws {
        let (script, device) = client { call, index in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 10_000)], cursor: "c0")
            case historyPath: page([image("p\(index)", at: 9_000 - index)], next: index < 11 ? "c\(index + 1)" : nil)
            default: nil
            }
        }
        let first = try await device.content(threadId: "t1")
        #expect(script.paths(historyPath).count == T3ThreadContent.maxHistoryPages)
        #expect(first.olderCursor == "c\(T3ThreadContent.maxHistoryPages)")
        #expect(first.items.count == T3ThreadContent.maxHistoryPages + 1)
        #expect(first.items.last?.id == "att:new")
        let more = try await device.older(first)
        #expect(!more.partial)
        #expect(more.items.count == 13)
        #expect(more.items.first?.id == "att:p11")
        #expect(more.items.suffix(first.items.count) == first.items[...])
    }

    @Test func aFailedOlderPageKeepsWhatLoadedAndItsCursor() async throws {
        let (_, device) = client { call, index in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 900)], cursor: "c1")
            case historyPath: index == 0 ? page([image("mid", at: 500)], next: "c2") : .json(500, .object([:]))
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:mid", "att:new"])
        #expect(content.olderCursor == "c2")
    }

    @Test func aRepeatedCursorEndsPaging() async throws {
        let (script, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 900)], cursor: "c1")
            case historyPath: page([image("mid", at: 500)], next: "c1")
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(script.paths(historyPath).count == 1)
        #expect(content.partial)
        #expect(content.olderCursor == nil)
        #expect(content.olderUnreachable)
    }

    @Test func moreHistoryWithoutACursorStaysPartial() async throws {
        let (_, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded":
                .json(200, .object([
                    "projection": .object(["thread": .object(["id": .string("t1")]), "visibleTurnItems": .array([image("new", at: 9)])]),
                    "historyCursor": .null, "hasMoreHistory": .bool(true),
                ]))
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:new"])
        #expect(content.partial)
        #expect(content.olderCursor == nil)
    }

    @Test func aFailedFirstOlderPageKeepsTheWindow() async throws {
        let (_, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 900)], cursor: "c1")
            case historyPath: .json(503, .object([:]))
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:new"])
        #expect(content.olderCursor == "c1")
        #expect(content.historyPages == 0)
    }

    @Test func pagesWithoutImagesThenAFailureKeepTheWindowAndTheNextCursor() async throws {
        let empty = T3Json.object(["position": .number(3), "item": .object(["type": .string("assistant_message"), "text": .string("hi")])])
        let (_, device) = client { call, index in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([image("new", at: 900)], cursor: "c1")
            case historyPath: index < 2 ? page([empty], next: "c\(index + 2)") : .json(500, .object([:]))
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(content.items.map(\.id) == ["att:new"])
        #expect(content.olderCursor == "c3")
        #expect(content.historyPages == 2)
    }

    @Test func toolItemsPastTheProbeCapWaitForLoadOlder() async throws {
        let asked = Asked()
        let rows = (0..<45).map { tool("i\($0)", at: $0) }
        let (_, device) = client(toolImages: { tools in
            asked.add(tools.map(\.itemId))
            return []
        }) { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded(rows, cursor: nil)
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(asked.ids.count == T3ThreadContent.maxToolItems)
        #expect(asked.ids.first == "i5")
        #expect(content.uncheckedTools.map(\.itemId) == ["i0", "i1", "i2", "i3", "i4"])
        #expect(content.partial && content.canLoadOlder)
        #expect(content.olderCursor == nil)
        let more = try await device.older(content)
        #expect(asked.ids.suffix(5) == ["i0", "i1", "i2", "i3", "i4"])
        #expect(more.uncheckedTools.isEmpty)
        #expect(!more.partial)
    }

    @Test func cancellationStopsPaging() async throws {
        let gate = Gate()
        let (script, device) = client { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": return tooLarge
            case "/api/orchestration/threads/t1/bounded": return bounded([image("new", at: 900)], cursor: "c1")
            case historyPath:
                gate.cancel()
                return page([image("mid", at: 500)], next: "c2")
            default: return nil
            }
        }
        let task = Task { try await device.content(threadId: "t1") }
        gate.task = task
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(script.paths(historyPath).count == 1)
    }

    @Test func toolImagesFromOlderPagesUseTheTurnItemReader() async throws {
        let asked = Asked()
        let (_, device) = client(toolImages: { tools in
            asked.add(tools.map(\.itemId))
            return tools.map { T3ContentItem(id: "tool:t1:\($0.itemId):0", kind: .image, title: "shot", fromAgent: true, position: $0.position,
                                             source: .toolImage(threadId: $0.threadId, itemId: $0.itemId, index: 0)) }
        }) { call, _ in
            switch call.path {
            case "/api/orchestration/threads/t1/transcript": tooLarge
            case "/api/orchestration/threads/t1/bounded": bounded([tool("i2", at: 900)], cursor: "c1")
            case historyPath: page([tool("i1", at: 100)], next: nil)
            default: nil
            }
        }
        let content = try await device.content(threadId: "t1")
        #expect(asked.ids == ["i1", "i2"])
        #expect(content.items.map(\.source) == [.toolImage(threadId: "t1", itemId: "i1", index: 0), .toolImage(threadId: "t1", itemId: "i2", index: 0)])
    }

    @Test func slimRowsDropToolOutputAndTextOnlyMessages() {
        #expect(T3ThreadContent.slim(tool("i1", at: 3))?["item"]?["output"] == nil)
        #expect(T3ThreadContent.slim(.object(["item": .object(["type": .string("assistant_message"), "text": .string("hi")])])) == nil)
        #expect(T3ThreadContent.slim(image("a", at: 1)) != nil)
    }

    @Test func historyCursorsArePercentEncodedInTheQuery() {
        let url = T3ThreadPath.history(origin: URL(string: "https://t3.example.com")!, threadId: "t1", cursor: "a+b/c=")
        #expect(url?.absoluteString == "https://t3.example.com/api/orchestration/threads/t1/history?cursor=a%2Bb%2Fc%3D")
    }

    @Test func onlyAccessErrorsOfferPairing() {
        #expect(T3DeviceError.tooLarge.fix == .retry)
        #expect(T3DeviceError.http(500).fix == .retry)
        #expect(T3DeviceError.malformed("a thread window").fix == .retry)
        #expect(T3DeviceError.revoked.fix == .pair)
        #expect(T3DeviceError.insufficientScope("filesystem:read").fix == .pair)
        #expect(T3DeviceError.protocolIncompatible("0.1.0").fix == .none)
    }
}

private final class Gate: @unchecked Sendable {
    var task: Task<T3ThreadContent, Error>?
    func cancel() { task?.cancel() }
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    var ids: [String] { lock.withLock { list } }
    func add(_ ids: [String]) { lock.withLock { list += ids } }
}
