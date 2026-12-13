import Foundation
import SwiftUI

enum T3InlineStyle: Equatable, Sendable {
    case plain, strong, emphasis, strongEmphasis, code

    init(_ intent: InlinePresentationIntent?) {
        guard let intent else { self = .plain; return }
        if intent.contains(.code) { self = .code; return }
        switch (intent.contains(.stronglyEmphasized), intent.contains(.emphasized)) {
        case (true, true): self = .strongEmphasis
        case (true, false): self = .strong
        case (false, true): self = .emphasis
        case (false, false): self = .plain
        }
    }

    var strong: Bool { self == .strong || self == .strongEmphasis }
    var italic: Bool { self == .emphasis || self == .strongEmphasis }
}

enum T3MarkdownInline {
    static let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)

    static func styles(_ text: String) -> [(text: String, style: T3InlineStyle)] {
        guard let attributed = try? AttributedString(markdown: text, options: options) else { return [(text, .plain)] }
        var out: [(text: String, style: T3InlineStyle)] = []
        for run in attributed.runs {
            let style = T3InlineStyle(run.inlinePresentationIntent)
            let piece = String(attributed[run.range].characters)
            if let last = out.last, last.style == style { out[out.count - 1].text += piece } else { out.append((piece, style)) }
        }
        return out
    }

    static func strongWeight(base: Font.Weight) -> Font.Weight {
        base == .bold || base == .heavy || base == .black ? .heavy : .bold
    }
}
