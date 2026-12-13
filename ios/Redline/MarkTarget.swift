import CoreGraphics
import Foundation

enum MarkTarget {
    static func hit(_ point: CGPoint, in rects: [UUID: CGRect], scale: CGFloat) -> UUID? {
        let slop = 16 / max(0.01, scale)
        return rects.filter { $0.value.insetBy(dx: -slop, dy: -slop).contains(point) }
            .min { a, b in
                if a.value.contains(point) != b.value.contains(point) { return a.value.contains(point) }
                return a.value.width * a.value.height < b.value.width * b.value.height
            }?.key
    }
}
