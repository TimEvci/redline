import Foundation
import Testing
@testable import RedlineT3

private let send = "t3_thread_send_attachments"
private let read = "t3_thread_read"
private let wait = "t3_thread_wait"
private let prepareUpload = "t3_attachment_prepare_upload"

private func attachment(_ id: String, _ type: String, run: String?, at position: Int, name: String? = nil) -> T3Json {
    var item: [String: T3Json] = ["type": .string(type), "id": .string("m-\(id)"), "attachments": .array([
        .object(["type": .string("image"), "id": .string(id), "name": .string(name ?? "\(id).png"), "mimeType": .string("image/png"),
                 "sizeBytes": .number(10)]),
    ])]
    if let run { item["runId"] = .string(run) }
    return .object(["position": .number(Double(position)), "item": .object(item)])
}

private func transcript(_ rows: [T3Json], thread: String = "t1") throws -> T3ThreadContent {
    try T3ThreadContent.extract(.object(["threadId": .string(thread), "items": .array(rows)]), threadId: thread)
}

private let sent = T3Sent(threadId: "t1", messageId: "msg-1", runId: "run-2", status: "running")
private let done = T3SendPhase.replied(sent, T3Outcome(status: "completed", reply: "Here is the new layout."))

@MainActor
private final class Reads {
    var answers: [() throws -> T3ThreadContent]
    var count = 0
    init(_ answers: [() throws -> T3ThreadContent]) { self.answers = answers }

    var reader: T3RevisionWatch.Reader {
        { [self] _ in
            let index = min(count, answers.count - 1)
            count += 1
            return try answers[index]()
        }
    }
}

