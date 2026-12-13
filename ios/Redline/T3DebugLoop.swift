#if DEBUG
import SwiftUI
import UIKit

@MainActor
enum T3DebugLoop {
    static let key = "RedlineDebugRevision"
    static let threadId = "fixture-thread"
    static let destination = "Sample project \u{203A} Trail page"

    static let reply = """
        **Moved the trail map** above the trail notes, as you circled.

        - `Overview` stays first
        - *Packing list* stays last
        - The page number now reads **02**
        """

    static var enabled: Bool { UserDefaults.standard.object(forKey: key) != nil }

    static let label = T3AssetLabel.tool("juniper_preview.png", index: 0)

    static func target() -> T3ReviewTarget {
        T3ReviewTarget(image: page(round: 0), title: label,
                       source: T3ReviewSource(threadId: threadId, itemId: "tool:\(threadId):shot:0", label: label))
    }

    static func configure(_ model: T3SendModel, device: T3DeviceLink) {
        let round = model.source?.round ?? 1
        let run = "fixture-run-\(round)"
        let item = T3ContentItem(id: "tool:\(threadId):revision-\(round):0", kind: .image, title: label, fromAgent: true,
                                 position: 10 + round, source: .toolImage(threadId: threadId, itemId: "revision-\(round)", index: 0), runId: run)
        model.debugDestination = destination
        model.debugRun = (T3Sent(threadId: threadId, messageId: "fixture-msg-\(round)", runId: run, status: "running"),
                          T3Outcome(status: "completed", reply: reply))
        let late = UserDefaults.standard.string(forKey: key) == "late"
        let visibleAt = late ? 3 : 2
        if late { model.debugDelays = [.zero, .seconds(1)] }
        var reads = 0
        model.debugReader = { [device] _ in
            reads += 1
            try await Task.sleep(for: .milliseconds(400))
            let items = reads < visibleAt ? [] : [item]
            let content = T3ThreadContent(threadId: threadId, title: "Trail page", updatedAt: "fixture-\(reads)", items: items, skipped: 0)
            if reads >= visibleAt { device.debugStore(content, image: page(round: round), for: item) }
            return content
        }
    }

    static let rows = ["Overview", "Trail notes", "Trail map", "Packing list"]
    static let size = CGSize(width: 1200, height: 900)
    static let header: CGFloat = 470

    static func order(round: Int) -> [String] {
        round == 0 ? rows : ["Overview", "Trail map", "Trail notes", "Packing list"]
    }

    static func rowRect(_ name: String, round: Int) -> CGRect {
        let height = (size.height - header) / CGFloat(rows.count)
        let index = order(round: round).firstIndex(of: name) ?? 0
        return CGRect(x: 0, y: header + CGFloat(index) * height, width: size.width, height: height)
    }

    static func labelRect(_ name: String, round: Int) -> CGRect {
        let row = rowRect(name, round: round)
        let width = (name as NSString).size(withAttributes: [.font: rowFont]).width
        return CGRect(x: 200, y: row.midY - 30, width: width, height: 60)
    }

    static func marks(in canvas: CGSize) -> (circle: CGRect, under: (CGPoint, CGPoint)) {
        let sx = canvas.width / size.width, sy = canvas.height / size.height
        let moved = labelRect(rows[2], round: 0).insetBy(dx: -36, dy: -14)
        let target = labelRect(rows[1], round: 0)
        return (CGRect(x: moved.minX * sx, y: moved.minY * sy, width: moved.width * sx, height: moved.height * sy),
                (CGPoint(x: (target.minX - 6) * sx, y: (target.maxY + 4) * sy), CGPoint(x: (target.maxX + 6) * sx, y: (target.maxY + 4) * sy)))
    }

