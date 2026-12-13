import QuartzCore
import SwiftUI

struct WaveHeroArt: View {
    var body: some View {
        Image(decorative: "WaveHero").resizable().allowsHitTesting(false)
    }
}

struct WaveSidebarArt: View {
    var body: some View {
        Image(decorative: "WaveSidebar").resizable().allowsHitTesting(false)
    }
}

struct WaveHeaderArt: View {
    var body: some View {
        Image(decorative: "WaveHeader").resizable().allowsHitTesting(false)
    }
}

struct WaveBrand: View {
    var body: some View {
        Image("WaveWordmark").resizable().scaledToFit()
            .frame(width: 160, height: 38, alignment: .leading)
            .accessibilityLabel("Redline")
    }
}

struct WaveSignal: View {
    let active: Bool
    let meter: LevelMeter?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SwiftUI.TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active || reduceMotion)) { clock in
            let level = active ? (meter?.raw(at: CACurrentMediaTime()) ?? 0.82) : 0
            let phase = active && !reduceMotion ? clock.date.timeIntervalSinceReferenceDate : 0
            Canvas(opaque: false) { context, size in
                let ink = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [WaveInk.vermilion, WaveInk.accent, WaveInk.peach, WaveInk.vermilion, WaveInk.accent]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height * 0.15)
                )
                let height = size.height * (active ? 0.12 + 0.17 * level : 0.22)
                let count = active ? 37 : 28
                for j in 0..<count {
                    let k = Double(j) / Double(count - 1)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height / 2))
                    for i in 1...100 {
                        let x = Double(i) / 100
                        let envelope = pow(max(0, sin(.pi * x)), 1.5)
                        let y: Double
                        if active {
                            let a = 0.79 * sin(12 * x + 4.1 * k + phase * 1.9)
                            let b = 0.38 * sin(23 * x - 3.1 * k - phase * 2)
                            y = a + b + 0.21 * sin(31 * x + 3.7 * k + phase * 2.2)
                        } else {
                            y = 0.85 * sin(6 * x + 3.1 * k) + 0.5 * sin(9 * x - 1.75 * k)
                        }
                        let offset = envelope * (y + (k - 0.5) * 0.68)
                        path.addLine(to: CGPoint(x: x * size.width, y: size.height / 2 + height * offset))
                    }
                    context.opacity = (active ? 0.84 : 0.56) * (0.69 + 0.31 * sin(.pi * k))
                    context.stroke(path, with: ink, lineWidth: active ? 1.15 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WaveRecordButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                RoundedRectangle(cornerRadius: active ? 3 : 9, style: .continuous)
                    .fill(active ? WaveInk.accent : WaveInk.vermilion)
                    .frame(width: 17, height: 17)
                Text(active ? "Stop" : "Record")
                    .font(WaveInk.font(20)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(WaveInk.text)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(WaveInk.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? WaveInk.accent.opacity(0.65) : WaveInk.text.opacity(0.2)))
            .contentShape(Capsule())
        }
        .buttonStyle(WavePress())
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: active)
        .accessibilityLabel(active ? "Stop recording" : "Record")
    }
}

struct WaveAction: View {
    let title: String
    let icon: String
    let primary: Bool
    let action: () -> Void

    init(_ title: String, icon: String, primary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.primary = primary
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(WaveInk.font(21, .bold)).tracking(-0.45)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(primary ? WaveInk.text : WaveInk.background)
                Spacer(minLength: 0)
                Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(primary ? WaveInk.background : WaveInk.text)
                    .frame(width: 44, height: 44)
                    .background((primary ? WaveInk.text : WaveInk.surface).gradient, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.leading, 20).padding(.trailing, 7)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(alignment: .trailing) {
                ButtonLines().stroke((primary ? WaveInk.peach : WaveInk.background).opacity(primary ? 0.48 : 0.15), lineWidth: 1)
                    .frame(width: 97).padding(.trailing, 30)
            }
            .background(LinearGradient(colors: primary
                ? [WaveInk.accent, WaveInk.vermilion, WaveInk.pressed]
                : [WaveInk.text, WaveInk.text.opacity(0.92)], startPoint: .top, endPoint: .bottom))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(WaveInk.text.opacity(0.48)))
            .contentShape(Capsule())
        }
        .buttonStyle(WavePress())
    }
}

private struct ButtonLines: Shape {
    func path(in rect: CGRect) -> Path {
        var lines = Path()
        for i in 0..<19 {
            let dx = CGFloat(i) * 4.2
            lines.move(to: CGPoint(x: dx, y: rect.maxY))
            lines.addCurve(to: CGPoint(x: 60 + dx * 0.67, y: 0),
                           control1: CGPoint(x: dx + 20, y: rect.height * 0.62),
                           control2: CGPoint(x: dx * 0.6 + 12, y: 6 + dx * 0.2))
        }
        return lines
    }
}

private struct WavePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? 1 : 0.46)
            .modifier(WaveTouch(down: configuration.isPressed, scale: 0.968))
    }
}

struct WaveTouch: ViewModifier {
    let down: Bool
    var scale: CGFloat = 0.94
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var pressed = false
    @State private var start = ContinuousClock.now

    func body(content: Content) -> some View {
        content
            .brightness(pressed ? -0.12 : 0)
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .animation(reduceMotion ? nil : pressed ? .easeOut(duration: 0.065) : .spring(response: 0.29, dampingFraction: 0.73), value: pressed)
            .task(id: down && enabled) {
                if down && enabled {
                    start = .now
                    pressed = true
                } else if pressed {
                    try? await Task.sleep(until: start + .milliseconds(85), clock: .continuous)
                    if !Task.isCancelled { pressed = false }
                }
            }
    }
}
