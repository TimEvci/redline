#if DEBUG
import Foundation
import OSLog
import PencilKit
import QuartzCore

enum StressFixture {
    struct Output {
        let strokes: [PKStroke]
        let speech: [SpokenSegment]
    }

    static func make(count: Int, size: CGSize, end: Date, stroke: ([CGPoint], Date) -> PKStroke) -> Output {
        let columns = max(1, Int(Double(count).squareRoot().rounded(.up)))
        let rows = max(1, (count + columns - 1) / columns)
        let cell = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
        let first = end.addingTimeInterval(-1.5 * Double(count - 1))
        var strokes: [PKStroke] = []
        var times: [Date] = []
        for i in 0..<count {
            let column = i % columns
            let row = i / columns
            let x = cell.width * (CGFloat(column) + 0.3)
            let y = cell.height * (CGFloat(row) + 0.2 + 0.6 * CGFloat(column) / CGFloat(columns))
            let points = (0...8).map { t in
                CGPoint(x: x + cell.width * 0.25 * CGFloat(t) / 8, y: y + cell.height * 0.08 * CGFloat(t) / 8)
            }
            let created = first.addingTimeInterval(1.5 * Double(i))
            times.append(created)
            strokes.append(stroke(points, created))
        }
        var speech: [SpokenSegment] = []
        let attached = min(32, count)
        for n in 0..<attached {
            let at = times[n * count / attached].addingTimeInterval(0.2)
            let text = n == 0 ? longTranscript : "Step \(n + 1): make this tighter and align it with the grid"
            speech.append(SpokenSegment(text: text, start: at, end: at.addingTimeInterval(1)))
        }
        for n in 0..<8 {
            let at = end.addingTimeInterval(5 + Double(n) * 6)
            speech.append(SpokenSegment(text: "Voice only note \(n + 1) about the overall flow", start: at, end: at.addingTimeInterval(1)))
        }
        return Output(strokes: strokes, speech: speech)
    }

    static let longTranscript: String = {
        let words = "The onboarding header supercalifragilisticexpialidocious-ly-long-identifier-with-no-breaks feels heavy and the spacing between the scan button and the copy button should match the four point grid"
        var text = ""
        while text.count < 2000 { text += (text.isEmpty ? "" : " ") + words }
        return String(text.prefix(2000))
    }()
}

@MainActor
enum Trace {
    private static let signposter = OSSignposter(subsystem: "dev.tevci.redline", category: "trace")
    private static let log = Logger(subsystem: "dev.tevci.redline", category: "trace")
    private static var open: [String: (OSSignpostIntervalState, ContinuousClock.Instant)] = [:]
    private static var once: Set<String> = []
    private static var counts: [String: Int] = [:]

    static let launch: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return .now }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }()

    static func begin(_ name: String) {
        open[name] = (signposter.beginInterval("trace", id: signposter.makeSignpostID(), "\(name, privacy: .public)"), .now)
    }

    static func end(_ name: String, _ detail: String = "") {
        guard let (state, start) = open.removeValue(forKey: name) else { return }
        signposter.endInterval("trace", state)
        let ms = (ContinuousClock.now - start) / .milliseconds(1)
        log.notice("trace \(name, privacy: .public) \(ms, format: .fixed(precision: 1))ms \(detail, privacy: .public)")
    }

    static func sinceLaunch(_ name: String) {
        guard once.insert(name).inserted else { return }
        let ms = Date.now.timeIntervalSince(launch) * 1000
        signposter.emitEvent("launch", "\(name, privacy: .public)")
        log.notice("trace \(name, privacy: .public) \(ms, format: .fixed(precision: 1))ms since launch")
    }

    static func bump(_ name: String) { counts[name, default: 0] += 1 }

    static func flush(_ label: String) {
        guard !counts.isEmpty else { return }
        let text = counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        log.notice("trace \(label, privacy: .public) \(text, privacy: .public)")
        counts = [:]
    }
}

@MainActor
final class FrameMeter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var frames = 0
    private var hitches = 0
    private var worst: CFTimeInterval = 0

    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        guard last > 0 else { return }
        let delta = link.timestamp - last
        frames += 1
        worst = max(worst, delta)
        if delta > (link.targetTimestamp - link.timestamp) * 1.5 + 0.004 { hitches += 1 }
    }

    func stop(_ label: String) {
        link?.invalidate()
        link = nil
        Logger(subsystem: "dev.tevci.redline", category: "trace").notice("trace \(label, privacy: .public) frames=\(self.frames) hitches=\(self.hitches) worst=\(self.worst * 1000, format: .fixed(precision: 1))ms")
    }
}

enum Perf {
    private static let log = Logger(subsystem: "dev.tevci.redline", category: "perf")

    static func measure<T>(_ label: String, count: Int, _ work: () -> T) -> T {
        let start = ContinuousClock.now
        let result = work()
        let ms = (ContinuousClock.now - start) / .milliseconds(1)
        if count >= 50 { log.notice("\(label, privacy: .public) n=\(count) \(ms, format: .fixed(precision: 2))ms") }
        return result
    }

    @MainActor private static var counts: [String: Int] = [:]

    @MainActor static func count(_ label: String) {
        counts[label, default: 0] += 1
        log.notice("\(label, privacy: .public) total=\(counts[label, default: 0])")
    }
}
#endif
