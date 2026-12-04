import SwiftUI
import UIKit

enum SampleReview {
    static let imageName = "SampleReview"

    static let item = Item(
        id: "sample",
        title: "Review the Marlow homepage",
        note: "This is a sample. Circle something and say what you want changed. Then tap Send.",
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
    let box: Rect?
    let words: [String]
}

struct SampleResult: Identifiable {
    let id = UUID()
    let image: UIImage?
    let steps: [SampleStep]

    init(body: ReviewBody) {
        image = Data(base64Encoded: body.annotatedPng).flatMap(UIImage.init(data:))
        let byID = Dictionary(body.strokes.map { ($0.id, $0.bbox) }, uniquingKeysWith: { first, _ in first })
        steps = (body.steps ?? []).enumerated().map { index, step in
            let boxes = step.strokeIds.compactMap { byID[$0] }
            guard !boxes.isEmpty else { return SampleStep(id: index + 1, strokes: 0, box: nil, words: step.speech) }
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
    }
}

enum SampleExit {
    case done
    case connect
}

struct SampleFlow: View {
    var connected = false
    var guided = false
    let onExit: (SampleExit) -> Void
    @State private var result: SampleResult?

    var body: some View {
        NavigationStack {
            ReviewView(
                item: SampleReview.item,
                demo: ReviewView.Demo(close: { onExit(.done) }, send: { result = SampleResult(body: $0) }, guided: guided)
            )
        }
        .sheet(item: $result) { result in
            SampleResultSheet(result: result, connected: connected, onExit: onExit) { self.result = nil }
        }
    }
}

private struct SampleResultSheet: View {
    let result: SampleResult
    let connected: Bool
    let onExit: (SampleExit) -> Void
    let keepDrawing: () -> Void

    private static var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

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
                VStack(alignment: .leading, spacing: Space.s8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Theme.success)
                        .symbolEffect(.bounce, value: landed)
                        .padding(.bottom, Space.s4)
                        .accessibilityHidden(true)
                        .task {
                            try? await Task.sleep(for: .milliseconds(350))
                            if !reduceMotion { landed = true }
                        }
                    Text("Nothing left this \(Self.deviceName)")
                        .padFont(.display)
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("This is a sample. Here is what your agent would get.")
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let image = result.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .background(Theme.paper)
                        .clipShape(RoundedRectangle.smooth(Radius.field))
                        .hairlineBorder(RoundedRectangle.smooth(Radius.field))
                        .accessibilityLabel("Your page with your marks drawn on it")
                }
                steps.id("steps")
                Text("With a real page, each mark also lists the page elements under it.")
                    .padFont(.meta)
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
                Button { onExit(connected ? .done : .connect) } label: { Text(connected ? "Done" : "Connect your Mac") }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                Button(action: keepDrawing) { Text("Keep drawing") }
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
        let detail = step.box.map { box in
            "\(strokes) \u{00B7} x \(Int(box.x)) y \(Int(box.y)) \u{00B7} \(Int(box.w)) \u{00D7} \(Int(box.h)) px"
        } ?? "voice"
        return VStack(alignment: .leading, spacing: Space.s4) {
            Text("Step \(step.id)")
                .padFont(.button)
                .foregroundStyle(Theme.text)
            Text(verbatim: detail)
                .font(.mono(.footnote))
                .foregroundStyle(Theme.textTertiary)
            ForEach(Array(step.words.enumerated()), id: \.offset) { _, line in
                Text("\u{201C}\(line)\u{201D}")
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, Space.s4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s12)
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: Space.s8) {
            Text(title)
                .padFont(.cardTitle)
                .foregroundStyle(Theme.textSecondary)
            Text("\(count)")
                .padFont(.note)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
            .hairlineBorder(RoundedRectangle.smooth(Radius.card))
    }
}

struct TryItGuide: View {
    enum Stage: Equatable {
        case talk
        case circle
        case stop
        case draw
        case send

        var symbol: String {
            switch self {
            case .talk, .stop: "applepencil.doubletap"
            case .circle, .draw: "pencil.and.scribble"
            case .send: "paperplane"
            }
        }

        var text: String {
            switch self {
            case .talk: "Double-tap your Pencil to start talking"
            case .circle: "Circle something and say why"
            case .stop: "Double-tap again to stop"
            case .draw: "Circle something on the page"
            case .send: "Tap Send to see what your agent gets"
            }
        }

        var fallback: String? {
            switch self {
            case .talk: "Tap to talk"
            case .stop: "Tap to stop"
            default: nil
            }
        }
    }

    let stage: Stage
    let tap: () -> Void
    let skip: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Space.s12) {
            symbol
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
                .id(stage)
                .transition(.opacity)
                .accessibilityHidden(true)
            Text(stage.text)
                .padFont(.cardTitle)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .id(stage)
                .transition(.opacity)
            if let fallback = stage.fallback {
                Button(fallback, action: tap)
                    .padFont(.label)
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, Space.s12)
                    .frame(minHeight: 32)
                    .background(Theme.bg, in: Capsule())
                    .hairlineBorder(Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(ChromePressStyle())
            }
            Button("Skip", action: skip)
                .padFont(.label)
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(ChromePressStyle())
                .accessibilityHint("Skips the guided review")
        }
        .padding(.leading, Space.s16)
        .padding(.trailing, Space.s8)
        .floating(in: RoundedRectangle.smooth(Radius.card))
        .frame(maxWidth: 520)
        .animation(.easeOut(duration: 0.2), value: stage)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var symbol: some View {
        let image = Image(systemName: stage.symbol)
        if reduceMotion {
            image
        } else {
            switch stage {
            case .talk, .stop: image.symbolEffect(.bounce, options: .repeat(.periodic(delay: 1.2)), isActive: true)
            case .circle, .draw: image.symbolEffect(.pulse, options: .repeating, isActive: true)
            case .send: image.symbolEffect(.bounce, options: .repeat(.periodic(delay: 2)), isActive: true)
            }
        }
    }
}