    static func separateMarks(in canvas: CGSize) -> (circle: CGRect, cross: CGRect) {
        let sx = canvas.width / size.width, sy = canvas.height / size.height
        let title = NSString(string: "Juniper Ridge").size(withAttributes: [.font: titleFont])
        let circle = CGRect(x: 70, y: 82, width: title.width, height: title.height).insetBy(dx: -30, dy: -6)
        let cross = labelRect(rows[1], round: 0).insetBy(dx: -8, dy: 0)
        func scaled(_ r: CGRect) -> CGRect { CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy) }
        return (scaled(circle), scaled(cross))
    }

    private static var titleFont: UIFont { PadFont.ui(.display, weight: 800, points: 112, type: .large) }

    private static var rowFont: UIFont { PadFont.ui(.display, weight: 480, points: 46, type: .large) }

    static func page(round: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let band = CGRect(x: 0, y: 0, width: size.width, height: header)
            let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [FixtureInk.skyTop.cgColor, FixtureInk.skyLow.cgColor] as CFArray, locations: [0, 1])
            cg.saveGState()
            cg.clip(to: band)
            if let sky { cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: header), options: []) }
            FixtureInk.sun.setFill()
            UIBezierPath(ovalIn: CGRect(x: 880, y: 110, width: 190, height: 190)).fill()
            ridge([(0, 300), (160, 250), (300, 200), (430, 245), (560, 175), (700, 230), (820, 150), (950, 215), (1080, 135), (1200, 190)], base: header, color: FixtureInk.haze)
            ridge([(0, 270), (200, 330), (380, 255), (540, 320), (720, 240), (900, 300), (1060, 225), (1200, 260)], base: header, color: FixtureInk.sage)
            ridge([(0, 340), (240, 390), (470, 330), (680, 385), (900, 330), (1200, 300)], base: header, color: FixtureInk.pine)
            ridge([(0, 400), (300, 430), (620, 405), (900, 380), (1200, 360)], base: header, color: FixtureInk.forest)
            FixtureInk.forest.setFill()
            for i in 0..<46 {
                let x = CGFloat(i) * 27 + CGFloat((i * 37) % 11)
                let base = 430 - x * 0.06
                let h = CGFloat(26 + (i * 53) % 30)
                let tree = UIBezierPath()
                tree.move(to: CGPoint(x: x, y: base - h))
                tree.addLine(to: CGPoint(x: x + 9, y: base))
                tree.addLine(to: CGPoint(x: x - 9, y: base))
                tree.close()
                tree.fill()
            }
            cg.restoreGState()
            let small = PadFont.ui(.label, weight: 700, points: 22, type: .large)
            let tracked: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: FixtureInk.ink, .kern: 5]
            NSString(string: "FIELD GUIDE  /  0\(round + 1)").draw(at: CGPoint(x: 80, y: 52), withAttributes: tracked)
            NSString(string: "TRAIL CODE  BSTWM").draw(at: CGPoint(x: 820, y: 52), withAttributes: tracked)
            NSString(string: "Juniper Ridge").draw(at: CGPoint(x: 70, y: 82), withAttributes: [
                .font: titleFont, .foregroundColor: FixtureInk.ink])
            FixtureInk.paper.setFill()
            cg.fill(CGRect(x: 0, y: header, width: size.width, height: size.height - header))
            let symbols = ["Overview": "mountain.2", "Trail notes": "list.bullet.rectangle", "Trail map": "map", "Packing list": "backpack"]
            for name in order(round: round) {
                let row = rowRect(name, round: round)
                if name != order(round: round).last {
                    FixtureInk.rule.setFill()
                    cg.fill(CGRect(x: 80, y: row.maxY - 1, width: size.width - 160, height: 2))
                }
                FixtureInk.badge.setFill()
                UIBezierPath(ovalIn: CGRect(x: 80, y: row.midY - 40, width: 80, height: 80)).fill()
                let config = UIImage.SymbolConfiguration(pointSize: 32, weight: .regular)
                if let icon = UIImage(systemName: symbols[name] ?? "circle", withConfiguration: config)?.withTintColor(FixtureInk.ink, renderingMode: .alwaysOriginal) {
                    icon.draw(at: CGPoint(x: 120 - icon.size.width / 2, y: row.midY - icon.size.height / 2))
                }
                let label = labelRect(name, round: round)
                NSString(string: name).draw(at: CGPoint(x: label.minX, y: row.midY - rowFont.lineHeight / 2), withAttributes: [.font: rowFont, .foregroundColor: FixtureInk.ink])
                if let chevron = UIImage(systemName: "chevron.right", withConfiguration: config)?.withTintColor(FixtureInk.ink, renderingMode: .alwaysOriginal) {
                    chevron.draw(at: CGPoint(x: 1110 - chevron.size.width / 2, y: row.midY - chevron.size.height / 2))
                }
            }
        }
    }

    private static func ridge(_ points: [(CGFloat, CGFloat)], base: CGFloat, color: UIColor) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: base))
        for (x, y) in points { path.addLine(to: CGPoint(x: x, y: y)) }
        path.addLine(to: CGPoint(x: size.width, y: base))
        path.close()
        color.setFill()
        path.fill()
    }
}
#endif
