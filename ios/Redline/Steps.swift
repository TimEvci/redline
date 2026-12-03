import Foundation
import Observation
import PencilKit
import UIKit

struct StrokeFingerprint: Hashable {
    let created: Int64
    let points: Int
    let x: Int
    let y: Int
    var copy: Int
}

struct StrokeLedger {
    private var known: [StrokeFingerprint: UUID] = [:]

    mutating func ids(for strokes: [PKStroke]) -> [UUID] {
        var copies: [StrokeFingerprint: Int] = [:]
        return strokes.map { stroke in
            var key = Self.fingerprint(of: stroke)
            let copy = copies[key, default: 0]
            copies[key] = copy + 1
            key.copy = copy
            if let id = known[key] { return id }
            let id = UUID()
            known[key] = id
            return id
        }
    }

    private static func fingerprint(of stroke: PKStroke) -> StrokeFingerprint {
        let first = stroke.path.first?.location ?? .zero
        return StrokeFingerprint(
            created: Int64((stroke.path.creationDate.timeIntervalSinceReferenceDate * 1_000_000).rounded()),
            points: stroke.path.count,
            x: Int((first.x * 100).rounded()),
            y: Int((first.y * 100).rounded()),
            copy: 0
        )
    }
}

enum StepGrouping {
    static let window: TimeInterval = 3

    static func groups(boxes: [CGRect], gap: CGFloat) -> [[Int]] {
        var parent = Array(boxes.indices)
        func find(_ i: Int) -> Int {
            var root = i
            while parent[root] != root { root = parent[root] }
            parent[i] = root
            return root
        }
        let inflated = boxes.map { $0.insetBy(dx: -gap, dy: -gap) }
        for i in boxes.indices {
            for j in boxes.indices where j > i && inflated[i].intersects(inflated[j]) {
                parent[find(j)] = find(i)
            }
        }
        var grouped: [Int: [Int]] = [:]
        for i in boxes.indices { grouped[find(i), default: []].append(i) }
        return Array(grouped.values)
    }

    static func assign(segments: [SpokenSegment], times: [[Date]]) -> (placed: [[Int]], unplaced: [Int]) {
        var placed = times.map { _ in [Int]() }
        var unplaced: [Int] = []
        let ordered = segments.indices.sorted { (segments[$0].start, $0) < (segments[$1].start, $1) }
        for index in ordered {
            let segment = segments[index]
            let lower = segment.start.addingTimeInterval(-window)
            let upper = segment.end.addingTimeInterval(window)
            let middle = (segment.start.timeIntervalSinceReferenceDate + segment.end.timeIntervalSinceReferenceDate) / 2
            var best: (step: Int, count: Int, distance: TimeInterval)?
            for (step, stamps) in times.enumerated() {
                let inside = stamps.filter { $0 >= lower && $0 <= upper }
                guard !inside.isEmpty else { continue }
                let distance = inside.map { abs($0.timeIntervalSinceReferenceDate - middle) }.min() ?? 0
                if let current = best, (current.count, -current.distance) >= (inside.count, -distance) { continue }
                best = (step, inside.count, distance)
            }
            if let best { placed[best.step].append(index) } else { unplaced.append(index) }
        }
        return (placed, unplaced)
    }
}

struct Step: Identifiable {
    let id: UUID
    let number: Int
    let strokeIDs: [UUID]
    let strokeIndexes: [Int]
    let rect: CGRect
    let start: Date
    let end: Date
    let spoken: [SpokenSegment]
    let lines: [String]
    let edited: Bool
    var time: TimeInterval = 0

    var summary: String { strokeIDs.count == 1 ? "1 stroke" : "\(strokeIDs.count) strokes" }
}

struct GeneralNote: Identifiable {
    let segment: SpokenSegment
    let text: String

    var id: SpokenSegment { segment }
}

struct StepBody: Codable, Sendable {
    let strokeIds: [String]
    let speech: [String]
}

struct SendPlan {
    let strokeIDs: [UUID]
    let steps: [StepBody]
    let notes: [String]
}

@MainActor
@Observable
final class StepsModel {
    private(set) var steps: [Step] = []
    private(set) var general: [GeneralNote] = []
    private(set) var drawing = PKDrawing()
    private(set) var timeline: ReplayTimeline?
    private(set) var revision = 0
    var selectedID: UUID?

