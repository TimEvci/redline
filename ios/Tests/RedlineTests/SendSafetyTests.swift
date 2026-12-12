import Foundation
import Testing
@testable import RedlineT3

private let send = "t3_thread_send_attachments"
private let read = "t3_thread_read"
private let wait = "t3_thread_wait"
private let prepareUpload = "t3_attachment_prepare_upload"

private func basics(_ call: Call, _ index: Int) -> Reply? {
    switch call.tool {
    case prepareUpload: .result(T3Reply.upload())
    case wait: .result(T3Reply.wait("completed"))
    default: nil
    }
}

private func userMessage(_ nonce: String) -> T3Json { T3Reply.item(2, "user_message", "Redline review \(nonce)\n\nThe attached image is the marked-up review.") }
private func agentReply(_ nonce: String) -> T3Json { T3Reply.item(3, "assistant_message", "Done with Redline review \(nonce).") }

@Suite struct ApiErrors {
    @Test func aSignInChallengeSurfacesItsMetadataUrl() async throws {
        let metadata = "https://host.example.com/.well-known/oauth-protected-resource/mcp"
        let (_, api) = Script.api({ call, _ in
            call.method == "initialize" ? .status(401, ["WWW-Authenticate": "Bearer resource_metadata=\"\(metadata)\""]) : nil
        }, token: nil)
        await #expect(throws: T3Error.unauthorized(resourceMetadata: URL(string: metadata))) { try await api.projects() }
    }

    @Test func aToolFailureSurfacesItsMessageInsteadOfAnEmptyResult() async throws {
        let (_, api) = Script.api { call, _ in call.tool == "t3_thread_list" ? .toolError("Pass projectId or allProjects outside a thread.") : nil }
        await #expect(throws: T3Error.tool(code: "error", message: "Pass projectId or allProjects outside a thread.")) {
            try await api.threads(projectId: "p1")
        }
    }

    @Test func projectsArePagedAndThreadsReadFromAnEventStream() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case "t3_project_list":
                return .result(.object([
                    "projects": .array([.object(["id": .string("p\(index)"), "title": .string("Project \(index)")])]),
                    "nextCursor": index == 0 ? .number(1) : .null,
                ]))
            case "t3_thread_list":
                return .sse(.object(["threads": .array([.object([
                    "threadId": .string("t1"), "projectId": .string("p0"), "title": .string("Current"), "status": .string("idle"),
                    "model": .string("m"), "link": .null, "waitingForInput": .bool(true),
                ])])]))
            default: return nil
            }
        }
        #expect(try await api.projects().map(\.title) == ["Project 0", "Project 1"])
        #expect(script.tools("t3_project_list").map { $0.arguments["cursor"] } == [nil, .number(1)])
        let threads = try await api.threads(projectId: "p0")
        #expect(threads.map(\.title) == ["Current"])
        #expect(threads.first?.blocked == true)
    }

    @Test func aLostSessionOnAReadStartsANewSessionAndAsksOnceMore() async throws {
        let (script, api) = Script.api { call, index in
            call.tool == "t3_thread_list" ? (index == 0 ? .status(404, [:]) : .result(.object(["threads": .array([])]))) : nil
        }
        #expect(try await api.threads(projectId: "p1").isEmpty)
        #expect(script.tools("t3_thread_list").count == 2)
        #expect(script.initializations == 2)
    }
}

