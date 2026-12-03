import SwiftUI
import UIKit

enum SampleReview {
    static let imageName = "SampleReview"

    static let item = Item(
        id: "sample",
        title: "Review the Marlow homepage",
        note: "This is a sample. Circle something, cross something out, or write in the margin. Then tap Send.",
        createdAt: IsoDate.string(Date(timeIntervalSince1970: 0)),
        status: "pending",
        imageSize: Size(w: 1600, h: 1000),
        imageUrl: "",
        annotatedUrl: nil,
        reviewedAt: nil
    )

    static func image() -> UIImage? { UIImage(named: imageName) }
}

enum MarkGrouping {
    static func marks(strokes: [Stroke], imageSize: Size) -> [Mark] {
        let gap = max(24, imageSize.w * 0.02)
        var parent = Array(strokes.indices)
        func find(_ i: Int) -> Int {
            var root = i
            while parent[root] != root { root = parent[root] }
            parent[i] = root
            return root
        }
        let inflated = strokes.map { inflate($0.bbox, by: gap) }
        for i in strokes.indices {
            for j in strokes.indices where j > i && intersects(inflated[i], inflated[j]) {
                parent[find(j)] = find(i)
            }
        }
        var groups: [Int: [Stroke]] = [:]
        for (i, stroke) in strokes.enumerated() { groups[find(i), default: []].append(stroke) }
        return groups.values
            .map { group -> Mark in
                let box = union(group.map(\.bbox))
                return Mark(strokeIds: group.map(\.id), bbox: box, kind: box.x >= imageSize.w ? "margin" : "mark")
            }
            .sorted { ($0.bbox.y, $0.bbox.x) < ($1.bbox.y, $1.bbox.x) }
    }

    private static func inflate(_ r: Rect, by g: Double) -> Rect {
        Rect(x: r.x - g, y: r.y - g, w: r.w + 2 * g, h: r.h + 2 * g)
    }

    private static func intersects(_ a: Rect, _ b: Rect) -> Bool {
        a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
    }

    private static func union(_ rects: [Rect]) -> Rect {
        let x = rects.map(\.x).min() ?? 0
        let y = rects.map(\.y).min() ?? 0
        let right = rects.map { $0.x + $0.w }.max() ?? 0
        let bottom = rects.map { $0.y + $0.h }.max() ?? 0
        return Rect(x: x, y: y, w: right - x, h: bottom - y)
    }
}

struct SampleResult: Identifiable {
    let id = UUID()
    let image: UIImage?
    let marks: [Mark]
    let voice: [String]

    init(body: ReviewBody) {
        image = Data(base64Encoded: body.annotatedPng).flatMap(UIImage.init(data:))
        marks = MarkGrouping.marks(strokes: body.strokes, imageSize: body.imageSize)
        voice = (body.speech ?? []).map(\.text)
    }
}

enum SampleExit {
    case done
    case connect
}

struct SampleFlow: View {
    let onExit: (SampleExit) -> Void
    @State private var result: SampleResult?

    var body: some View {
        NavigationStack {
            ReviewView(
                item: SampleReview.item,
                demo: ReviewView.Demo(close: { onExit(.done) }, send: { result = SampleResult(body: $0) })
            )
        }
        .sheet(item: $result) { result in
            SampleResultSheet(result: result, onExit: onExit)
        }
    }
}

private struct SampleResultSheet: View {
    let result: SampleResult
    let onExit: (SampleExit) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                Text("This is what your agent gets")
                    .font(.display(.title))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if let image = result.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .background(Theme.paper)
                        .clipShape(RoundedRectangle.smooth(Radius.field))
                        .overlay(RoundedRectangle.smooth(Radius.field).stroke(Theme.separator, lineWidth: 1))
                        .accessibilityLabel("Your page with your marks drawn on it")
                }
                marks
                if !result.voice.isEmpty { voice }
                Text("Agents also get the page elements under each mark.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.s32)
        }
        .background(Theme.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Space.s12) {
                Button { onExit(.connect) } label: { Text("Connect your Mac") }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                Button { onExit(.done) } label: { Text("Done") }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.s12)
            .frame(maxWidth: .infinity)
            .background(Theme.bg.ignoresSafeArea())
        }
    }

    private var marks: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Marks", count: result.marks.count)
            card {
                ForEach(Array(result.marks.enumerated()), id: \.offset) { index, mark in
                    if index > 0 { Divider().overlay(Theme.separator) }
                    markRow(title: title(of: index), mark: mark)
                }
            }
        }
    }

    private func title(of index: Int) -> String {
        guard result.marks[index].kind != "margin" else { return "Margin note" }
        let number = result.marks[...index].filter { $0.kind != "margin" }.count
        return "Mark \(number)"
    }

    private func markRow(title: String, mark: Mark) -> some View {
        let strokes = mark.strokeIds.count == 1 ? "1 stroke" : "\(mark.strokeIds.count) strokes"
        let box = mark.bbox
        let detail = "\(strokes) \u{00B7} x \(Int(box.x)) y \(Int(box.y)) \u{00B7} \(Int(box.w)) \u{00D7} \(Int(box.h)) px"
        return VStack(alignment: .leading, spacing: Space.s4) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
            Text(verbatim: detail)
                .font(.mono(.footnote))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s12)
        .accessibilityElement(children: .combine)
    }

    private var voice: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Voice notes", count: result.voice.count)
            card {
                ForEach(Array(result.voice.enumerated()), id: \.offset) { index, line in
                    if index > 0 { Divider().overlay(Theme.separator) }
                    Text("\u{201C}\(line)\u{201D}")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.s12)
                }
            }
        }
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: Space.s8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            Text("\(count)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
            .overlay(RoundedRectangle.smooth(Radius.card).stroke(Theme.separator, lineWidth: 1))
    }
}
