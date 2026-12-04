import Observation
import PencilKit
import QuartzCore
import UIKit

enum ClockLabel {
    static func text(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

struct ReplayClock {
    private struct Span {
        let start: Double
        let end: Double
        let replayStart: Double
    }

    private let spans: [Span]
    private let maxGap: Double
    let total: Double

    init(intervals: [(start: Double, end: Double)], maxGap: Double = 2) {
        self.maxGap = maxGap
        var merged: [(start: Double, end: Double)] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1].end = max(last.end, interval.end)
            } else {
                merged.append(interval)
            }
        }
        var built: [Span] = []
        var cursor = 0.0
        for (n, interval) in merged.enumerated() {
            if n > 0 { cursor += min(maxGap, interval.start - merged[n - 1].end) }
            built.append(Span(start: interval.start, end: interval.end, replayStart: cursor))
            cursor += interval.end - interval.start
        }
        spans = built
        total = cursor
    }

    func replay(forReal real: Double) -> Double {
        guard let i = spans.lastIndex(where: { $0.start <= real }) else { return 0 }
        let span = spans[i]
        if real <= span.end { return span.replayStart + (real - span.start) }
        guard i + 1 < spans.count else { return total }
        let gap = spans[i + 1].start - span.end
        return span.replayStart + (span.end - span.start) + (real - span.end) / gap * min(maxGap, gap)
    }

    func real(forReplay replay: Double) -> Double {
        guard let i = spans.lastIndex(where: { $0.replayStart <= replay }) else { return 0 }
        let span = spans[i]
        let length = span.end - span.start
        if replay <= span.replayStart + length { return span.start + replay - span.replayStart }
        guard i + 1 < spans.count else { return span.end }
        let gap = spans[i + 1].start - span.end
        let compressed = min(maxGap, gap)
        guard compressed > 0 else { return spans[i + 1].start }
        return span.end + (replay - span.replayStart - length) / compressed * gap
    }
}

struct ReplayFrame {
    let completed: [Int]
    let partial: [PKStroke]
    let caption: String?
    let stepID: UUID?
    let speakingStepID: UUID?
}

struct ReplayTimeline {
    private struct Item {
        let stroke: PKStroke
        let start: Double
        let end: Double
    }

    private struct Caption {
        let text: String
        let step: UUID
        let start: Double
        let end: Double
    }

    private static let captionTail = 0.5

    let origin: Date?
    let clock: ReplayClock
    private let items: [Item]
    private let captions: [Caption]
    private let stepStarts: [(id: UUID, offset: Double)]
    private let starts: [Double]

    var total: Double { clock.total }

    init(strokes: [PKStroke], infos: [(start: Date, end: Date)], steps: [Step]) {
        let origin = (infos.map(\.start) + steps.map(\.start) + steps.flatMap { $0.spoken.map(\.start) }).min()
        self.origin = origin
        guard let origin else {
            items = []
            captions = []
            stepStarts = []
            starts = []
            clock = ReplayClock(intervals: [])
            return
        }
        func offset(_ date: Date) -> Double { max(0, date.timeIntervalSince(origin)) }
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let tail = Self.captionTail

        items = strokes.indices
            .sorted { (infos[$0].start, $0) < (infos[$1].start, $1) }
            .map { Item(stroke: strokes[$0], start: offset(infos[$0].start), end: offset(infos[$0].end)) }

        var found: [Caption] = []
        for step in steps {
            if step.edited {
                let lines = step.lines.map(clean).filter { !$0.isEmpty }
                guard !lines.isEmpty else { continue }
                let from = offset(step.spoken.map(\.start).min() ?? step.start)
                let to = offset(step.spoken.map(\.end).max() ?? step.end.addingTimeInterval(2))
                let share = max(0.5, to - from) / Double(lines.count)
                for (i, line) in lines.enumerated() {
                    found.append(Caption(text: line, step: step.id, start: from + share * Double(i), end: from + share * Double(i + 1) + tail))
                }
            } else {
                for (segment, line) in zip(step.spoken, step.lines) where !clean(line).isEmpty {
                    found.append(Caption(text: clean(line), step: step.id, start: offset(segment.start), end: offset(segment.end) + tail))
                }
            }
        }
        captions = found.sorted { $0.start < $1.start }
        stepStarts = steps.map { (id: $0.id, offset: offset($0.start)) }
        starts = stepStarts.map(\.offset)

        let intervals = items.map { (start: $0.start, end: $0.end) } + captions.map { (start: $0.start, end: $0.end) }
        clock = ReplayClock(intervals: intervals)
    }

    var stepTimes: [Double] { starts.map { clock.replay(forReal: $0) } }

    func strokes(at indexes: [Int]) -> [PKStroke] { indexes.map { items[$0].stroke } }

    func replayTime(of date: Date) -> Double {
        guard let origin else { return 0 }
        return clock.replay(forReal: max(0, date.timeIntervalSince(origin)))
    }

    func replayTime(ofStep id: UUID) -> Double? {
        stepStarts.first { $0.id == id }.map { clock.replay(forReal: $0.offset) }
    }

    func frame(at replay: Double) -> ReplayFrame {
        let real = clock.real(forReplay: replay)
        var completed: [Int] = []
        var partial: [PKStroke] = []
        for (i, item) in items.enumerated() {
            if item.end <= real {
                completed.append(i)
            } else if item.start <= real, let cut = Self.slice(item.stroke, upTo: real - item.start) {
                partial.append(cut)
            }
        }
        let spoken = captions.last { $0.start <= real && real <= $0.end }
        return ReplayFrame(
            completed: completed,
            partial: partial,
            caption: spoken?.text,
            stepID: (stepStarts.last { $0.offset <= real } ?? stepStarts.first)?.id,
            speakingStepID: spoken?.step
        )
    }