    @ObservationIgnored private var pixelWidth: CGFloat = 1100
    @ObservationIgnored private var segments: [SpokenSegment] = []
    @ObservationIgnored private var ledger = StrokeLedger()
    @ObservationIgnored private var ids: [UUID] = []
    @ObservationIgnored private var overrides: [UUID: [String]] = [:]
    @ObservationIgnored private var generalEdits: [SpokenSegment: String] = [:]
    @ObservationIgnored private var dismissed: [UUID: Set<SpokenSegment>] = [:]

    func configure(pixelWidth: CGFloat) {
        self.pixelWidth = pixelWidth
        rebuild()
    }

    func update(drawing: PKDrawing, speech: [SpokenSegment]) {
        self.drawing = drawing
        segments = speech
        rebuild()
    }

    func lines(for id: UUID) -> [String] {
        steps.first { $0.id == id }?.lines ?? []
    }

    func setLines(_ lines: [String], for id: UUID) {
        overrides[id] = lines
        rebuild()
    }

    func setGeneral(_ text: String, for note: GeneralNote) {
        generalEdits[note.segment] = text
        rebuild()
    }

    func dismiss(_ step: Step) {
        dismissed[step.id] = Set(step.spoken)
    }

    func drawing(without step: Step) -> PKDrawing {
        let removed = Set(step.strokeIndexes)
        let kept = drawing.strokes.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        return PKDrawing(strokes: kept)
    }

    func plan() -> SendPlan {
        func clean(_ lines: [String]) -> [String] {
            lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return SendPlan(
            strokeIDs: ids,
            steps: steps.map { StepBody(strokeIds: $0.strokeIDs.map(\.uuidString), speech: clean($0.lines)) },
            notes: clean(general.map(\.text))
        )
    }

    private struct Info {
        let index: Int
        let id: UUID
        let rect: CGRect
        let start: Date
        let end: Date
    }

    private func rebuild() {
        revision += 1
        let strokes = drawing.strokes
        ids = ledger.ids(for: strokes)
        guard !strokes.isEmpty else {
            steps = []
            general = []
            timeline = nil
            selectedID = nil
            return
        }

        let k = CanvasLayout.scale(forPixelWidth: pixelWidth)
        let infos = strokes.enumerated().map { index, stroke in
            let start = stroke.path.creationDate
            return Info(
                index: index,
                id: ids[index],
                rect: stroke.renderBounds,
                start: start,
                end: start.addingTimeInterval(stroke.path.last?.timeOffset ?? 0)
            )
        }
        let boxes = infos.map {
            CGRect(x: $0.rect.minX * k, y: $0.rect.minY * k, width: $0.rect.width * k, height: $0.rect.height * k)
        }
        let groups = StepGrouping.groups(boxes: boxes, gap: max(24, pixelWidth * 0.02))
            .map { $0.sorted { (infos[$0].start, $0) < (infos[$1].start, $1) } }
            .sorted { (infos[$0[0]].start, $0[0]) < (infos[$1[0]].start, $1[0]) }

        let alive = Set(ids)
        let hidden = Set(dismissed.filter { !alive.contains($0.key) }.flatMap(\.value))
        let usable = segments.filter { !hidden.contains($0) }
        let attached = StepGrouping.assign(segments: usable, times: groups.map { group in group.map { infos[$0].start } })

        var built: [Step] = groups.enumerated().map { number, group in
            let members = group.map { infos[$0] }
            let spoken = attached.placed[number].map { usable[$0] }
            let detected = spoken.map(\.text)
            let rect = members.dropFirst().reduce(members[0].rect) { $0.union($1.rect) }
            let override = overrides[members[0].id]
            return Step(
                id: members[0].id,
                number: number + 1,
                strokeIDs: members.map(\.id),
                strokeIndexes: members.map(\.index),
                rect: rect,
                start: members.map(\.start).min() ?? members[0].start,
                end: members.map(\.end).max() ?? members[0].end,
                spoken: spoken,
                lines: override ?? detected,
                edited: override != nil
            )
        }
        general = attached.unplaced.map { usable[$0] }.map { GeneralNote(segment: $0, text: generalEdits[$0] ?? $0.text) }

        let replay = ReplayTimeline(strokes: strokes, infos: infos.map { ($0.start, $0.end) }, steps: built, general: general)
        timeline = replay
        if let origin = replay.origin {
            for i in built.indices {
                built[i].time = replay.clock.replay(forReal: max(0, built[i].start.timeIntervalSince(origin)))
            }
        }
        steps = built
        if let selectedID, !built.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
}

@MainActor
enum ReplayArchive {
    private static var models: [String: StepsModel] = [:]

    static func keep(_ model: StepsModel, for itemID: String) { models[itemID] = model }

    static func model(for itemID: String) -> StepsModel? { models[itemID] }
}
