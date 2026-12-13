import Foundation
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
    var strokeIds: [String]?
}

@MainActor
enum ReviewArchive {
    private static let drawingName = "drawing.pkdrawing"
    private static let recordName = "review.json"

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

    private static func load(_ id: String, in root: URL) -> (record: ReviewRecord, drawing: PKDrawing)? {
        let folder = root.appending(path: id, directoryHint: .isDirectory)
        guard let data = try? Data(contentsOf: folder.appending(path: drawingName)),
              let json = try? Data(contentsOf: folder.appending(path: recordName)),
              let record = try? JSONDecoder().decode(ReviewRecord.self, from: json),
              record.version == ReviewRecord.current,
              let drawing = try? PKDrawing(data: data)
        else { return nil }
        return (record, drawing)
    }

    private static func read(_ id: String, in root: URL) -> StepsModel? {
        guard let saved = load(id, in: root) else { return nil }
        let model = StepsModel()
        model.restore(saved.record, drawing: saved.drawing)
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
        let pair = StepsModel()
        pair.configure(pixelWidth: 2200)
        pair.update(
            drawing: PKDrawing(strokes: [line(100, at: now), line(600, at: now.addingTimeInterval(2))]),
            speech: [SpokenSegment(text: "Move this above that.", start: now, end: now.addingTimeInterval(2.5))]
        )
        let map = PageElement(selector: "#map", role: "heading", text: "Trail map", rect: Rect(x: 76, y: 190, w: 420, h: 20))
        let notes = PageElement(selector: "#notes", role: "heading", text: "Trail notes", rect: Rect(x: 76, y: 1190, w: 420, h: 20))
        guard pair.steps.count == 2, let a = pair.steps.first, let b = pair.steps.last,
              let first = a.rect, let second = b.rect else { assertionFailure("Two separate marks"); return }
        let targets = [a.id: map, b.id: notes]
        assert(PageElement.match(first, scale: 2, in: [map, notes]) == map)
        assert(PageElement.match(second, scale: 2, in: [map, notes]) == notes)
        assert(PageElement.match(first, scale: 2, in: [map, map]) == nil)
        assert(WaveMove.match(pair.steps, targets: [:]) == nil)
        assert(WaveMove.match(pair.steps, targets: [a.id: map, b.id: map]) == nil)
        guard let move = WaveMove.match(pair.steps, targets: targets) else { assertionFailure("Unresolved move"); return }
        assert(move.sentence == "Move Trail map above Trail notes")
        pair.setLines([move.reversed.sentence], for: move.owner)
        assert(WaveMove.match(pair.steps, targets: targets) == move.reversed)
        assert(pair.plan().steps.flatMap(\.speech) == ["Move Trail notes above Trail map"])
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
        assert(back.record().strokeIds == model.record().strokeIds, "Archived stroke ids must match")
        assert(back.steps.map(\.rect) == model.steps.map(\.rect), "Archived targets must still match the ink")
    }
    #endif
}
