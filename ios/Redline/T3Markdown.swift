import SwiftUI

enum T3MarkdownBlock: Equatable {
    case heading(Int, String)
    case paragraph(String)
    case bullet(String)
    case numbered(String, String)
    case quote(String)
    case code(String)
    case rule

    static func parse(_ text: String) -> [T3MarkdownBlock] {
        var blocks: [T3MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let open = code {
                    blocks.append(.code(open.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if let level = heading(line) {
                flush()
                blocks.append(.heading(level, String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)))
            } else if ["---", "***", "___"].contains(line) {
                flush()
                blocks.append(.rule)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                flush()
                blocks.append(.bullet(String(line.dropFirst(2))))
            } else if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
                      line[line.index(after: dot)...].hasPrefix(" ") {
                flush()
                blocks.append(.numbered(String(line[..<dot]), String(line[line.index(dot, offsetBy: 2)...])))
            } else if line.hasPrefix(">") {
                flush()
                blocks.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else {
                paragraph.append(line)
            }
        }
        if let open = code { blocks.append(.code(open.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    private static func heading(_ line: String) -> Int? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    #if DEBUG
    static func verify() {
        let blocks = parse("# Title\n\nSome **bold**\ntext.\n\n- one\n2. two\n```\nlet x = 1\n```\n> note")
        assert(blocks == [.heading(1, "Title"), .paragraph("Some **bold** text."), .bullet("one"), .numbered("2", "two"),
                          .code("let x = 1"), .quote("note")], "markdown blocks")
    }
    #endif
}

struct T3MarkdownView: View {
    let text: String
    var size: CGFloat = 17

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(T3MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(_ block: T3MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            let points = level == 1 ? size + 9 : level == 2 ? size + 5 : size + 2
            inline(text, points: points, weight: .bold)
                .font(WaveInk.font(points, .bold))
                .foregroundStyle(WaveInk.text)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            inline(text).font(WaveInk.font(size, .medium)).foregroundStyle(WaveInk.text)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\u{2022}").foregroundStyle(WaveInk.secondary)
                inline(text)
            }
            .font(WaveInk.font(size, .medium))
            .foregroundStyle(WaveInk.text)
        case .numbered(let n, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(n).").foregroundStyle(WaveInk.secondary).monospacedDigit()
                inline(text)
            }
            .font(WaveInk.font(size, .medium))
            .foregroundStyle(WaveInk.text)
        case .quote(let text):
            inline(text)
                .font(WaveInk.font(size, .medium))
                .foregroundStyle(WaveInk.secondary)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Capsule().fill(WaveInk.secondary.opacity(0.5)).frame(width: 3) }
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: size - 3, design: .monospaced))
                    .foregroundStyle(WaveInk.text)
                    .padding(12)
            }
            .background(WaveInk.background, in: RoundedRectangle.smooth(12))
        case .rule:
            Rectangle().fill(WaveInk.secondary.opacity(0.3)).frame(height: 1)
        }
    }

    private func inline(_ text: String, points: CGFloat? = nil, weight: Font.Weight = .medium) -> Text {
        guard var attributed = try? AttributedString(markdown: text, options: T3MarkdownInline.options) else { return Text(text) }
        let points = points ?? size
        for run in attributed.runs {
            let style = T3InlineStyle(run.inlinePresentationIntent)
            guard style != .plain, style != .code else { continue }
            attributed[run.range].font = WaveInk.font(points, style.strong ? T3MarkdownInline.strongWeight(base: weight) : weight, italic: style.italic)
        }
        return Text(attributed)
    }
}
