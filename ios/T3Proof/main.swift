import Foundation

let args = CommandLine.arguments
guard args.count == 3, let base = URL(string: args[1]) else {
    FileHandle.standardError.write(Data("usage: t3proof <origin> <png>\n".utf8))
    exit(2)
}
let endpoint = base.appendingPathComponent("mcp")
let png = try Data(contentsOf: URL(fileURLWithPath: args[2]))
var report: [String: T3Json] = [:]

@MainActor func record(_ key: String, _ value: T3Json) { report[key] = value }

actor Landed {
    var path = ""
    func set(_ value: String) { path = value }
}

func element(_ id: String, _ text: String, y: Double) -> T3CaptureElement {
    T3CaptureElement(id: id, selector: "[data-section=\"\(id)\"]", role: "region", text: text, x: 40, y: y, w: 520, h: 120)
}

let v12 = T3Capture(captureId: "trail", revision: "12", width: 600, height: 400, scale: 1, elements: [
    element("notes", "Trail notes", y: 20), element("map", "Trail map", y: 160),
])

func draft(_ nonce: String, capture: T3Capture?, targets: [T3Target], move: (String, String)?) -> T3ReviewDraft {
    T3ReviewDraft(nonce: nonce, image: T3Image(name: "review.png", mimeType: "image/png", bytes: png),
                  imageWidth: 600, imageHeight: 400, transcript: ["Move this above that."],
                  capture: capture, targets: targets, move: move.map { (source: $0.0, destination: $0.1) })
}

let mapTarget = T3Target(markId: "m1", elementId: "map", captureId: "trail", revision: "12", label: "Trail map")
let notesTarget = T3Target(markId: "m2", elementId: "notes", captureId: "trail", revision: "12", label: "Trail notes")

func caseName(_ m: T3Mapping) -> String {
    switch m {
    case .mapped: "mapped"
    case .imageOnly: "imageOnly"
    case .stale: "stale"
    }
}

