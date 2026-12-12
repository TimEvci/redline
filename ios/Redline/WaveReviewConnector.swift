import SwiftUI

enum WaveSpace {
    static let name = "waveReview"
}

enum WaveRoute {
    static func points(from target: CGPoint, to phrase: CGPoint, avoiding avoid: [CGRect], bounds: CGRect, gutters: [CGFloat]) -> [CGPoint]? {
        let blocked = avoid.filter { !$0.isNull && !$0.isEmpty }.map { $0.insetBy(dx: -8, dy: -8) }
        for x in gutters {
            guard x >= bounds.minX, x <= bounds.maxX else { continue }
            let route = simplify([target, CGPoint(x: x, y: target.y), CGPoint(x: x, y: phrase.y), phrase])
            let clear = zip(route, route.dropFirst()).allSatisfy { a, b in
                let segment = CGRect(x: min(a.x, b.x) - 1, y: min(a.y, b.y) - 1, width: abs(a.x - b.x) + 2, height: abs(a.y - b.y) + 2)
                return bounds.contains(a) && bounds.contains(b) && !blocked.contains { $0.intersects(segment) }
            }
            if clear { return route }
        }
        return nil
    }

    static func side(target: CGPoint, gutter: CGFloat? = nil, phrase: CGPoint, avoiding avoid: [CGRect], bounds: CGRect) -> [CGPoint]? {
        guard phrase.x > target.x + 16 else { return nil }
        let mid = gutter ?? ((target.x + phrase.x) / 2).rounded()
        return points(from: target, to: phrase, avoiding: avoid, bounds: bounds, gutters: [mid, phrase.x - 14, target.x + 14])
    }

    static func panel(target: CGPoint, phrase: CGPoint, avoiding avoid: [CGRect], bounds: CGRect) -> [CGPoint]? {
        guard phrase.y > target.y + 16 else { return nil }
        let edge = bounds.maxX - 12
        return points(from: target, to: phrase, avoiding: avoid, bounds: bounds, gutters: [edge, phrase.x + 18, target.x])
    }

    private static func simplify(_ points: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for point in points where out.last.map({ abs($0.x - point.x) > 0.5 || abs($0.y - point.y) > 0.5 }) ?? true {
            out.append(point)
        }
        return out
    }

    static func path(_ points: [CGPoint], radius: CGFloat = 14) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let a = points[i - 1], corner = points[i], b = points[i + 1]
            let r = min(radius, hypot(corner.x - a.x, corner.y - a.y) / 2, hypot(b.x - corner.x, b.y - corner.y) / 2)
            path.addLine(to: toward(corner, a, r))
            path.addQuadCurve(to: toward(corner, b, r), control: corner)
        }
        if let last = points.last { path.addLine(to: last) }
        return path
    }

    private static func toward(_ from: CGPoint, _ to: CGPoint, _ distance: CGFloat) -> CGPoint {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 0 else { return from }
        return CGPoint(x: from.x + (to.x - from.x) / length * distance, y: from.y + (to.y - from.y) / length * distance)
    }

    #if DEBUG
    static func verify() {
        let bounds = CGRect(x: 0, y: 0, width: 1194, height: 834)
        let wave = CGRect(x: 840, y: 470, width: 320, height: 150)
        func crosses(_ route: [CGPoint], _ rect: CGRect) -> Bool {
            zip(route, route.dropFirst()).contains { a, b in
                rect.intersects(CGRect(x: min(a.x, b.x) - 1, y: min(a.y, b.y) - 1, width: abs(a.x - b.x) + 2, height: abs(a.y - b.y) + 2))
            }
        }
        let below = side(target: CGPoint(x: 794, y: 560), phrase: CGPoint(x: 850, y: 420), avoiding: [wave], bounds: bounds)
        assert(below.map { !crosses($0, wave) } == true, "A target level with the wave routes around it, never through it")
        assert(below?.first == CGPoint(x: 794, y: 560) && below?.last == CGPoint(x: 850, y: 420), "The route starts at the target and ends at the phrase")
        let blocked = side(target: CGPoint(x: 794, y: 560), phrase: CGPoint(x: 1000, y: 560), avoiding: [CGRect(x: 780, y: 300, width: 400, height: 400)], bounds: bounds)
        assert(blocked == nil, "With no clear gutter the connector is hidden instead of crossing the wave")
        let compact = CGRect(x: 0, y: 0, width: 390, height: 844)
        let low = panel(target: CGPoint(x: 370, y: 300), phrase: CGPoint(x: 260, y: 700), avoiding: [CGRect(x: 120, y: 560, width: 200, height: 44)], bounds: compact)
        assert(low.map { !crosses($0, CGRect(x: 120, y: 560, width: 200, height: 44)) } == true, "The compact route runs down the trailing gutter past the wave")
    }
    #endif
}

struct WaveConnector: View {
    let points: [CGPoint]
    let color: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            WaveRoute.path(points)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [0.1, 7]))
            if let start = points.first {
                Circle()
                    .fill(color)
                    .frame(width: 9, height: 9)
                    .position(start)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
