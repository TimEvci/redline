import SwiftUI

struct T3LibraryPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(WaveInk.text.opacity(configuration.isPressed ? 0.06 : 0), in: RoundedRectangle.smooth(20))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.26, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

enum T3LibraryArtwork {
    @MainActor
    static func loadedImage(_ device: T3DeviceLink, threadId: String) -> UIImage? {
        guard let items = device.contents[threadId]?.items else { return nil }
        for item in items.reversed() where item.kind == .image {
            if case .image(let image)? = device.asset(item, threadId: threadId) { return image }
        }
        return nil
    }

    static func seed(_ text: String) -> Int {
        text.utf8.reduce(5381) { ($0 &* 33 &+ Int($1)) & 0x7FFF_FFFF }
    }
}

struct T3ThreadArtwork: View {
    let image: UIImage?
    let title: String
    let seed: String

    private var palette: (fill: Color, ink: Color) { (WaveInk.background, WaveInk.secondary) }

    var body: some View {
        ZStack {
            if let image {
                WaveInk.background
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                palette.fill
                T3ArtworkLines(phase: CGFloat(T3LibraryArtwork.seed(seed) % 7))
                    .stroke(WaveInk.accent.opacity(0.22), lineWidth: 1)
                Text(String(title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                    .font(WaveInk.font(30, .bold))
                    .foregroundStyle(palette.ink.opacity(0.8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(12)
            }
        }
        .clipShape(RoundedRectangle.smooth(16))
        .overlay(RoundedRectangle.smooth(16).strokeBorder(WaveInk.text.opacity(0.08)))
        .accessibilityHidden(true)
    }
}

private struct T3ArtworkLines: Shape {
    let phase: CGFloat

    func path(in rect: CGRect) -> Path {
        var lines = Path()
        for i in 0..<14 {
            let k = CGFloat(i) / 13
            let y = rect.height * (0.25 + 0.5 * k)
            lines.move(to: CGPoint(x: 0, y: y))
            lines.addCurve(
                to: CGPoint(x: rect.width, y: y - rect.height * 0.18),
                control1: CGPoint(x: rect.width * 0.35, y: y - rect.height * (0.35 + 0.04 * phase) * (1 - k)),
                control2: CGPoint(x: rect.width * 0.65, y: y + rect.height * 0.3 * k)
            )
        }
        return lines
    }
}

struct T3ZoomDestination: ViewModifier {
    let source: String?
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let source, !reduceMotion {
            content.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else {
            content
        }
    }
}

struct T3ZoomSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}