@Suite struct Reviewer {
    @Test func aMappedReviewUploadsTheImageSendsOnceAndReadsTheReply() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case read:
                let before = T3Reply.item(1, "assistant_message", "Here is the page.\n\n\(Fixture.fenced(Fixture.v12))", run: "run-0")
                let after = T3Reply.item(3, "assistant_message", "Moved it.\n\n\(Fixture.fenced(Fixture.v13Moved))")
                return .result(T3Reply.read(index == 0 ? [before] : [before, userMessage("nonce-mapped"), after]))
            case send: return .result(T3Reply.sent())
            default: return basics(call, index)
            }
        }
        let trip = try await T3Reviewer(api: api).send(Fixture.mapped("nonce-mapped"), threadId: "t1")
        #expect(trip.mapping == .mapped(Fixture.v12))
        #expect(trip.status == "completed")
        #expect(trip.reply?.contains("Moved it.") == true)
        #expect(trip.revision == Fixture.v13Moved)

        let sends = script.tools(send)
        #expect(sends.count == 1)
        let message = sends.first?.arguments["message"]?.string ?? ""
        #expect(message.contains(#"- mark m1: "Trail map" id=map selector=[data-section="map"]"#))
        #expect(message.contains(#"Request: Move "Trail map" above "Trail notes"."#))
        guard case .array(let attachments)? = sends.first?.arguments["attachments"] else { Issue.record("no attachments"); return }
        #expect(attachments == [.object([
            "type": .string("image"), "id": .string("att-1"), "name": .string("review.png"), "mimeType": .string("image/png"),
            "sizeBytes": .number(Double(Fixture.png.count)),
        ])])
        #expect(script.tools(prepareUpload).first?.arguments["upload"]?["sizeBytes"] == .number(Double(Fixture.png.count)))
        let upload = try #require(script.uploads.first)
        #expect(script.uploads.count == 1)
        #expect(upload.path == "/uploads/att-1")
        #expect(upload.contentType == "image/png")
        #expect(upload.contentLength == String(Fixture.png.count))
        #expect(upload.body == Fixture.png)
    }

    @Test func aStaleMappingUploadsAndSendsNothing() async throws {
        let (script, api) = Script.api { call, index in
            call.tool == read ? .result(T3Reply.read([
                T3Reply.item(1, "assistant_message", Fixture.fenced(Fixture.v12), run: "run-0"),
                T3Reply.item(2, "assistant_message", "Updated.\n\n\(Fixture.fenced(Fixture.v13Split))", run: "run-0"),
            ])) : basics(call, index)
        }
        await #expect(throws: T3ReviewError.staleMapping(kept: ["m1"], replace: ["m2"])) {
            try await T3Reviewer(api: api).send(Fixture.mapped("nonce-stale"), threadId: "t1")
        }
        #expect(script.tools(prepareUpload).isEmpty && script.tools(send).isEmpty && script.uploads.isEmpty)
    }

    @Test func aMappedDraftNeverDropsToImageOnlyOnItsOwn() async throws {
        let resized = Fixture.capture("12", width: 1200, height: 800, scale: 2, Fixture.v12.elements)
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case read: return .result(T3Reply.read([T3Reply.item(1, "assistant_message", Fixture.fenced(resized), run: "run-0")]))
            case send: return .result(T3Reply.sent())
            default: return basics(call, index)
            }
        }
        let reviewer = T3Reviewer(api: api)
        await #expect(throws: T3ReviewError.mappingUnavailable(reason: "The element map does not match the image size.")) {
            try await reviewer.send(Fixture.draft("nonce-size", capture: resized, targets: [Fixture.mapTarget]), threadId: "t1")
        }
        #expect(script.tools(send).isEmpty)
        let chosen = try await reviewer.send(Fixture.draft("nonce-chosen", capture: resized, targets: [Fixture.mapTarget]).imageOnly(), threadId: "t1")
        #expect(chosen.mapping == .imageOnly(reason: "No element map came with this image."))
        let message = script.tools(send).first?.arguments["message"]?.string ?? ""
        #expect(message.contains("Image only.") && !message.contains("selector="))
    }

    @Test func aLostSendReplyIsResolvedFromThreadHistoryWithoutASecondSend() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return .dropped
            case read: return .result(T3Reply.read([userMessage("nonce-lost"), agentReply("nonce-lost")]))
            default: return basics(call, index)
            }
        }
        let trip = try await T3Reviewer(api: api).send(Fixture.draft("nonce-lost"), threadId: "t1")
        #expect(trip.sent.status == "unknown")
        #expect(trip.sent.messageId == "msg-2")
        #expect(trip.reply == "Done with Redline review nonce-lost.")
        #expect(script.tools(send).count == 1)
    }

    @Test func aLostSessionBeforeTheSendIsRetriedOnceAfterTheThreadShowsNoSend() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return index == 0 ? .status(404, [:]) : .result(T3Reply.sent())
            case read: return .result(T3Reply.read(index == 0 ? [] : [userMessage("nonce-expired"), agentReply("nonce-expired")]))
            default: return basics(call, index)
            }
        }
        let trip = try await T3Reviewer(api: api).send(Fixture.draft("nonce-expired"), threadId: "t1")
        #expect(trip.status == "completed")
        #expect(trip.reply == "Done with Redline review nonce-expired.")
        #expect(script.tools(send).count == 2)
        #expect(script.initializations == 2)
    }

    @Test func aRetryAfterALostSessionThatLosesItsReplyIsUncertain() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return index == 0 ? .status(404, [:]) : .dropped
            case read: return .result(T3Reply.read([]))
            default: return basics(call, index)
            }
        }
        await #expect(throws: T3ReviewError.uncertainSend(nonce: "nonce-twice")) {
            try await T3Reviewer(api: api).send(Fixture.draft("nonce-twice"), threadId: "t1")
        }
        #expect(script.tools(send).count == 2)
    }

    @Test func aRefusedSendIsNeverRetriedOrResolved() async throws {
        let (script, api) = Script.api { call, index in
            call.tool == send ? .toolError("Thread not found.") : basics(call, index)
        }
        await #expect(throws: T3Error.tool(code: "error", message: "Thread not found.")) {
            try await T3Reviewer(api: api).send(Fixture.draft("nonce-refused"), threadId: "t1")
        }
        #expect(script.tools(send).count == 1)
        #expect(script.tools(read).isEmpty)
    }

    @Test func aLostReplyWithAnUnreadableThreadIsUncertain() async throws {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return .dropped
            case read: return .status(500, [:])
            default: return basics(call, index)
            }
        }
        await #expect(throws: T3ReviewError.uncertainSend(nonce: "nonce-unreadable")) {
            try await T3Reviewer(api: api).send(Fixture.draft("nonce-unreadable"), threadId: "t1")
        }
        #expect(script.tools(send).count == 1)
    }
}

