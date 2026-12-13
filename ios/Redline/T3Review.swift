import Foundation

struct T3CaptureElement: Codable, Equatable, Sendable {
    let id: String
    let selector: String
    let role: String
    let text: String
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct T3Capture: Codable, Equatable, Sendable {
    static let fence = "redline-capture"

    let captureId: String
    let revision: String
    let width: Int
    let height: Int
    let scale: Double
    let elements: [T3CaptureElement]

    static func latest(in texts: [String], captureId: String? = nil) -> T3Capture? {
        texts.reversed().lazy.flatMap { parse($0).reversed() }.first { captureId == nil || $0.captureId == captureId }
    }

    static func parse(_ text: String) -> [T3Capture] {
        let parts = text.components(separatedBy: "```\(fence)")
        return parts.dropFirst().compactMap { part in
            guard let end = part.range(of: "```") else { return nil }
            return try? JSONDecoder().decode(T3Capture.self, from: Data(part[..<end.lowerBound].utf8))
        }.filter(\.valid)
    }

    var valid: Bool {
        !captureId.isEmpty && !revision.isEmpty && width > 0 && height > 0 && scale > 0
            && Set(elements.map(\.id)).count == elements.count
    }

    func element(_ id: String) -> T3CaptureElement? { elements.first { $0.id == id } }
}

struct T3Target: Equatable, Sendable {
    let markId: String
    let elementId: String
    let captureId: String
    let revision: String
    let label: String
}

struct T3ReviewDraft: Equatable, Sendable {
    let nonce: String
    let image: T3Image
    let imageWidth: Int
    let imageHeight: Int
    let transcript: [String]
    let capture: T3Capture?
    let targets: [T3Target]
    let move: (source: String, destination: String)?
    var source: String? = nil

    var wantsMapping: Bool { capture != nil || !targets.isEmpty || move != nil }

    func imageOnly() -> T3ReviewDraft {
        T3ReviewDraft(nonce: nonce, image: image, imageWidth: imageWidth, imageHeight: imageHeight,
                      transcript: transcript, capture: nil, targets: [], move: nil, source: source)
    }

    static func == (a: T3ReviewDraft, b: T3ReviewDraft) -> Bool {
        a.nonce == b.nonce && a.image == b.image && a.transcript == b.transcript && a.capture == b.capture
            && a.targets == b.targets && a.move?.source == b.move?.source && a.move?.destination == b.move?.destination && a.source == b.source
    }
}

enum T3Mapping: Equatable, Sendable {
    case mapped(T3Capture)
    case imageOnly(reason: String)
    case stale(kept: [String], replace: [String], latest: T3Capture)

    static func check(_ draft: T3ReviewDraft, latest: T3Capture?) -> T3Mapping {
        guard let capture = draft.capture else { return .imageOnly(reason: "No element map came with this image.") }
        guard capture.width == draft.imageWidth, capture.height == draft.imageHeight else {
            return .imageOnly(reason: "The element map does not match the image size.")
        }
        guard !draft.targets.isEmpty else { return .imageOnly(reason: "No mark matched an element.") }
        guard draft.targets.allSatisfy({ $0.captureId == capture.captureId && $0.revision == capture.revision && capture.element($0.elementId) != nil }) else {
            return .imageOnly(reason: "A target belongs to another capture.")
        }
        guard let latest else { return .imageOnly(reason: "The agent no longer lists this capture.") }
        if latest.captureId == capture.captureId, latest.revision == capture.revision {
            if latest == capture { return .mapped(capture) }
            return .stale(kept: [], replace: draft.targets.map(\.markId), latest: latest)
        }
        var kept: [String] = []
        var replace: [String] = []
        for t in draft.targets {
            let before = capture.element(t.elementId)
            let now = latest.captureId == capture.captureId ? latest.element(t.elementId) : nil
            if let before, let now, before.text == now.text, before.selector == now.selector { kept.append(t.markId) } else { replace.append(t.markId) }
        }
        return .stale(kept: kept, replace: replace, latest: latest)
    }
}

enum T3ReviewMessage {
    static func compose(_ draft: T3ReviewDraft, mapping: T3Mapping) -> String? {
        var lines = ["Redline review \(draft.nonce)", "", "The attached image is the marked-up review."]
        if let source = draft.source {
            lines += ["", "It marks up \"\(source)\" from this thread. If you make a revised image, show it in your reply as an image."]
        }
        if !draft.transcript.isEmpty {
            lines += ["", "Transcript:"] + draft.transcript.map { "- \($0)" }
        }
        switch mapping {
        case .stale:
            return nil
        case .imageOnly(let reason):
            lines += ["", "Image only. \(reason) Read the marks from the image. No element was verified."]
        case .mapped(let capture):
            lines += ["", "Element map: capture \(capture.captureId), revision \(capture.revision), \(capture.width)x\(capture.height) at scale \(capture.scale)."]
            lines += ["", "Targets:"]
            for t in draft.targets {
                guard let e = capture.element(t.elementId) else { continue }
                lines.append("- mark \(t.markId): \"\(t.label)\" id=\(e.id) selector=\(e.selector)")
            }
            if let move = draft.move {
                lines += ["", "Request: Move \"\(move.source)\" above \"\(move.destination)\"."]
            }
        }
        return lines.joined(separator: "\n")
    }
}

struct T3RoundTrip: Equatable, Sendable {
    let sent: T3Sent
    let mapping: T3Mapping
    let status: String
    let reply: String?
    let revision: T3Capture?
}

struct T3Prepared: Equatable, Sendable {
    let mapping: T3Mapping
    let message: String
    let attachmentId: String
}

struct T3Outcome: Equatable, Sendable {
    let status: String
    let reply: String?

