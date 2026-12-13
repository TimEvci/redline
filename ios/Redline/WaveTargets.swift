import Foundation

struct PageElement: Decodable, Equatable, Sendable {
    let selector: String
    let role: String
    let text: String
    let rect: Rect

    var label: String {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? role : words
    }

    static func match(_ mark: CGRect, scale: CGFloat, in elements: [PageElement]) -> PageElement? {
        let box = mark.applying(.init(scaleX: scale, y: scale))
        guard box.width > 0, box.height > 0 else { return nil }
        var best: PageElement?
        var score = 0.0
        var area = CGFloat.infinity
        var runnerUp = 0.0
        for element in elements {
            let r = element.rect
            guard r.w > 0, r.h > 0 else { continue }
            let overlap = box.intersection(CGRect(x: r.x, y: r.y, width: r.w, height: r.h))
            guard !overlap.isEmpty else { continue }
            let value = overlap.width * overlap.height * (1 / (box.width * box.height) + 1 / (r.w * r.h)) / 2
            if value > score || (value == score && r.w * r.h < area) {
                runnerUp = score
                best = element
                score = value
                area = r.w * r.h
            } else {
                runnerUp = max(runnerUp, value)
            }
        }
        guard score >= 0.25, score - runnerUp > 0.05, best?.label.isEmpty == false else { return nil }
        return best
    }
}

struct WaveMove: Equatable {
    struct Target: Equatable {
        let id: UUID
        let name: String
    }

    let source: Target
    let destination: Target
    let owner: UUID
    var sentence: String { "Move \(source.name) above \(destination.name)" }
    var reversed: WaveMove { WaveMove(source: destination, destination: source, owner: owner) }

    static func match(_ steps: [Step], targets: [UUID: PageElement]) -> WaveMove? {
        guard steps.count == 2, let a = steps.first, let b = steps.last,
              let first = targets[a.id], let last = targets[b.id],
              first.selector != last.selector, first.label != last.label,
              first.label.count <= 64, last.label.count <= 64,
              !first.text.isEmpty, !last.text.isEmpty,
              a.words.isEmpty != b.words.isEmpty else { return nil }
        let owner = a.words.isEmpty ? b : a
        let words = owner.words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters).lowercased()
        let move = WaveMove(source: Target(id: a.id, name: first.label), destination: Target(id: b.id, name: last.label), owner: owner.id)
        if words == move.reversed.sentence.lowercased() { return move.reversed }
        if words == move.sentence.lowercased() { return move }
        guard words == "move this above that", b.start.timeIntervalSince(a.end) <= 6,
              let segment = owner.spoken.first, !owner.edited,
              segment.start.timeIntervalSince(a.end) <= StepGrouping.window,
              b.start.timeIntervalSince(segment.end) <= StepGrouping.window else { return nil }
        return move
    }
}