@MainActor
private func settle(_ watch: T3RevisionWatch) async {
    for _ in 0..<400 where watch.looking { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
private func watch(delays: [Duration] = [.zero]) -> T3RevisionWatch {
    let w = T3RevisionWatch(threadId: "t1")
    w.delays = delays
    w.own = T3RevisionMatch.ownItems(attachmentId: "own")
    return w
}

@Suite struct RevisionMatch {
    @Test func onlyAnAgentImageFromTheReviewRunMatches() throws {
        let content = try transcript([
            attachment("old", "assistant_message", run: "run-1", at: 1),
            attachment("own", "user_message", run: "run-2", at: 2, name: "redline-review.png"),
            attachment("new", "assistant_message", run: "run-2", at: 3),
            attachment("later", "assistant_message", run: "run-3", at: 4),
            attachment("loose", "assistant_message", run: nil, at: 5),
        ])
        let item = T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: ["att:own"])
        #expect(item?.id == "att:new")
    }

    @Test func theOwnUploadNeverMatchesEvenWhenTheAgentRunOwnsIt() throws {
        let content = try transcript([attachment("own", "assistant_message", run: "run-2", at: 2)])
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: ["att:own"]) == nil)
    }

    @Test func anImageSeenBeforeTheSendNeverMatches() throws {
        let content = try transcript([attachment("seen", "assistant_message", run: "run-2", at: 3)])
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: ["att:seen"], own: []) == nil)
    }

    @Test func noRunIdMeansNoGuess() throws {
        let content = try transcript([attachment("new", "assistant_message", run: nil, at: 3)])
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "", baseline: [], own: []) == nil)
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: []) == nil)
    }

    @Test func anotherThreadNeverMatches() throws {
        let content = try transcript([attachment("new", "assistant_message", run: "run-2", at: 3)], thread: "t2")
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: []) == nil)
    }

    @Test func theNewestOfSeveralRunImagesWins() throws {
        let content = try transcript([
            attachment("first", "assistant_message", run: "run-2", at: 3),
            attachment("second", "assistant_message", run: "run-2", at: 7),
        ])
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: [])?.id == "att:second")
    }

    @Test func aToolImageKeepsItsRunAndAHumanLabel() {
        let json = T3Json.object(["threadId": .string("t1"), "items": .array([
            .object(["position": .number(4), "item": .object(["type": .string("dynamic_tool"), "id": .string("i1"), "runId": .string("run-2"),
                                                               "toolName": .string("mcp__t3-code__preview_screenshot")])]),
        ])])
        let tools = T3ThreadContent.toolItems(json, threadId: "t1")
        #expect(tools.map(\.runId) == ["run-2"])
        let detail = T3Json.object(["item": .object(["type": .string("dynamic_tool"), "id": .string("i1"), "output": .array([
            .object(["type": .string("image"), "mimeType": .string("image/png")]),
        ])])])
        let images = T3ThreadContent.toolImages(detail: detail, tool: tools[0])
        #expect(images.map(\.runId) == ["run-2"])
        #expect(images.map(\.label) == ["Screenshot"])
        let content = T3ThreadContent(threadId: "t1", title: "", updatedAt: "", items: [], skipped: 0).merged(toolImages: images)
        #expect(T3RevisionMatch.pick(content, threadId: "t1", runId: "run-2", baseline: [], own: [])?.isToolImage == true)
    }

    @Test func slimRowsFromLongThreadsKeepTheRun() {
        let row = attachment("new", "assistant_message", run: "run-2", at: 900)
        #expect(T3ThreadContent.slim(row)?["item"]?["runId"]?.string == "run-2")
        let tool = T3Json.object(["position": .number(3), "item": .object([
            "type": .string("dynamic_tool"), "id": .string("i1"), "runId": .string("run-2"), "output": .string("big"),
        ])])
        #expect(T3ThreadContent.slim(tool)?["item"]?["runId"]?.string == "run-2")
    }

    @Test func labelsHideToolNamesAndUploadNames() throws {
        #expect(T3AssetLabel.tool("device_screenshot", index: 0) == "Screenshot")
        #expect(T3AssetLabel.tool("html_render", index: 1) == "Rendered view 2")
        #expect(T3AssetLabel.tool("mcp__x__do_thing", index: 0) == "Agent image")
        #expect(T3AssetLabel.attachment("redline-review.png", fromAgent: false) == "Your review")
        #expect(T3AssetLabel.attachment("hero_mockup-v2.png", fromAgent: true) == "Hero mockup v2")
        #expect(T3AssetLabel.attachment("IMG_20261213_101112.jpg", fromAgent: false) == "Your image")
        #expect(T3AssetLabel.attachment("3f9c0a7e-1b2d-4c5e-9f00-aa11bb22cc33.png", fromAgent: true) == "Agent image")
    }

    @Test func theMessageNamesTheMarkedImageAndAsksForAnImageReply() {
        var draft = Fixture.draft("nonce-src")
        draft.source = "Screenshot"
        let message = T3ReviewMessage.compose(draft, mapping: .imageOnly(reason: "No element map came with this image.")) ?? ""
        #expect(message.contains("It marks up \"Screenshot\" from this thread."))
        #expect(message.contains("show it in your reply as an image"))
        #expect(!T3ReviewMessage.compose(Fixture.draft("nonce-plain"), mapping: .imageOnly(reason: "x"))!.contains("marks up"))
    }
}

@MainActor
@Suite struct RevisionWatch {
    @Test func aCompletedRunShowsItsRevision() async throws {
        let w = watch()
        let reads = Reads([{ try transcript([attachment("own", "user_message", run: "run-2", at: 2),
                                             attachment("new", "assistant_message", run: "run-2", at: 3)]) }])
        w.observe(.waiting(sent), reader: reads.reader)
        #expect(w.phase == .waiting && reads.count == 0)
        w.observe(done, reader: reads.reader)
        await settle(w)
        #expect(w.revision?.id == "att:new")
        #expect(reads.count == 1)
    }

    @Test func aLaggingTranscriptIsReadAgainUntilTheImageShows() async throws {
        let w = watch(delays: [.zero, .milliseconds(5), .milliseconds(5)])
        let reads = Reads([
            { try transcript([]) },
            { try transcript([attachment("new", "assistant_message", run: "run-2", at: 3)]) },
        ])
        w.observe(done, reader: reads.reader)
        await settle(w)
        #expect(w.revision?.id == "att:new")
        #expect(reads.count == 2)
    }

