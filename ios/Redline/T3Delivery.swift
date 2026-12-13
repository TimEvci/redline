import Foundation
import Observation

enum T3SendPhase: Equatable, Sendable {
    case idle
    case uploading
    case delivering
    case waiting(T3Sent)
    case replied(T3Sent, T3Outcome)
    case needsInput(T3Sent)
    case stopped(T3Sent, String)
    case uncertain(String)
    case failed(String)

    var sent: T3Sent? {
        switch self {
        case .waiting(let s), .replied(let s, _), .needsInput(let s), .stopped(let s, _): s
        default: nil
        }
    }
}

@MainActor
@Observable
final class T3Delivery {
    let nonce: String
    private(set) var phase = T3SendPhase.idle
    private(set) var threadId: String?
    private(set) var attachmentId: String?
    @ObservationIgnored var onUnauthorized: () -> Void = {}
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var attempts = 0
    private(set) var locked = false
    private(set) var preparing = false

    init(nonce: String) {
        self.nonce = nonce
    }

    func restorePending(threadId: String) {
        guard phase == .idle, !bound else { return }
        self.threadId = threadId
        locked = true
        attempts = 1
        phase = .uncertain("Check this thread before sending again.")
    }

    var canSend: Bool {
        switch phase {
        case .idle, .failed: true
        default: false
        }
    }

    var busy: Bool {
        if preparing { return true }
        switch phase {
        case .uploading, .delivering, .waiting: return true
        default: return false
        }
    }

    var bound: Bool { preparing || locked || !canSend }

    func beginPreparation(threadId: String) -> Bool {
        guard !preparing, canSend, !locked || self.threadId == threadId else { return false }
        self.threadId = threadId
        preparing = true
        return true
    }

    func endPreparation() {
        preparing = false
    }

    var cancellable: Bool {
        switch phase {
        case .uploading, .waiting: true
        default: false
        }
    }

    func send(_ draft: T3ReviewDraft, threadId: String, reviewer: T3Reviewer) {
        guard canSend, draft.nonce == nonce, !bound || self.threadId == threadId else { return }
        self.threadId = threadId
        phase = .uploading
        let first = attempts == 0
        attempts += 1
        task = Task {
            do {
                if !first {
                    let found: T3Sent?
                    do {
                        found = try await reviewer.resolve(nonce: nonce, threadId: threadId)
                    } catch {
                        unconfirmed(error)
                        return
                    }
                    if let found {
                        await follow(found, reviewer: reviewer)
                        return
                    }
                }
                let prepared = try await reviewer.prepare(draft, threadId: threadId)
                try Task.checkCancellation()
                attachmentId = prepared.attachmentId
                phase = .delivering
                locked = true
                let sent = try await Task { try await reviewer.deliver(prepared, draft: draft, threadId: threadId) }.value
                await follow(sent, reviewer: reviewer)
            } catch {
                settle(error)
            }
        }
    }

    #if DEBUG
    func debugRun(_ sent: T3Sent, outcome: T3Outcome) {
        guard canSend else { return }
        threadId = sent.threadId
        phase = .uploading
        task = Task {
            try? await Task.sleep(for: .milliseconds(700))
            phase = .delivering
            locked = true
            attachmentId = "fixture-upload"
            try? await Task.sleep(for: .milliseconds(700))
            phase = .waiting(sent)
            try? await Task.sleep(for: .seconds(3))
            guard case .waiting = phase else { return }
            phase = .replied(sent, outcome)
        }
    }
    #endif

    func checkAgain(reviewer: T3Reviewer) {
        guard let threadId, !busy else { return }
        switch phase {
        case .uncertain:
            phase = .delivering
            task = Task {
                do {
                    if let found = try await reviewer.resolve(nonce: nonce, threadId: threadId) {
                        await follow(found, reviewer: reviewer)
                    } else {
                        phase = .failed("The thread does not show this review. You can send it again.")
                    }
                } catch {
                    unconfirmed(error)
                }
            }
        case .stopped(let sent, _), .needsInput(let sent):
            phase = .waiting(sent)
            task = Task { await follow(sent, reviewer: reviewer) }
        default:
            break
        }
    }

    func cancel() {
        switch phase {
        case .uploading:
            task?.cancel()
            phase = .failed("Cancelled. Nothing was sent.")
        case .waiting(let sent):
            task?.cancel()
            phase = .stopped(sent, "Sent. Redline stopped waiting for the reply.")
        default:
            break
        }
    }

    private func follow(_ sent: T3Sent, reviewer: T3Reviewer) async {
        phase = .waiting(sent)
        do {
            let outcome = try await reviewer.outcome(sent)
            guard !Task.isCancelled, case .waiting = phase else { return }
            if outcome.needsInput {
                phase = .needsInput(sent)
            } else if T3Api.terminal.contains(outcome.status) || sent.runId.isEmpty {
                phase = .replied(sent, outcome)
            } else {
                phase = .stopped(sent, "Sent. The reply is taking long. Check again later.")
            }
        } catch {
            guard case .waiting = phase else { return }
            if case T3Error.unauthorized = error { onUnauthorized() }
            phase = .stopped(sent, "Sent. The reply could not be read: \(Self.describe(error))")
        }
    }

    private func unconfirmed(_ error: Error) {
        if case T3Error.unauthorized = error {
            onUnauthorized()
            phase = .uncertain("Sign in again, then check the thread before you send again.")
        } else {
            phase = .uncertain("Redline could not confirm the send. Check the thread before you send again.")
        }
    }

    private func settle(_ error: Error) {
        guard phase == .uploading || phase == .delivering else { return }
        if error is CancellationError, phase == .uploading {
            phase = .failed("Cancelled. Nothing was sent.")
            return
        }
        switch error {
        case T3ReviewError.uncertainSend:
            phase = .uncertain("Redline could not confirm the send. Check the thread before you send again.")
        case T3Error.unauthorized:
            onUnauthorized()
            phase = .failed("Your T3 Code sign-in ended. Sign in again. Nothing was sent.")
        default:
            if phase == .delivering, !T3Reviewer.definite(error) {
                phase = .uncertain("Redline could not confirm the send. Check the thread before you send again.")
            } else {
                phase = .failed("\(Self.describe(error)) Nothing was sent.")
            }
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case T3Error.tool(_, let message): message
        case T3Error.http(let code, _): "T3 Code answered \(code)."
        case T3Error.uploadRejected(let code, _): "The upload was refused (\(code))."
        case T3Error.unauthorized: "Your sign-in ended."
        case T3Error.sessionLost: "The connection to T3 Code was reset."
        case T3Error.unavailable(let message): message
        case T3ReviewError.mappingUnavailable(let reason): reason
        case T3ReviewError.staleMapping: "The page changed since this capture."
        case let error as URLError: error.localizedDescription
        default: String(describing: error)
        }
    }
}
