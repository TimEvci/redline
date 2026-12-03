import SwiftUI
import UIKit

enum SampleReview {
    static let imageName = "SampleReview"

    static let item = Item(
        id: "sample",
        title: "Review the Marlow homepage",
        note: "This is a sample. Circle something or cross it out, and talk while you draw. Then tap Send.",
        createdAt: IsoDate.string(Date(timeIntervalSince1970: 0)),
        status: "pending",
        imageSize: Size(w: 1600, h: 1000),
        imageUrl: "",
        annotatedUrl: nil,
        reviewedAt: nil
    )

    static func image() -> UIImage? { UIImage(named: imageName) }
}

struct SampleStep: Identifiable {
    let id: Int
    let strokes: Int
    let box: Rect
    let words: [String]
}

struct SampleResult: Identifiable {
    let id = UUID()
    let image: UIImage?
    let steps: [SampleStep]
    let notes: [String]

    init(body: ReviewBody) {
        image = Data(base64Encoded: body.annotatedPng).flatMap(UIImage.init(data:))
        let byID = Dictionary(body.strokes.map { ($0.id, $0.bbox) }, uniquingKeysWith: { first, _ in first })
        steps = (body.steps ?? []).enumerated().map { index, step in
            let boxes = step.strokeIds.compactMap { byID[$0] }
            let x = boxes.map(\.x).min() ?? 0
            let y = boxes.map(\.y).min() ?? 0
            let right = boxes.map { $0.x + $0.w }.max() ?? 0
            let bottom = boxes.map { $0.y + $0.h }.max() ?? 0
            return SampleStep(
                id: index + 1,
                strokes: step.strokeIds.count,
                box: Rect(x: x, y: y, w: right - x, h: bottom - y),
                words: step.speech
            )
        }
        notes = body.notes ?? []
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
        ScrollViewReader { proxy in
            scroll
                #if DEBUG
                .task {
                    guard UserDefaults.standard.bool(forKey: "RedlineDebugSheetScroll") else { return }
                    try? await Task.sleep(for: .milliseconds(400))
                    proxy.scrollTo("steps", anchor: .top)
                }
                #endif
        }
    }

    private var scroll: some View {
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
                steps.id("steps")
                if !result.notes.isEmpty { notes }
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

    private var steps: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Steps", count: result.steps.count)
            card {
                ForEach(Array(result.steps.enumerated()), id: \.element.id) { index, step in
                    if index > 0 { Divider().overlay(Theme.separator) }
                    stepRow(step)
                }
            }
        }
    }

    private func stepRow(_ step: SampleStep) -> some View {
        let strokes = step.strokes == 1 ? "1 stroke" : "\(step.strokes) strokes"
        let box = step.box
        let detail = "\(strokes) \u{00B7} x \(Int(box.x)) y \(Int(box.y)) \u{00B7} \(Int(box.w)) \u{00D7} \(Int(box.h)) px"
        return VStack(alignment: .leading, spacing: Space.s4) {
            Text("Step \(step.id)")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
            Text(verbatim: detail)
                .font(.mono(.footnote))
                .foregroundStyle(Theme.textTertiary)
            ForEach(Array(step.words.enumerated()), id: \.offset) { _, line in
                Text("\u{201C}\(line)\u{201D}")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, Space.s4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s12)
        .accessibilityElement(children: .combine)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("General notes", count: result.notes.count)
            card {
                ForEach(Array(result.notes.enumerated()), id: \.offset) { index, line in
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
