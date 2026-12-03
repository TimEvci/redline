import Foundation
import OSLog
import PencilKit

struct ReviewRecord: Codable {
    static let current = 1

    struct Segment: Codable {
        let text: String
        let start: Double
        let end: Double
    }

    struct Override: Codable {
        let stroke: Int?
        let segmentStart: Double?
        let lines: [String]
    }

    let version: Int
    var itemId = ""
    let sentAt: Double
    let pixelWidth: Double
    let segments: [Segment]
    let overrides: [Override]
}

@MainActor
enum ReviewArchive {
    private static var cache: [String: StepsModel] = [:]
    private static let log = Logger(subsystem: "dev.tevci.redline", category: "archive")
    private static let drawingName = "drawing.pkdrawing"
    private static let recordName = "review.json"

    private static var root: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "reviews", directoryHint: .isDirectory)
    }

    static func isValid(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil
    }

    static func save(_ model: StepsModel, for id: String) {
        guard isValid(id), let root else { return }
        cache[id] = model
        do {
            try write(model, for: id, in: root)
        } catch {
            log.error("Couldn't archive the review: \(error.localizedDescription)")
        }
    }

    static func model(for id: String) -> StepsModel? {
        if let cached = cache[id] { return cached }
        guard isValid(id), let root, let model = read(id, in: root) else { return nil }
        cache[id] = model
        return model
    }

    static func remove(_ id: String) {
        cache[id] = nil
        guard isValid(id), let root else { return }
        try? FileManager.default.removeItem(at: root.appending(path: id, directoryHint: .isDirectory))
    }

    static func prune(keeping live: Set<String>) {
        cache = cache.filter { live.contains($0.key) }
        guard let root, let names = try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false)) else { return }
        for name in names where !live.contains(name) {
            try? FileManager.default.removeItem(at: root.appending(path: name, directoryHint: .isDirectory))
        }
    }

    private static func write(_ model: StepsModel, for id: String, in root: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        var record = model.record()
        record.itemId = id
        let temp = root.appending(path: ".\(id)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temp) }
        try model.drawing.dataRepresentation().write(to: temp.appending(path: drawingName), options: .atomic)
        try JSONEncoder().encode(record).write(to: temp.appending(path: recordName), options: .atomic)
        let target = root.appending(path: id, directoryHint: .isDirectory)
        if files.fileExists(atPath: target.path(percentEncoded: false)) { try files.removeItem(at: target) }
        try files.moveItem(at: temp, to: target)
    }

    private static func read(_ id: String, in root: URL) -> StepsModel? {
        let folder = root.appending(path: id, directoryHint: .isDirectory)
        guard let data = try? Data(contentsOf: folder.appending(path: drawingName)),
              let json = try? Data(contentsOf: folder.appending(path: recordName)),
              let record = try? JSONDecoder().decode(ReviewRecord.self, from: json),
              record.version == ReviewRecord.current,
              let drawing = try? PKDrawing(data: data)
        else { return nil }
        let model = StepsModel()
        model.restore(record, drawing: drawing)
        return model
    }

    #if DEBUG
    static func verify() {
        func line(_ y: CGFloat, at created: Date) -> PKStroke {
            let points = (0...10).map { i in
                PKStrokePoint(
                    location: CGPoint(x: 40 + CGFloat(i) * 20, y: y),
                    timeOffset: Double(i) * 0.03,
                    size: CGSize(width: 4, height: 4),
                    opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                )
            }
            return PKStroke(ink: PKInk(.pen), path: PKStrokePath(controlPoints: points, creationDate: created))
        }
        let now = Date(timeIntervalSinceReferenceDate: 786_400_000.25)
        let drawing = PKDrawing(strokes: [line(100, at: now), line(600, at: now.addingTimeInterval(20))])
        let speech = [
            SpokenSegment(text: "Make this thicker", start: now.addingTimeInterval(-0.5), end: now.addingTimeInterval(1.5)),
            SpokenSegment(text: "Move this down", start: now.addingTimeInterval(19.5), end: now.addingTimeInterval(21)),
            SpokenSegment(text: "Check the footer", start: now.addingTimeInterval(40), end: now.addingTimeInterval(42)),
        ]
        let model = StepsModel()
        model.configure(pixelWidth: 1100)
        model.update(drawing: drawing, speech: speech)
        if let first = model.steps.first { model.setLines(["new words"], for: first.id) }
        let root = FileManager.default.temporaryDirectory.appending(path: "archive-verify-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        guard (try? write(model, for: "verify", in: root)) != nil, let back = read("verify", in: root) else {
            assertionFailure("The review archive must round trip")
            return
        }
        assert(back.steps.count == model.steps.count, "Archived step count must match")
        assert(back.steps.map(\.words) == model.steps.map(\.words), "Archived words must match")
        assert(back.timeline?.total == model.timeline?.total, "Archived replay length must match")
    }
    #endif
}