    @Test func aTextOnlyReplyEndsAfterTheBoundedReads() async throws {
        let w = watch(delays: [.zero, .milliseconds(1), .milliseconds(1)])
        let reads = Reads([{ try transcript([attachment("other", "assistant_message", run: "run-1", at: 1)]) }])
        w.observe(done, reader: reads.reader)
        await settle(w)
        #expect(w.phase == .textOnly)
        #expect(reads.count == 3)
    }

    @Test func theSameReplySeenTwiceReadsOnce() async throws {
        let w = watch()
        let reads = Reads([{ try transcript([attachment("new", "assistant_message", run: "run-2", at: 3)]) }])
        w.observe(done, reader: reads.reader)
        w.observe(done, reader: reads.reader)
        await settle(w)
        w.observe(done, reader: reads.reader)
        w.observe(.waiting(sent), reader: reads.reader)
        #expect(reads.count == 1)
        #expect(w.revision?.id == "att:new")
    }

    @Test func aRunThatDidNotCompleteNeverReads() async {
        let w = watch()
        let reads = Reads([{ try transcript([]) }])
        w.observe(.replied(sent, T3Outcome(status: "running", reply: nil)), reader: reads.reader)
        #expect(w.phase == .waiting)
        w.observe(.replied(sent, T3Outcome(status: "failed", reply: nil)), reader: reads.reader)
        #expect(w.phase == .ended("failed"))
        #expect(reads.count == 0)
    }

    @Test func aSendWithoutARunIsNotMatched() async {
        let w = watch()
        let reads = Reads([{ try transcript([]) }])
        let found = T3Sent(threadId: "t1", messageId: "msg-1", runId: "", status: "unknown")
        w.observe(.replied(found, T3Outcome(status: "unknown", reply: nil)), reader: reads.reader)
        #expect(w.phase == .unmatched)
        #expect(reads.count == 0)
    }

    @Test func aReplyForAnotherThreadIsIgnored() async {
        let w = watch()
        let reads = Reads([{ try transcript([]) }])
        let other = T3Sent(threadId: "t2", messageId: "msg-1", runId: "run-2", status: "running")
        w.observe(.replied(other, T3Outcome(status: "completed", reply: nil)), reader: reads.reader)
        #expect(w.phase == .idle && reads.count == 0)
    }

    @Test func withoutPairingItAsksToPair() async {
        let w = watch()
        w.observe(done, reader: nil)
        #expect(w.phase == .unavailable(T3ContentProblem(message: "Pair this iPad to see the new image here.", fix: .pair)))
    }

    @Test func aLostConnectionCanBeRefreshedWithoutAnotherRun() async throws {
        let w = watch()
        let reads = Reads([
            { throw T3DeviceError.transport("Redline could not reach T3 Code.") },
            { try transcript([attachment("new", "assistant_message", run: "run-2", at: 3)]) },
        ])
        w.observe(done, reader: reads.reader)
        await settle(w)
        #expect(w.phase == .unavailable(T3ContentProblem(.transport("Redline could not reach T3 Code."))))
        w.refresh(reader: reads.reader)
        await settle(w)
        #expect(w.revision?.id == "att:new")
        #expect(reads.count == 2)
    }

    @Test func aReadStoppedByARepairNeverLeavesTheCheckStuck() async throws {
        let w = watch()
        let reads = Reads([
            { throw CancellationError() },
            { try transcript([attachment("new", "assistant_message", run: "run-2", at: 3)]) },
        ])
        w.observe(done, reader: reads.reader)
        await settle(w)
        #expect(w.phase == .unavailable(T3ContentProblem(message: "The image check stopped. Check again.", fix: .retry)))
        w.refresh(reader: reads.reader)
        await settle(w)
        #expect(w.revision?.id == "att:new")
    }

    @Test func countsSeparateOtherRunsAndOldImages() throws {
        let content = try transcript([
            attachment("old", "assistant_message", run: "run-2", at: 1),
            attachment("new", "assistant_message", run: "run-2", at: 3),
            attachment("other", "assistant_message", run: "run-1", at: 4),
            attachment("own", "user_message", run: "run-2", at: 2),
        ])
        let n = T3RevisionMatch.counts(content, runId: "run-2", baseline: ["att:old"])
        #expect(n.agent == 3 && n.run == 2 && n.new == 1)
    }

