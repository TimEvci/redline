import CoreGraphics

enum T3CompareSide: Hashable, Sendable {
    case original
    case revision

    var reveal: CGFloat { self == .original ? 1 : 0 }
    var other: T3CompareSide { self == .original ? .revision : .original }
}

enum T3CompareMath {
    static let ratioTolerance: CGFloat = 0.02
    static let projection: CGFloat = 0.18

    static func aligned(_ a: CGSize, _ b: CGSize) -> Bool {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return false }
        let ra = a.width / a.height, rb = b.width / b.height
        return abs(ra - rb) / max(ra, rb) <= ratioTolerance
    }

    static func fit(_ content: CGSize, in bounds: CGRect) -> CGRect {
        guard content.width > 0, content.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / content.width, bounds.height / content.height)
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    static func reveal(x: CGFloat, in rect: CGRect) -> CGFloat {
        guard rect.width > 0 else { return 0 }
        return min(1, max(0, (x - rect.minX) / rect.width))
    }

    static func dividerX(reveal: CGFloat, in rect: CGRect) -> CGFloat {
        rect.minX + min(1, max(0, reveal)) * rect.width
    }

    static func handleX(reveal: CGFloat, in rect: CGRect) -> CGFloat {
        let inset = min(24, rect.width / 2)
        return min(rect.maxX - inset, max(rect.minX + inset, dividerX(reveal: reveal, in: rect)))
    }

    static func settle(reveal: CGFloat, velocity: CGFloat, width: CGFloat) -> T3CompareSide {
        guard width > 0 else { return reveal >= 0.5 ? .original : .revision }
        let projected = reveal + velocity * projection / width
        return projected >= 0.5 ? .original : .revision
    }

    static func horizontal(_ translation: CGSize) -> Bool {
        abs(translation.width) > abs(translation.height)
    }

    static func percent(_ reveal: CGFloat) -> Int {
        Int((min(1, max(0, reveal)) * 100).rounded())
    }
}
