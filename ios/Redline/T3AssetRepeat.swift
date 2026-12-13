import Foundation

struct T3AssetRepeat: Equatable {
    let ordinal: Int
    let count: Int
    var partial = false

    var text: String {
        if partial { return ordinal == count ? "newest" : "earlier" }
        return ordinal == count ? "\(ordinal) of \(count), newest" : "\(ordinal) of \(count)"
    }

    static func marks(_ items: [T3ContentItem], partial: Bool = false) -> [String: T3AssetRepeat] {
        let images = items.filter { $0.kind == .image }
        let counts = Dictionary(images.map { ($0.label, 1) }, uniquingKeysWith: +)
        var seen: [String: Int] = [:]
        var out: [String: T3AssetRepeat] = [:]
        for item in images {
            guard let count = counts[item.label], count > 1 else { continue }
            let ordinal = (seen[item.label] ?? 0) + 1
            seen[item.label] = ordinal
            out[item.id] = T3AssetRepeat(ordinal: ordinal, count: count, partial: partial)
        }
        return out
    }
}
