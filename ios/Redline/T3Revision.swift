import Foundation
import Observation

struct T3ReviewSource: Codable, Equatable, Hashable, Sendable {
    let threadId: String
    let itemId: String
    let label: String
    var round = 1
}

enum T3RevisionMatch {
    static func pick(_ content: T3ThreadContent, threadId: String, runId: String, baseline: Set<String>, own: Set<String>) -> T3ContentItem? {
        guard content.threadId == threadId, !runId.isEmpty else { return nil }
        let matches = content.items.enumerated().filter { _, item in
            item.kind == .image && item.fromAgent && item.runId == runId && !baseline.contains(item.id) && !own.contains(item.id)
        }
        return matches.max { $0.element.position != $1.element.position ? $0.element.position < $1.element.position : $0.offset < $1.offset }?.element
    }

    static func counts(_ content: T3ThreadContent, runId: String, baseline: Set<String>) -> (agent: Int, run: Int, new: Int) {
        let agent = content.items.filter { $0.kind == .image && $0.fromAgent }
        let run = agent.filter { !runId.isEmpty && $0.runId == runId }
        return (agent.count, run.count, run.filter { !baseline.contains($0.id) }.count)
    }

    static func ownItems(attachmentId: String?) -> Set<String> {
        attachmentId.map { ["att:\($0)"] } ?? []
    }
}

@MainActor
@Observable
final class T3RevisionWatch {
    enum Phase: Equatable, Sendable {
        case idle
        case waiting
        case looking
        case found(T3ContentItem)
        case textOnly
        case ended(String)
        case unmatched
        case unavailable(T3ContentProblem)
    }

    typealias Reader = @MainActor (String) async throws -> T3ThreadContent

    let threadId: String
    private(set) var phase = Phase.idle
    private(set) var runId: String?
    private(set) var reads = 0
    @ObservationIgnored var baseline: Set<String> = []
    @ObservationIgnored var own: Set<String> = []
    @ObservationIgnored var delays: [Duration] = [.zero, .seconds(2), .seconds(4), .seconds(8)]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var token = 0

    init(threadId: String) {
        self.threadId = threadId
    }

    var looking: Bool { phase == .looking }

    var revision: T3ContentItem? { if case .found(let item) = phase { item } else { nil } }

    func observe(_ send: T3SendPhase, reader: Reader?) {
        switch send {
        case .uploading, .delivering, .waiting:
            if revision == nil, !looking { phase = .waiting }
        case .replied(let sent, let outcome):
            guard sent.threadId == threadId else { return }
            guard !sent.runId.isEmpty else {
                stop()
                phase = .unmatched
                return
            }
            guard outcome.status == "completed" else {
                stop()
                phase = T3Api.terminal.contains(outcome.status) ? .ended(outcome.status) : .waiting
                return
            }
            if runId == sent.runId, phase != .waiting, phase != .idle { return }
            runId = sent.runId
            look(reader: reader, delays: delays)
        default:
            if looking || revision != nil { return }
            stop()
            phase = .idle
        }
    }

    func refresh(reader: Reader?) {
        guard runId != nil, !looking else { return }
        look(reader: reader, delays: [.zero])
    }

    func stop() {
        token += 1
        task?.cancel()
        task = nil
    }

    private func look(reader: Reader?, delays: [Duration]) {
        stop()
        guard let reader else {
            phase = .unavailable(T3ContentProblem(message: "Pair this iPad to see the new image here.", fix: .pair))
            return
        }
        guard let runId else { return }
        let started = token
        phase = .looking
        task = Task { [weak self] in
            for delay in delays {
                if delay > .zero { try? await Task.sleep(for: delay) }
                guard let self, started == self.token, !Task.isCancelled else { return }
                do {
                    self.reads += 1
                    let content = try await reader(self.threadId)
                    guard started == self.token else { return }
                    if let item = T3RevisionMatch.pick(content, threadId: self.threadId, runId: runId, baseline: self.baseline, own: self.own) {
                        self.phase = .found(item)
                        return
                    }
                } catch is CancellationError {
                    guard started == self.token, !Task.isCancelled else { return }
                    self.phase = .unavailable(T3ContentProblem(message: "The image check stopped. Check again.", fix: .retry))
                    return
                } catch let error as T3DeviceError {
                    guard started == self.token else { return }
                    self.phase = .unavailable(T3ContentProblem(error))
                    return
                } catch {
                    guard started == self.token else { return }
                    self.phase = .unavailable(T3ContentProblem(message: "Couldn\u{2019}t check for a new image.", fix: .retry))
                    return
                }
            }
            guard let self, started == self.token else { return }
            self.phase = .textOnly
        }
    }
}
