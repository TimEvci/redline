import Foundation

struct Size: Codable, Hashable, Sendable {
    let w: Double
    let h: Double
}

struct Rect: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct Item: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let note: String
    let createdAt: String
    let status: String
    let imageSize: Size
    let imageUrl: String
    let annotatedUrl: String?
    let reviewedAt: String?
    var project: String? = nil
    var agent: String? = nil
    var branch: String? = nil
    var link: String? = nil
    var kind: String? = nil
    var pages: Int? = nil
    var thumbUrl: String? = nil
    var hasElements: Bool? = nil

    var isDone: Bool { status == "done" }

    var isDocument: Bool { kind == "document" || imageSize.h / max(1, imageSize.w) > 1.6 }

    var date: Date? { IsoDate.parse(createdAt) }

    var reviewedDate: Date? { reviewedAt.flatMap(IsoDate.parse) }

    var displayDate: Date? { isDone ? (reviewedDate ?? date) : date }
}

struct Stroke: Codable, Sendable {
    let id: String
    let tool: String
    let color: String
    let width: Double
    let bbox: Rect
    let createdAt: String?
}

struct SpeechSegment: Codable, Hashable, Sendable {
    let text: String
    let start: String
    let end: String
}

struct ReviewBody: Codable, Sendable {
    let annotatedPng: String
    let imageSize: Size
    let canvasSize: Size
    let strokes: [Stroke]
    let speech: [SpeechSegment]?
    let steps: [StepBody]?
}

enum IsoDate {
    static func parse(_ s: String) -> Date? {
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let d = try? fractional.parse(s) { return d }
        return try? Date.ISO8601FormatStyle().parse(s)
    }

    static func string(_ d: Date) -> String {
        d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

struct ApiError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Plain {
    static func message(_ error: Error) -> String {
        if let e = error as? ApiError { return e.message }
        return error.localizedDescription
    }
}