    @Test func aStaleReadForAnEarlierRunIsDropped() async throws {
        let w = watch(delays: [.milliseconds(30)])
        let reads = Reads([{ try transcript([
            attachment("a", "assistant_message", run: "run-2", at: 3),
            attachment("b", "assistant_message", run: "run-9", at: 4),
        ]) }])
        w.observe(done, reader: reads.reader)
        let next = T3Sent(threadId: "t1", messageId: "msg-2", runId: "run-9", status: "running")
        w.delays = [.zero]
        w.observe(.replied(next, T3Outcome(status: "completed", reply: nil)), reader: reads.reader)
        await settle(w)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(w.revision?.id == "att:b")
        #expect(reads.count == 1)
    }

    @Test func refreshReadsTheThreadAndNeverSendsAgain() async throws {
        let (script, api) = Script.api { call, _ in
            switch call.tool {
            case prepareUpload: .result(T3Reply.upload("own"))
            case send: .result(T3Reply.sent(run: "run-2"))
            case wait: .result(T3Reply.wait("completed", run: "run-2"))
            case read: .result(T3Reply.read([T3Reply.item(2, "user_message", "Redline review nonce-loop", run: "run-2"),
                                             T3Reply.item(3, "assistant_message", "Updated.", run: "run-2")]))
            default: nil
            }
        }
        let delivery = T3Delivery(nonce: "nonce-loop")
        delivery.send(Fixture.draft("nonce-loop"), threadId: "t1", reviewer: T3Reviewer(api: api))
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .replied(let s, let outcome) = delivery.phase else { Issue.record("expected replied, got \(delivery.phase)"); return }
        #expect(outcome.status == "completed" && s.runId == "run-2")
        #expect(delivery.attachmentId == "own")

        let w = T3RevisionWatch(threadId: "t1")
        w.delays = [.zero]
        w.own = T3RevisionMatch.ownItems(attachmentId: delivery.attachmentId)
        let reads = Reads([
            { try transcript([attachment("own", "user_message", run: "run-2", at: 2)]) },
            { try transcript([attachment("own", "user_message", run: "run-2", at: 2), attachment("new", "assistant_message", run: "run-2", at: 3)]) },
        ])
        w.observe(delivery.phase, reader: reads.reader)
        await settle(w)
        #expect(w.phase == .textOnly)
        w.refresh(reader: reads.reader)
        await settle(w)
        #expect(w.revision?.id == "att:new")
        #expect(script.tools(send).count == 1)
        #expect(script.uploads.count == 1)
        #expect(!delivery.canSend)
    }

    @Test func aWaitThatNeverEndsStopsAndChecksAgainWithoutResending() async {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case prepareUpload: .result(T3Reply.upload("own"))
            case send: .result(T3Reply.sent(run: "run-2"))
            case wait: .result(T3Reply.wait(index < 40 ? "running" : "completed", run: "run-2"))
            case read: .result(T3Reply.read([T3Reply.item(3, "assistant_message", "Updated.", run: "run-2")]))
            default: nil
            }
        }
        let reviewer = T3Reviewer(api: api)
        let delivery = T3Delivery(nonce: "nonce-slow")
        delivery.send(Fixture.draft("nonce-slow"), threadId: "t1", reviewer: reviewer)
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .stopped = delivery.phase else { Issue.record("expected stopped, got \(delivery.phase)"); return }
        let w = watch()
        let reads = Reads([{ try transcript([]) }])
        w.observe(delivery.phase, reader: reads.reader)
        #expect(reads.count == 0)
        delivery.checkAgain(reviewer: reviewer)
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .replied(_, let outcome) = delivery.phase else { Issue.record("expected replied, got \(delivery.phase)"); return }
        #expect(outcome.status == "completed")
        #expect(script.tools(send).count == 1)
    }
}
