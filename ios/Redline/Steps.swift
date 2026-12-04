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
        keys(for: strokes).map { key in
            if let id = known[key] { return id }
            let id = UUID()
            known[key] = id
            return id
        }
    }

    mutating func seed(strokes: [PKStroke], ids: [UUID]) {
        guard strokes.count == ids.count else { return }
        for (key, id) in zip(keys(for: strokes), ids) { known[key] = id }
    }

    private func keys(for strokes: [PKStroke]) -> [StrokeFingerprint] {
        var copies: [StrokeFingerprint: Int] = [:]
        return strokes.map { stroke in
            var key = Self.fingerprint(of: stroke)
            let copy = copies[key, default: 0]
            copies[key] = copy + 1
            key.copy = copy
            return key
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

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    static func groups(boxes: [CGRect], gap: CGFloat) -> [[Int]] {
        var parent = Array(boxes.indices)
        func find(_ i: Int) -> Int {
            var root = i
            while parent[root] != root { root = parent[root] }
            parent[i] = root
            return root
        }
        func join(_ i: Int, _ j: Int) {
            let a = find(i), b = find(j)
            if a != b { parent[b] = a }
        }
        let inflated = boxes.map { $0.insetBy(dx: -gap, dy: -gap) }
        let size = max(gap * 4, 1)
        var buckets: [Cell: [Int]] = [:]
        var loose: [Int] = []
        for (i, box) in inflated.enumerated() {
            for j in loose where box.intersects(inflated[j]) { join(i, j) }
            guard !box.isNull, box.width.isFinite, box.height.isFinite,
                  box.width / size < 4096, box.height / size < 4096
            else {
                for j in 0..<i where box.intersects(inflated[j]) { join(i, j) }
                loose.append(i)
                continue
            }
            let x0 = Int((box.minX / size).rounded(.down)), x1 = Int((box.maxX / size).rounded(.down))
            let y0 = Int((box.minY / size).rounded(.down)), y1 = Int((box.maxY / size).rounded(.down))
            for x in x0...x1 {
                for y in y0...y1 {
                    let cell = Cell(x: x, y: y)
                    for j in buckets[cell, default: []] where box.intersects(inflated[j]) { join(i, j) }
                    buckets[cell, default: []].append(i)
                }
            }
        }
        var grouped: [Int: [Int]] = [:]
        for i in boxes.indices { grouped[find(i), default: []].append(i) }
        return Array(grouped.values)
    }

    #if DEBUG
    static func verify() {
        func brute(_ boxes: [CGRect], gap: CGFloat) -> Set<Set<Int>> {
            var parent = Array(boxes.indices)
            func find(_ i: Int) -> Int { parent[i] == i ? i : find(parent[i]) }
            let inflated = boxes.map { $0.insetBy(dx: -gap, dy: -gap) }
            for i in boxes.indices {
                for j in boxes.indices where j > i && inflated[i].intersects(inflated[j]) { parent[find(j)] = find(i) }
            }
            return Set(Dictionary(grouping: boxes.indices, by: find).values.map(Set.init))
        }
        var boxes: [CGRect] = []
        for i in 0..<300 {
            let x = CGFloat((i * 37) % 1500), y = CGFloat((i * 53) % 2200)
            boxes.append(CGRect(x: x, y: y, width: CGFloat(10 + (i * 7) % 90), height: CGFloat(4 + (i * 11) % 40)))
        }
        boxes.append(CGRect(x: 0, y: 1000, width: 1500, height: 6))
        boxes.append(.null)
        let fast = Set(groups(boxes: boxes, gap: 24).map(Set.init))
        assert(fast == brute(boxes, gap: 24), "Bucketed grouping matches the pairwise result")
    }
    #endif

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
    enum Kind { case mark, voice }

    let id: UUID
    let kind: Kind
    var number: Int
    let strokeIDs: [UUID]
    let strokeIndexes: [Int]
    let rect: CGRect?
    let start: Date
    let end: Date
    let spoken: [SpokenSegment]
    let lines: [String]
    let edited: Bool
    var time: TimeInterval = 0

    var strokeSummary: String { strokeIDs.count == 1 ? "1 stroke" : "\(strokeIDs.count) strokes" }

    var words: [String] {
        lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

struct StepBody: Codable, Sendable {
    let strokeIds: [String]
    let speech: [String]
    var text: String?
}

struct SendPlan: Sendable {
    let strokeIDs: [UUID]
    let steps: [StepBody]
}

enum VoiceGrouping {
    static let joinGap: TimeInterval = 4

    static func groups(_ segments: [SpokenSegment], markStarts: [Date]) -> [[SpokenSegment]] {
        var out: [[SpokenSegment]] = []
        for segment in segments.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let previous = out.last?.last,
               segment.start.timeIntervalSince(previous.end) <= joinGap,
               !markStarts.contains(where: { $0 > previous.end && $0 < segment.start }) {
                out[out.count - 1].append(segment)
            } else {
                out.append([segment])
            }
        }
        return out
    }
}

@MainActor
@Observable
final class StepsModel {
    private(set) var steps: [Step] = []
    private(set) var drawing = PKDrawing()
    private(set) var timeline: ReplayTimeline?
    private(set) var revision = 0
    var selectedID: UUID?

    @ObservationIgnored private var pixelWidth: CGFloat = 1100
    @ObservationIgnored private var segments: [SpokenSegment] = []
    @ObservationIgnored private var ledger = StrokeLedger()
    @ObservationIgnored private var ids: [UUID] = []
    @ObservationIgnored private var overrides: [UUID: [String]] = [:]
    @ObservationIgnored private var dismissed: [UUID: Set<SpokenSegment>] = [:]
    @ObservationIgnored private var dismissedVoice: Set<SpokenSegment> = []
    @ObservationIgnored private var voiceIDs: [SpokenSegment: UUID] = [:]

    func configure(pixelWidth: CGFloat) {
        self.pixelWidth = pixelWidth
        rebuild()
    }

    func update(drawing: PKDrawing, speech: [SpokenSegment]) {
        self.drawing = drawing
        segments = speech
        rebuild()
    }

    var spokenSegments: [SpokenSegment] { segments }

    func lines(for id: UUID) -> [String] {
        steps.first { $0.id == id }?.lines ?? []
    }

    func setLines(_ lines: [String], for id: UUID) {
        overrides[id] = lines
        rebuild()
    }

    func dismiss(_ step: Step) {
        switch step.kind {
        case .mark:
            dismissed[step.id] = Set(step.spoken)
        case .voice:
            dismissedVoice.formUnion(step.spoken)
            rebuild()
        }
    }

    func restore(_ step: Step) {
        dismissedVoice.subtract(step.spoken)
        rebuild()
    }

    func drawing(without step: Step) -> PKDrawing {
        let removed = Set(step.strokeIndexes)
        let kept = drawing.strokes.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        return PKDrawing(strokes: kept)
    }

    func plan() -> SendPlan {
        SendPlan(
            strokeIDs: ids,
            steps: steps.compactMap { step in
                let words = step.words
                if step.kind == .voice, words.isEmpty { return nil }
                return StepBody(strokeIds: step.strokeIDs.map(\.uuidString), speech: words)
            }
        )
    }

    func record() -> ReviewRecord {
        let overrides: [ReviewRecord.Override] = steps.compactMap { step in
            guard step.edited else { return nil }
            switch step.kind {
            case .mark:
                return step.strokeIndexes.first.map { ReviewRecord.Override(stroke: $0, segmentStart: nil, lines: step.lines) }
            case .voice:
                return step.spoken.first.map {
                    ReviewRecord.Override(stroke: nil, segmentStart: $0.start.timeIntervalSinceReferenceDate, lines: step.lines)
                }
            }
        }
        let hidden = Set(dismissed.filter { !Set(ids).contains($0.key) }.flatMap(\.value)).union(dismissedVoice)
        return ReviewRecord(
            version: ReviewRecord.current,
            sentAt: Date().timeIntervalSinceReferenceDate,
            pixelWidth: Double(pixelWidth),
            segments: segments.filter { !hidden.contains($0) }.map {
                ReviewRecord.Segment(
                    text: $0.text,
                    start: $0.start.timeIntervalSinceReferenceDate,
                    end: $0.end.timeIntervalSinceReferenceDate
                )
            },
            overrides: overrides,
            strokeIds: ids.map(\.uuidString)
        )
    }

    func restore(_ record: ReviewRecord, drawing: PKDrawing) {
        pixelWidth = CGFloat(record.pixelWidth)
        self.drawing = drawing
        if let saved = record.strokeIds {
            ledger.seed(strokes: drawing.strokes, ids: saved.compactMap(UUID.init(uuidString:)))
        }
        segments = record.segments.map {
            SpokenSegment(
                text: $0.text,
                start: Date(timeIntervalSinceReferenceDate: $0.start),
                end: Date(timeIntervalSinceReferenceDate: $0.end)
            )
        }
        rebuild()
        for override in record.overrides {
            let step = steps.first { step in
                if let stroke = override.stroke { return step.kind == .mark && step.strokeIndexes.first == stroke }
                if let start = override.segmentStart {
                    return step.kind == .voice && step.spoken.first?.start.timeIntervalSinceReferenceDate == start
                }
                return false
            }
            if let step { overrides[step.id] = override.lines }
        }
        rebuild()
    }

    private struct Info {
        let index: Int
        let id: UUID
        let rect: CGRect
        let start: Date
        let end: Date
    }

    private func rebuild() {
        #if DEBUG
        Perf.measure("rebuild", count: drawing.strokes.count) { rebuildNow() }
        #else
        rebuildNow()
        #endif
    }

    private func rebuildNow() {
        revision += 1
        let strokes = drawing.strokes
        ids = ledger.ids(for: strokes)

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
        #if DEBUG
        let raw = Perf.measure("grouping", count: boxes.count) { StepGrouping.groups(boxes: boxes, gap: max(24, pixelWidth * 0.02)) }
        #else
        let raw = StepGrouping.groups(boxes: boxes, gap: max(24, pixelWidth * 0.02))
        #endif
        let groups = raw
            .map { $0.sorted { (infos[$0].start, $0) < (infos[$1].start, $1) } }
            .sorted { (infos[$0[0]].start, $0[0]) < (infos[$1[0]].start, $1[0]) }

        let alive = Set(ids)
        let hidden = Set(dismissed.filter { !alive.contains($0.key) }.flatMap(\.value)).union(dismissedVoice)
        let usable = segments.filter { !hidden.contains($0) }
        let attached = StepGrouping.assign(segments: usable, times: groups.map { group in group.map { infos[$0].start } })

        let marks: [Step] = groups.enumerated().map { number, group in
            let members = group.map { infos[$0] }
            let spoken = attached.placed[number].map { usable[$0] }
            let rect = members.dropFirst().reduce(members[0].rect) { $0.union($1.rect) }
            let override = overrides[members[0].id]
            return Step(
                id: members[0].id,
                kind: .mark,
                number: 0,
                strokeIDs: members.map(\.id),
                strokeIndexes: members.map(\.index),
                rect: rect,
                start: members.map(\.start).min() ?? members[0].start,
                end: members.map(\.end).max() ?? members[0].end,
                spoken: spoken,
                lines: override ?? spoken.map(\.text),
                edited: override != nil
            )
        }

        let voices: [Step] = VoiceGrouping.groups(attached.unplaced.map { usable[$0] }, markStarts: marks.map(\.start))
            .map { spoken in
                let first = spoken[0]
                let id = voiceIDs[first] ?? UUID()
                voiceIDs[first] = id
                let override = overrides[id]
                return Step(
                    id: id,
                    kind: .voice,
                    number: 0,
                    strokeIDs: [],
                    strokeIndexes: [],
                    rect: nil,
                    start: first.start,
                    end: spoken.map(\.end).max() ?? first.end,
                    spoken: spoken,
                    lines: override ?? spoken.map(\.text),
                    edited: override != nil
                )
            }

        var built = (marks + voices).sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.kind == .mark && b.kind == .voice
        }
        for i in built.indices { built[i].number = i + 1 }

        let replay = built.isEmpty ? nil : ReplayTimeline(strokes: strokes, infos: infos.map { ($0.start, $0.end) }, steps: built)
        timeline = replay
        if let replay, let origin = replay.origin {
            for i in built.indices {
                built[i].time = replay.clock.replay(forReal: max(0, built[i].start.timeIntervalSince(origin)))
            }
        }
        steps = built
        if let selectedID, !built.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
}
