#if DEBUG
import Foundation
import OSLog
import PencilKit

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