    private static func slice(_ stroke: PKStroke, upTo offset: Double) -> PKStroke? {
        let points = stroke.path.filter { $0.timeOffset <= offset }
        guard !points.isEmpty else { return nil }
        let path = PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate)
        return PKStroke(ink: stroke.ink, path: path, transform: stroke.transform, mask: stroke.mask)
    }
}

@MainActor
private final class DisplayLinkTarget: NSObject {
    var onTick: ((CADisplayLink) -> Void)?

    @objc func tick(_ link: CADisplayLink) { onTick?(link) }
}

@MainActor
@Observable
final class ReplayModel {
    enum Mode { case off, playing, held }

    private(set) var mode: Mode = .off
    private(set) var playhead: Double = 0
    private(set) var total: Double = 0
    private(set) var available = false
    private(set) var caption: String?
    private(set) var currentStepID: UUID?
    private(set) var speakingStepID: UUID?
    private(set) var ticks: [Double] = []
    private(set) var finishes = 0

    @ObservationIgnored weak var canvas: CanvasModel?
    @ObservationIgnored private var timeline: ReplayTimeline?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private let target = DisplayLinkTarget()
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var resumeAfterScrub = false

    func load(_ timeline: ReplayTimeline?) {
        self.timeline = timeline
        total = timeline?.total ?? 0
        ticks = timeline?.stepTimes ?? []
        available = timeline != nil
        playhead = min(playhead, total)
        if timeline == nil { stop() } else if mode != .off { render() }
    }

    func toggle() {
        if mode == .playing { pause() } else { play() }
    }

    func pause() {
        stopLink()
        guard mode == .playing else { return }
        mode = .held
    }

    func play() {
        guard timeline != nil else { return }
        canvas?.zoom.followPaused = false
        if mode == .off || playhead >= total - 0.001 { playhead = 0 }
        enter()
        mode = .playing
        startLink()
        render()
    }

    func stop() {
        stopLink()
        guard mode != .off else { return }
        mode = .off
        caption = nil
        currentStepID = nil
        speakingStepID = nil
        canvas?.endReplay()
    }

    func seek(to seconds: Double) {
        guard timeline != nil else { return }
        enter()
        if mode == .off { mode = .held }
        playhead = min(max(0, seconds), total)
        render()
    }

    func seek(toStep id: UUID) {
        guard let seconds = timeline?.replayTime(ofStep: id) else { return }
        canvas?.zoom.followPaused = false
        seek(to: seconds)
    }

    func scrub(began: Bool) {
        if began {
            resumeAfterScrub = mode == .playing
            stopLink()
            enter()
            mode = .held
        } else if resumeAfterScrub {
            resumeAfterScrub = false
            if playhead >= total - 0.001 {
                stop()
                finishes += 1
                return
            }
            mode = .playing
            startLink()
        }
    }

    private func enter() {
        if mode == .off { canvas?.beginReplay() }
    }

    private func startLink() {
        stopLink()
        lastTick = CACurrentMediaTime()
        target.onTick = { [weak self] link in self?.tick(link) }
        let created = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
        created.add(to: .main, forMode: .common)
        link = created
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    private func tick(_ link: CADisplayLink) {
        let delta = min(0.1, max(0, link.timestamp - lastTick))
        lastTick = link.timestamp
        advance(by: delta)
    }

    private func advance(by delta: Double) {
        playhead = min(total, playhead + delta)
        render()
        if playhead >= total {
            stop()
            playhead = 0
            finishes += 1
        }
    }

    #if DEBUG
    static func verify() {
        func playing() -> ReplayModel {
            let model = ReplayModel()
            model.total = 1
            model.mode = .playing
            return model
        }
        let ended = playing()
        ended.advance(by: 0.5)
        assert(ended.finishes == 0 && ended.mode == .playing, "Replay mid-way has not finished")
        ended.advance(by: 0.6)
        assert(ended.finishes == 1 && ended.mode == .off && ended.playhead == 0, "Replay reaching the end signals once and resets")
        let paused = playing()
        paused.advance(by: 0.4)
        paused.pause()
        assert(paused.finishes == 0 && paused.mode == .held, "Pause is not an end")
        let stopped = playing()
        stopped.stop()
        assert(stopped.finishes == 0 && stopped.mode == .off, "Stop is not an end")
        let scrubbed = playing()
        scrubbed.scrub(began: true)
        scrubbed.playhead = 0.4
        scrubbed.scrub(began: false)
        assert(scrubbed.finishes == 0 && scrubbed.mode == .playing, "A scrub released before the end keeps playing")
        scrubbed.scrub(began: true)
        scrubbed.playhead = 1
        scrubbed.scrub(began: false)
        assert(scrubbed.finishes == 1 && scrubbed.mode == .off, "A scrub released at the end signals")
    }
    #endif

    private func render() {
        guard let timeline else { return }
        let frame = timeline.frame(at: playhead)
        canvas?.showReplay(frame, in: timeline)
        if frame.caption != caption { caption = frame.caption }
        if frame.stepID != currentStepID { currentStepID = frame.stepID }
        if frame.speakingStepID != speakingStepID { speakingStepID = frame.speakingStepID }
    }
}
