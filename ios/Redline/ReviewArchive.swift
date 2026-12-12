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
    var strokeIds: [String]?
}

@MainActor
enum ReviewArchive {
    private static var cache: [String: StepsModel] = [:]
    private static let log = Logger(subsystem: "dev.tevci.redline", category: "archive")
    private static let drawingName = "drawing.pkdrawing"
    private static let recordName = "review.json"

    private static func base(_ name: String) -> URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: name, directoryHint: .isDirectory)
    }

    private static var root: URL? { base("reviews") }
    private static var draftsRoot: URL? { base("drafts") }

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
        removeDraft(id)
    }

    static func draftIDs() -> Set<String> {
        guard let draftsRoot,
              let names = try? FileManager.default.contentsOfDirectory(atPath: draftsRoot.path(percentEncoded: false))
        else { return [] }
        return Set(names.filter(isValid))
    }

    @discardableResult
    static func saveDraft(_ model: StepsModel, for id: String) -> Bool {
        guard isValid(id), let draftsRoot else { return false }
        let record = model.record()
        guard !model.drawing.strokes.isEmpty || !record.segments.isEmpty else {
            removeDraft(id)
            return false
        }
        do {
            try write(model, for: id, in: draftsRoot)
            return true
        } catch {
            log.error("Couldn\u{2019}t save the draft: \(error.localizedDescription)")
            return false
        }
    }

    static func restoreDraft(into model: StepsModel, for id: String) -> Bool {
        guard isValid(id), let draftsRoot, let saved = load(id, in: draftsRoot) else { return false }
        model.restore(saved.record, drawing: saved.drawing)
        return true
    }

    static func draftStamp(_ id: String) -> Date? {
        guard isValid(id), let draftsRoot else { return nil }
        let file = draftsRoot.appending(path: id, directoryHint: .isDirectory).appending(path: drawingName)
        return (try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false)))?[.modificationDate] as? Date
    }

    static func draftDrawing(_ id: String) -> PKDrawing? {
        guard isValid(id), let draftsRoot else { return nil }
        let file = draftsRoot.appending(path: id, directoryHint: .isDirectory).appending(path: drawingName)
        return (try? Data(contentsOf: file)).flatMap { try? PKDrawing(data: $0) }
    }

    static func removeDraft(_ id: String) {
        guard isValid(id), let draftsRoot else { return }
        try? FileManager.default.removeItem(at: draftsRoot.appending(path: id, directoryHint: .isDirectory))
    }

    static func prune(keeping live: Set<String>) {
        cache = cache.filter { live.contains($0.key) }
        for name in draftIDs() where !live.contains(name) { removeDraft(name) }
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
