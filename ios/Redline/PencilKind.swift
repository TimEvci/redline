import CoreGraphics

enum PencilKind: String {
    case unknown, pro, other

    static let key = "RedlinePencilKind"
}

struct PencilProbe {
    static let samplesBeforeOther = 24
    private(set) var kind: PencilKind
    private var flatSamples = 0

    init(kind: PencilKind = .unknown) {
        self.kind = kind
    }

    mutating func observe(roll: CGFloat) -> PencilKind {
        guard kind != .pro else { return kind }
        if roll != 0 {
            kind = .pro
        } else if kind == .unknown {
            flatSamples += 1
            if flatSamples >= Self.samplesBeforeOther { kind = .other }
        }
        return kind
    }

    mutating func squeezed() -> PencilKind {
        kind = .pro
        return kind
    }
}