@MainActor
@Suite struct Delivery {
    private func settled(_ delivery: T3Delivery) async -> T3SendPhase {
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        return delivery.phase
    }

    @Test func theDestinationIsFixedWhilePreparingAndReleasedIfPreparationStops() {
        let delivery = T3Delivery(nonce: "nonce-waiting")
        #expect(delivery.canSend && !delivery.bound && !delivery.busy)
        #expect(delivery.beginPreparation(threadId: "t1"))
        #expect(!delivery.beginPreparation(threadId: "t2"))
        #expect(delivery.bound && delivery.busy && delivery.threadId == "t1")
        delivery.endPreparation()
        #expect(!delivery.bound && !delivery.busy)
        #expect(delivery.beginPreparation(threadId: "t2"))
    }

    @Test func aSendForAnotherReviewIsIgnored() {
        let (script, api) = Script.api { _, _ in nil }
        let delivery = T3Delivery(nonce: "nonce-a")
        delivery.send(Fixture.draft("nonce-b"), threadId: "t1", reviewer: T3Reviewer(api: api))
        #expect(delivery.phase == .idle && delivery.threadId == nil)
        #expect(script.calls.isEmpty)
    }

    @Test func aRunThatWaitsForInputEndsTheWaitAtOnce() async {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return .result(T3Reply.sent())
            case wait: return .result(T3Reply.wait("waiting"))
            case read: return .result(T3Reply.read([userMessage("nonce-waiting")]))
            default: return basics(call, index)
            }
        }
        let delivery = T3Delivery(nonce: "nonce-waiting")
        #expect(delivery.beginPreparation(threadId: "t1"))
        delivery.send(Fixture.draft("nonce-waiting"), threadId: "t1", reviewer: T3Reviewer(api: api))
        delivery.endPreparation()
        #expect(delivery.bound)
        let phase = await settled(delivery)
        #expect(phase == .needsInput(T3Sent(threadId: "t1", messageId: "msg-1", runId: "run-1", status: "running")))
        #expect(script.tools(wait).count == 1)
    }

    @Test func aFailedReplyWaitKeepsTheSendBlocksASecondSendAndCanWaitAgain() async {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return .result(T3Reply.sent())
            case wait: return index == 0 ? .status(502, [:]) : .result(T3Reply.wait("completed"))
            case read: return .result(T3Reply.read([userMessage("nonce-waitfail"), agentReply("nonce-waitfail")]))
            default: return basics(call, index)
            }
        }
        let reviewer = T3Reviewer(api: api)
        let delivery = T3Delivery(nonce: "nonce-waitfail")
        delivery.send(Fixture.draft("nonce-waitfail"), threadId: "t1", reviewer: reviewer)
        guard case .stopped = await settled(delivery) else { Issue.record("expected stopped, got \(delivery.phase)"); return }
        #expect(!delivery.canSend)
        delivery.send(Fixture.draft("nonce-waitfail"), threadId: "t1", reviewer: reviewer)
        delivery.checkAgain(reviewer: reviewer)
        guard case .replied(_, let outcome) = await settled(delivery) else { Issue.record("expected replied, got \(delivery.phase)"); return }
        #expect(outcome.reply == "Done with Redline review nonce-waitfail.")
        #expect(script.tools(send).count == 1)
    }

    @Test func anUnconfirmedSendIsUncertainThenFailsOnlyWhenTheThreadShowsNoSendAndStaysOnItsThread() async {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case send: return index == 0 ? .status(502, [:]) : .result(T3Reply.sent())
            case read: return .result(T3Reply.read(index < 3 ? [] : [userMessage("nonce-gone"), agentReply("nonce-gone")]))
            default: return basics(call, index)
            }
        }
        let reviewer = T3Reviewer(api: api)
        let delivery = T3Delivery(nonce: "nonce-gone")
        delivery.send(Fixture.draft("nonce-gone"), threadId: "t1", reviewer: reviewer)
        #expect(await settled(delivery) == .uncertain("Redline could not confirm the send. Check the thread before you send again."))
        #expect(!delivery.canSend)
        delivery.checkAgain(reviewer: reviewer)
        #expect(await settled(delivery) == .failed("The thread does not show this review. You can send it again."))
        #expect(delivery.canSend)
        delivery.send(Fixture.draft("nonce-gone"), threadId: "t2", reviewer: reviewer)
        #expect(delivery.threadId == "t1" && delivery.canSend)
        delivery.send(Fixture.draft("nonce-gone"), threadId: "t1", reviewer: reviewer)
        guard case .replied = await settled(delivery) else { Issue.record("expected replied, got \(delivery.phase)"); return }
        #expect(script.tools(send).map { $0.arguments["threadId"] } == [.string("t1"), .string("t1")])
    }

    @Test func anEndedSignInBeforeTheSendFailsAndAsksToSignInAgain() async {
        let (script, api) = Script.api { call, _ in call.tool == prepareUpload ? .status(401, [:]) : nil }
        let delivery = T3Delivery(nonce: "nonce-signin")
        var asked = false
        delivery.onUnauthorized = { asked = true }
        delivery.send(Fixture.draft("nonce-signin"), threadId: "t1", reviewer: T3Reviewer(api: api))
        #expect(await settled(delivery) == .failed("Your T3 Code sign-in ended. Sign in again. Nothing was sent."))
        #expect(asked)
        #expect(script.tools(send).isEmpty)
    }
}
