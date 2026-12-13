import Foundation
@testable import RedlineT3

enum Fixture {
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4])
    static let image = T3Image(name: "review.png", mimeType: "image/png", bytes: png)

    static func element(_ id: String, _ text: String, y: Double) -> T3CaptureElement {
        T3CaptureElement(id: id, selector: "[data-section=\"\(id)\"]", role: "region", text: text, x: 40, y: y, w: 520, h: 120)
    }

    static func capture(_ revision: String, id: String = "trail", width: Int = 600, height: Int = 400, scale: Double = 1,
                        _ elements: [T3CaptureElement]) -> T3Capture {
        T3Capture(captureId: id, revision: revision, width: width, height: height, scale: scale, elements: elements)
    }

    static let v12 = capture("12", [element("notes", "Trail notes", y: 20), element("map", "Trail map", y: 160)])
    static let v13Moved = capture("13", [element("map", "Trail map", y: 20), element("notes", "Trail notes", y: 160)])
    static let v13Split = capture("13", [
        element("access", "Access notes", y: 20), element("safety", "Safety notes", y: 90), element("map", "Trail map", y: 160),
    ])

    static let mapTarget = T3Target(markId: "m1", elementId: "map", captureId: "trail", revision: "12", label: "Trail map")
    static let notesTarget = T3Target(markId: "m2", elementId: "notes", captureId: "trail", revision: "12", label: "Trail notes")

    static func draft(_ nonce: String, capture: T3Capture? = nil, targets: [T3Target] = [], move: (String, String)? = nil) -> T3ReviewDraft {
        T3ReviewDraft(nonce: nonce, image: image, imageWidth: 600, imageHeight: 400, transcript: ["Move this above that."],
                      capture: capture, targets: targets, move: move.map { (source: $0.0, destination: $0.1) })
    }

    static func mapped(_ nonce: String) -> T3ReviewDraft {
        draft(nonce, capture: v12, targets: [mapTarget, notesTarget], move: ("Trail map", "Trail notes"))
    }

    static func fenced(_ capture: T3Capture) -> String {
        let json = String(decoding: try! JSONEncoder().encode(capture), as: UTF8.self)
        return "```\(T3Capture.fence)\n\(json)\n```"
    }
}