    var needsInput: Bool { status == T3Api.needsInput }
}

enum T3ReviewError: Error, Equatable, Sendable {
    case staleMapping(kept: [String], replace: [String])
    case mappingUnavailable(reason: String)
    case uncertainSend(nonce: String)
}

struct T3Reviewer: Sendable {
    let api: any T3Backend

    func latestCapture(threadId: String) async throws -> T3Capture? {
        let items = try await api.recentItems(threadId: threadId).filter { $0.type == "assistant_message" }
        var texts: [String] = []
        for item in items { texts.append(try await api.fullText(threadId: threadId, item: item)) }
        return T3Capture.latest(in: texts)
    }

    func send(_ draft: T3ReviewDraft, threadId: String) async throws -> T3RoundTrip {
        let prepared = try await prepare(draft, threadId: threadId)
        let sent = try await deliver(prepared, draft: draft, threadId: threadId)
        let outcome = try await outcome(sent)
        return T3RoundTrip(sent: sent, mapping: prepared.mapping, status: outcome.status, reply: outcome.reply,
                           revision: outcome.reply.flatMap { T3Capture.latest(in: [$0], captureId: draft.capture?.captureId) })
    }

    func prepare(_ draft: T3ReviewDraft, threadId: String) async throws -> T3Prepared {
        let latest = draft.capture == nil ? nil : try await latestCapture(threadId: threadId)
        let mapping = T3Mapping.check(draft, latest: latest)
        switch mapping {
        case .stale(let kept, let replace, _): throw T3ReviewError.staleMapping(kept: kept, replace: replace)
        case .imageOnly(let reason) where draft.wantsMapping: throw T3ReviewError.mappingUnavailable(reason: reason)
        default: break
        }
        guard let message = T3ReviewMessage.compose(draft, mapping: mapping) else { throw T3ReviewError.staleMapping(kept: [], replace: []) }
        let attachmentId = try await api.upload(draft.image)
        return T3Prepared(mapping: mapping, message: message, attachmentId: attachmentId)
    }

    func deliver(_ prepared: T3Prepared, draft: T3ReviewDraft, threadId: String) async throws -> T3Sent {
        do {
            return try await api.send(threadId: threadId, message: prepared.message, attachmentId: prepared.attachmentId, image: draft.image)
        } catch {
            if Self.definite(error) { throw error }
            if let found = try await resolve(nonce: draft.nonce, threadId: threadId) { return found }
            guard case T3Error.sessionLost = error else { throw T3ReviewError.uncertainSend(nonce: draft.nonce) }
            do {
                return try await api.send(threadId: threadId, message: prepared.message, attachmentId: prepared.attachmentId, image: draft.image)
            } catch {
                if Self.definite(error) { throw error }
                throw T3ReviewError.uncertainSend(nonce: draft.nonce)
            }
        }
    }

    func resolve(nonce: String, threadId: String) async throws -> T3Sent? {
        let found: T3Item?
        do {
            found = try await api.findSent(threadId: threadId, nonce: nonce)
        } catch {
            if case T3Error.unauthorized = error { throw error }
            throw T3ReviewError.uncertainSend(nonce: nonce)
        }
        guard let found else { return nil }
        return T3Sent(threadId: threadId, messageId: found.messageId ?? found.itemId, runId: found.runId ?? "", status: "unknown")
    }

    func outcome(_ sent: T3Sent) async throws -> T3Outcome {
        guard !sent.runId.isEmpty else { return T3Outcome(status: sent.status, reply: nil) }
        let waited = try await api.wait(threadId: sent.threadId, runId: sent.runId)
        let reply = try await api.reply(threadId: sent.threadId, runId: sent.runId)
        return T3Outcome(status: waited.status, reply: reply)
    }

    static func definite(_ error: Error) -> Bool {
        switch error {
        case T3Error.tool, T3Error.unauthorized: true
        default: false
        }
    }
}
