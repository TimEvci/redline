import SwiftUI
import UIKit

private struct CenterlineData {
    static let controlPoints: [CGPoint] = [
        (128, 748), (278, 726), (438, 672), (594, 592), (718, 506), (792, 432),
        (826, 350), (788, 274), (704, 272), (672, 344), (720, 418), (814, 434), (892, 398),
    ].map { CGPoint(x: $0.0, y: $0.1) }

    static func at(_ i: Int) -> CGPoint {
        controlPoints[max(0, min(controlPoints.count - 1, i))]
    }

    static func catmullRom(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
        let t2 = t * t
        let t3 = t2 * t
        func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
        }
        return CGPoint(x: f(p0.x, p1.x, p2.x, p3.x), y: f(p0.y, p1.y, p2.y, p3.y))
    }

    static let centerline: [CGPoint] = {
        let steps = 60
        var out: [CGPoint] = []
        for i in 0..<(controlPoints.count - 1) {
            for s in 0..<steps {
                out.append(catmullRom(at(i - 1), at(i), at(i + 1), at(i + 2), CGFloat(s) / CGFloat(steps)))
            }
        }
        out.append(at(controlPoints.count - 1))
        return out
    }()

    static let bounds: CGRect = {
        let xs = centerline.map(\.x)
        let ys = centerline.map(\.y)
        return CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
    }()
}

struct RedlineStrokeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let b = CenterlineData.bounds
        let k = min(rect.width / b.width, rect.height / b.height)
        let ox = rect.minX + (rect.width - b.width * k) / 2
        let oy = rect.minY + (rect.height - b.height * k) / 2
        var path = Path()
        for (i, p) in CenterlineData.centerline.enumerated() {
            let point = CGPoint(x: ox + (p.x - b.minX) * k, y: oy + (p.y - b.minY) * k)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

struct StrokeMark: View {
    let width: CGFloat
    var progress: CGFloat = 1
    var color: Color = Theme.accent

    private var height: CGFloat {
        let b = CenterlineData.bounds
        return width * b.height / b.width
    }

    var body: some View {
        RedlineStrokeShape()
            .trim(from: 0, to: progress)
            .stroke(color, style: StrokeStyle(lineWidth: width * 0.04, lineCap: .round, lineJoin: .round))
            .frame(width: width, height: height)
            .padding(width * 0.02)
            .accessibilityHidden(true)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var isLoading = false
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padFont(.button)
            .foregroundStyle(Theme.onAccent)
            .opacity(isLoading ? 0 : 1)
            .overlay {
                if isLoading { ProgressView().tint(Theme.onAccent) }
            }
            .padding(.horizontal, Space.s20)
            .frame(minHeight: 44)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.accentFill, in: Capsule())
            .opacity(configuration.isPressed ? 0.82 : (isEnabled ? 1 : 0.4))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var isLoading = false
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padFont(.button)
            .foregroundStyle(Theme.text)
            .opacity(isLoading ? 0 : 1)
            .overlay {
                if isLoading { ProgressView() }
            }
            .padding(.horizontal, Space.s20)
            .frame(minHeight: 44)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(configuration.isPressed ? Theme.surfaceSunken : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct ChromePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.surfaceSunken : .clear)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    @ViewBuilder
    func symbolReplace(reduceMotion: Bool) -> some View {
        if reduceMotion {
            self
        } else {
            contentTransition(.symbolEffect(.replace))
        }
    }
}

struct StatusLabel: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: Space.s8) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Item {
    var statusLabel: StatusLabel {
        isDone ? StatusLabel(text: "Sent", color: Theme.success) : StatusLabel(text: "Waiting", color: Theme.warning)
    }
}

extension Item {
    var originLabel: String? {
        let parts = [project, agent].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }
}

struct SkeletonBlock: View {
    var radius: CGFloat = Radius.field
    var fill: Color = Theme.surfaceSunken
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle.smooth(radius)
            .fill(fill)
            .opacity(dim ? 0.55 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityHidden(true)
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    var actionTitle: String?
    var action: (@MainActor () -> Void)?

    static func == (l: Toast, r: Toast) -> Bool { l.id == r.id }
}

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: Space.s12) {
            Text(toast.message)
                .padFont(.note)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
            if let title = toast.actionTitle, let action = toast.action {
                Button(action: action) {
                    Text(title)
                        .padFont(.cardTitle, weight: 600)
                        .foregroundStyle(Theme.text)
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChromePressStyle())
            }
        }
        .padding(.horizontal, Space.s16)
        .frame(minHeight: 44)
        .floating(in: Capsule())
        .padding(.horizontal, Space.s16)
    }
}

struct LoopGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let k = CGSize(width: rect.width / 44, height: rect.height / 32)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k.width, y: rect.minY + y * k.height) }
        var path = Path()
        path.move(to: p(2, 28))
        path.addCurve(to: p(24, 14), control1: p(10, 26), control2: p(18, 21))
        path.addCurve(to: p(21, 7), control1: p(26, 11), control2: p(25, 6))
        path.addCurve(to: p(21, 16), control1: p(17, 8), control2: p(17, 14))
        path.addCurve(to: p(34, 13), control1: p(25, 18), control2: p(30, 17))
        return path
    }
}

struct ToastHost: ViewModifier {
    let toast: Toast?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    ToastView(toast: toast)
                        .id(toast.id)
                        .padding(.bottom, Space.s24)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: toast)
    }
}

struct ServerAddress: View {
    let text: String
    var font: Font = .callout.monospaced()
    var color: Color = Theme.textSecondary
    var expands = false

    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Haptics.selection()
            revealed.toggle()
        } label: {
            HStack(spacing: Space.s8) {
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .blur(radius: revealed ? 0 : 6)
                if expands { Spacer(minLength: 0) }
                Image.icon(revealed ? "eye.slash" : "eye")
                    .symbolReplace(reduceMotion: reduceMotion)
                    .font(font)
                    .foregroundStyle(color)
            }
            .animation(.easeOut(duration: 0.18), value: revealed)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Address")
        .accessibilityValue(revealed ? text : "Hidden")
        .accessibilityHint(revealed ? "Hides the address" : "Shows the address")
    }
}

struct Wordmark: View {
    var role: PadFont.Role = .wordmark

    var body: some View {
        (Text("Red").foregroundStyle(Theme.accent) + Text("line"))
            .padFont(role)
            .foregroundStyle(Theme.text)
            .accessibilityLabel("Redline")
    }
}