do {
    let anonymous = T3Api(mcp: T3McpClient(endpoint: endpoint, token: { nil }))
    do {
        _ = try await anonymous.projects()
        record("unauthorized", .string("no error"))
    } catch T3Error.unauthorized(let metadata) {
        record("unauthorized", .string(metadata?.absoluteString ?? "missing"))
    }

    let oauth = T3OAuth(endpoint: endpoint)
    let landed = Landed()
    let credential = try await oauth.signIn { url in
        let (_, response) = try await URLSession.shared.data(from: url)
        await landed.set((response as? HTTPURLResponse)?.url?.path ?? "")
    }
    record("browserLanded", .string(await landed.path))
    record("tokenScope", .string(credential.scope))
    let token = credential.accessToken
    let api = T3Api(mcp: T3McpClient(endpoint: endpoint, token: { token }))
    let reviewer = T3Reviewer(api: api)

    let projects = try await api.projects()
    record("projects", .array(projects.map { .string($0.title) }))
    let threads = try await api.threads(projectId: projects[0].id)
    record("threads", .array(threads.map { .string($0.title) }))
    func thread(_ title: String) -> String { threads.first { $0.title == title }!.threadId }

    let mapped = try await reviewer.send(draft("nonce-mapped", capture: v12, targets: [mapTarget, notesTarget], move: ("Trail map", "Trail notes")),
                                         threadId: thread("Current"))
    record("mapped", .object([
        "mapping": .string(caseName(mapped.mapping)), "status": .string(mapped.status),
        "reply": .string(mapped.reply ?? ""), "revision": .string(mapped.revision?.revision ?? ""),
    ]))

    do {
        _ = try await reviewer.send(draft("nonce-stale", capture: v12, targets: [mapTarget, notesTarget], move: ("Trail map", "Trail notes")),
                                    threadId: thread("Changed"))
        record("stale", .string("sent"))
    } catch T3ReviewError.staleMapping(let kept, let replace) {
        record("stale", .object(["kept": .array(kept.map(T3Json.string)), "replace": .array(replace.map(T3Json.string))]))
    }

    let imageOnly = try await reviewer.send(draft("nonce-image", capture: nil, targets: [], move: nil), threadId: thread("Current"))
    record("imageOnly", .object(["mapping": .string(caseName(imageOnly.mapping)), "reply": .string(imageOnly.reply ?? "")]))

    let resized = T3Capture(captureId: "trail", revision: "12", width: 1200, height: 800, scale: 2, elements: v12.elements)
    do {
        _ = try await reviewer.send(draft("nonce-size", capture: resized, targets: [mapTarget], move: nil), threadId: thread("Current"))
        record("wrongSize", .string("sent"))
    } catch T3ReviewError.mappingUnavailable(let reason) {
        record("wrongSize", .string(reason))
    }

    do {
        _ = try await reviewer.send(draft("nonce-replaced", capture: v12, targets: [mapTarget, notesTarget], move: ("Trail map", "Trail notes")),
                                    threadId: thread("Replaced"))
        record("replaced", .string("sent"))
    } catch T3ReviewError.staleMapping(let kept, let replace) {
        record("replaced", .object(["kept": .array(kept.map(T3Json.string)), "replace": .array(replace.map(T3Json.string))]))
    }

    let chosen = try await reviewer.send(draft("nonce-chosen", capture: v12, targets: [mapTarget], move: nil).imageOnly(), threadId: thread("Replaced"))
    record("chosenImageOnly", .string(caseName(chosen.mapping)))

    let expired = try await reviewer.send(draft("nonce-expired", capture: nil, targets: [], move: nil), threadId: thread("Expired"))
    record("expired", .object(["status": .string(expired.status), "reply": .string(expired.reply ?? "")]))

    do {
        _ = try await api.mcp.callTool("t3_thread_list", [:])
        record("toolFailure", .string("no error"))
    } catch T3Error.tool(_, let message) {
        record("toolFailure", .string(message))
    }

    struct BrowserFailed: Error {}
    do {
        _ = try await T3OAuth(endpoint: endpoint).signIn { _ in throw BrowserFailed() }
        record("abortThrow", .string("signed in"))
    } catch {
        record("abortThrow", .string(String(describing: error)))
    }
    let pending = Task { try await T3OAuth(endpoint: endpoint).signIn { _ in } }
    try await Task.sleep(for: .milliseconds(300))
    pending.cancel()
    do {
        _ = try await pending.value
        record("abortCancel", .string("signed in"))
    } catch {
        record("abortCancel", .string(String(describing: error)))
    }

    let recovered = try await reviewer.send(draft("nonce-lost", capture: nil, targets: [], move: nil), threadId: thread("Lossy"))
    record("recovered", .object(["status": .string(recovered.sent.status), "reply": .string(recovered.reply ?? "")]))

    func phaseName(_ p: T3SendPhase) -> String {
        switch p {
        case .idle: "idle"
        case .uploading: "uploading"
        case .delivering: "delivering"
        case .waiting: "waiting"
        case .replied: "replied"
        case .needsInput: "needsInput"
        case .stopped: "stopped"
        case .uncertain: "uncertain"
        case .failed: "failed"
        }
    }
    func settled(_ d: T3Delivery) async -> String {
        for _ in 0..<200 {
            if !d.busy { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return phaseName(d.phase)
    }

    do {
        _ = try await reviewer.send(draft("nonce-rescaled", capture: v12, targets: [mapTarget, notesTarget], move: nil), threadId: thread("Rescaled"))
        record("rescaled", .string("sent"))
    } catch T3ReviewError.staleMapping(let kept, let replace) {
        record("rescaled", .object(["kept": .array(kept.map(T3Json.string)), "replace": .array(replace.map(T3Json.string))]))
    }

    let asking = threads.first { $0.title == "Asking" }
    record("askingBlocked", .bool(asking?.blocked ?? false))
    record("currentBlocked", .bool(threads.first { $0.title == "Current" }?.blocked ?? true))

    let waiting = T3Delivery(nonce: "nonce-waiting")
    let reserved = waiting.beginPreparation(threadId: thread("Waiting"))
    let redirected = waiting.beginPreparation(threadId: thread("Changed"))
    record("reserved", .bool(reserved && !redirected && waiting.bound && waiting.busy && waiting.threadId == thread("Waiting")))
    waiting.endPreparation()
    record("released", .bool(!waiting.bound && !waiting.busy))
    _ = waiting.beginPreparation(threadId: thread("Waiting"))
    waiting.send(draft("nonce-waiting", capture: nil, targets: [], move: nil), threadId: thread("Waiting"), reviewer: reviewer)
    waiting.endPreparation()
    record("boundAtUpload", .bool(waiting.bound))
    record("waitingPhase", .string(await settled(waiting)))

    let waitFail = T3Delivery(nonce: "nonce-waitfail")
    waitFail.send(draft("nonce-waitfail", capture: nil, targets: [], move: nil), threadId: thread("WaitFail"), reviewer: reviewer)
    let afterFail = await settled(waitFail)
    let canSendAfterFail = waitFail.canSend
    waitFail.send(draft("nonce-waitfail", capture: nil, targets: [], move: nil), threadId: thread("WaitFail"), reviewer: reviewer)
    waitFail.checkAgain(reviewer: reviewer)
    record("waitFail", .object([
        "first": .string(afterFail), "canSend": .bool(canSendAfterFail), "after": .string(await settled(waitFail)),
    ]))

    let unreadable = T3Delivery(nonce: "nonce-unreadable")
    unreadable.send(draft("nonce-unreadable", capture: nil, targets: [], move: nil), threadId: thread("Unreadable"), reviewer: reviewer)
    let unreadableFirst = await settled(unreadable)
    let unreadableCanSend = unreadable.canSend
    unreadable.checkAgain(reviewer: reviewer)
    record("unreadable", .object([
        "first": .string(unreadableFirst), "canSend": .bool(unreadableCanSend), "after": .string(await settled(unreadable)),
    ]))

    do {
        _ = try await reviewer.send(draft("nonce-reviewer-twice", capture: nil, targets: [], move: nil), threadId: thread("ReviewerTwice"))
        record("reviewerTwice", .string("sent"))
    } catch T3ReviewError.uncertainSend {
        record("reviewerTwice", .string("uncertain"))
    } catch {
        record("reviewerTwice", .string(String(describing: error)))
    }

    let twice = T3Delivery(nonce: "nonce-twice")
    twice.send(draft("nonce-twice", capture: nil, targets: [], move: nil), threadId: thread("Twice"), reviewer: reviewer)
    record("twice", .string(await settled(twice)))

    let gone = T3Delivery(nonce: "nonce-gone")
    gone.send(draft("nonce-gone", capture: nil, targets: [], move: nil), threadId: thread("Gone"), reviewer: reviewer)
    let goneFirst = await settled(gone)
    gone.checkAgain(reviewer: reviewer)
    let goneAfter = await settled(gone)
    let goneCanSend = gone.canSend
    gone.send(draft("nonce-gone", capture: nil, targets: [], move: nil), threadId: thread("Changed"), reviewer: reviewer)
    record("refusedRedirect", .bool(gone.threadId == thread("Gone") && gone.canSend))
    gone.send(draft("nonce-gone", capture: nil, targets: [], move: nil), threadId: thread("Gone"), reviewer: reviewer)
    record("gone", .object([
        "first": .string(goneFirst), "after": .string(goneAfter), "canSend": .bool(goneCanSend), "resent": .string(await settled(gone)),
    ]))
} catch {
    record("error", .string(String(describing: error)))
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
print(String(decoding: try encoder.encode(report), as: UTF8.self))
