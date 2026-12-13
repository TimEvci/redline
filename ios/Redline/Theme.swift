import SwiftUI
import UIKit

enum Theme {
    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> UIColor {
        let l = rgb(light)
        let d = rgb(dark)
        return UIColor { $0.userInterfaceStyle == .dark ? d : l }
    }

    static let bgUI = adaptive(0xEDEAE2, 0x1E1C19)
    static let surfaceUI = adaptive(0xFFFDF8, 0x2A2824)
    static let surfaceRaisedUI = adaptive(0xFFFDF8, 0x2A2824)
    static let surfaceSunkenUI = adaptive(0xE4E0D6, 0x171512)
    static let separatorUI = adaptive(0xDED9CD, 0x3A3732)
    static let trackUI = adaptive(0xD9D4C8, 0x3A3732)
    static let textUI = adaptive(0x22201B, 0xEFEBE3)
    static let textSecondaryUI = adaptive(0x6A665C, 0xA39E92)
    static let textTertiaryUI = adaptive(0x6A665C, 0xA39E92)
    static let accentUI = adaptive(0xD7322A, 0xEC4A3F)
    static let accentInkUI = adaptive(0xC42B24, 0xF0675D)
    static let accentFillUI = adaptive(0xD7322A, 0xD7322A)
    static let onAccentUI = adaptive(0xFFFFFF, 0xFFFFFF)
    static let voiceOutlineUI = adaptive(0x8A8478, 0x7A7569)
    static let voiceInkUI = adaptive(0x6A665C, 0x8C877C)
    static let successUI = adaptive(0x2F7D55, 0x6DB48F)
    static let warningUI = adaptive(0xA76A12, 0xD6A24E)
    static let dangerUI = adaptive(0xC0352B, 0xE8695C)
    static let paperUI = adaptive(0xFFFFFF, 0xFFFFFF)
    static let shadowUI = adaptive(0x3C321E, 0x000000)

    static let bg = Color(bgUI)
    static let surface = Color(surfaceUI)
    static let surfaceRaised = Color(surfaceRaisedUI)
    static let surfaceSunken = Color(surfaceSunkenUI)
    static let separator = Color(separatorUI)
    static let track = Color(trackUI)
    static let text = Color(textUI)
    static let textSecondary = Color(textSecondaryUI)
    static let textTertiary = Color(textTertiaryUI)
    static let accent = Color(accentUI)
    static let accentInk = Color(accentInkUI)
    static let accentFill = Color(accentFillUI)
    static let onAccent = Color(onAccentUI)
    static let voiceOutline = Color(voiceOutlineUI)
    static let voiceInk = Color(voiceInkUI)
    static let success = Color(successUI)
    static let warning = Color(warningUI)
    static let danger = Color(dangerUI)
    static let paper = Color(paperUI)
    static let shadow = Color(shadowUI)

    static func light(_ color: UIColor) -> UIColor {
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
    }

    static func pageContactOpacity(dark: Bool) -> Float { dark ? 0.4 : 0.15 }
    static func pageLiftOpacity(dark: Bool) -> Float { dark ? 0.45 : 0.16 }
}

enum Space {
    static let s4: CGFloat = 4
    static let s8: CGFloat = 8
    static let s12: CGFloat = 12
    static let s16: CGFloat = 16
    static let s20: CGFloat = 20
    static let s24: CGFloat = 24
    static let s32: CGFloat = 32
    static let s48: CGFloat = 48

    @MainActor static var screen: CGFloat { UIDevice.current.userInterfaceIdiom == .pad ? 24 : 20 }
}

enum Radius {
    static let field: CGFloat = 10
    static let card: CGFloat = 14
    static let block: CGFloat = 6
    static let thumb: CGFloat = 6
}

enum Line {
    static let hairline: CGFloat = 0.5
    static let border: CGFloat = 1
}

struct Elevation<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(Theme.surfaceRaised, in: shape)
            .overlay(shape.strokeBorder(Theme.separator, lineWidth: Line.border))
            .shadow(color: Theme.shadow.opacity(scheme == .dark ? 0.45 : 0.16), radius: 15, y: 12)
    }
}

extension View {
    func floating<S: InsettableShape>(in shape: S) -> some View {
        modifier(Elevation(shape: shape))
    }

    func hairlineBorder<S: InsettableShape>(_ shape: S) -> some View {
        overlay(shape.strokeBorder(Theme.separator, lineWidth: Line.border))
    }
}

extension Image {
    static func icon(_ name: String) -> some View {
        Image(systemName: name).fontWeight(.medium)
    }
}

extension Font {
    static func mono(_ style: Font.TextStyle) -> Font {
        .system(style, design: .monospaced)
    }
}

enum PadFont {
    enum Role: CaseIterable {
        case wordmark, display, title, body, button, cardTitle, note, meta, label, stepNumber, stepLabel, scribble

        var family: String {
            switch self {
            case .wordmark, .display, .title: "Fraunces"
            case .stepNumber, .stepLabel, .scribble: "Permanent Marker"
            default: "Hanken Grotesk"
            }
        }

        var size: CGFloat {
            switch self {
            case .wordmark: 30
            case .display: 24
            case .title: 18
            case .body, .button: 16
            case .cardTitle: 15
            case .note: 14
            case .meta, .label: 13
            case .stepNumber: 20
            case .stepLabel: 18
            case .scribble: 17
            }
        }

        var weight: CGFloat {
            switch self {
            case .wordmark, .display, .title, .button, .cardTitle, .label: 600
            default: 400
            }
        }

        var style: UIFont.TextStyle? {
            switch self {
            case .wordmark: .largeTitle
            case .display: .title2
            case .title, .stepLabel: .headline
            case .body, .button: .body
            case .cardTitle, .note: .subheadline
            case .meta, .label: .footnote
            case .stepNumber, .scribble: nil
            }
        }

        var variesOpticalSize: Bool { family == "Fraunces" }
    }

    static let families = ["Fraunces", "Hanken Grotesk", "Permanent Marker"]

    private static func tag(_ name: String) -> Int {
        name.utf8.reduce(0) { ($0 << 8) | Int($1) }
    }

    static func ui(_ role: Role, weight: CGFloat? = nil, points: CGFloat? = nil, type: DynamicTypeSize? = nil) -> UIFont {
        let size = points ?? role.size
        var axes: [Int: CGFloat] = [:]
        if role.family != "Permanent Marker" { axes[tag("wght")] = weight ?? role.weight }
        if role.variesOpticalSize { axes[tag("opsz")] = min(144, max(9, size)) }
        var attributes: [UIFontDescriptor.AttributeName: Any] = [.family: role.family]
        if !axes.isEmpty { attributes[UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)] = axes }
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: attributes), size: size)
        guard let style = role.style else { return font }
        let traits = type.map { UITraitCollection(preferredContentSizeCategory: $0.category) } ?? UITraitCollection.current
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, maximumPointSize: size * 1.5, compatibleWith: traits)
    }

    @MainActor static func verify() {
        for family in families {
            assert(!UIFont.fontNames(forFamilyName: family).isEmpty, "Font family missing: \(family)")
        }
    }
}

private extension DynamicTypeSize {
    var category: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
}

private struct PadFontModifier: ViewModifier {
    let role: PadFont.Role
    let weight: CGFloat?
    let points: CGFloat?
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        content.font(Font(PadFont.ui(role, weight: weight, points: points, type: type)))
    }
}

extension View {
    func padFont(_ role: PadFont.Role, weight: CGFloat? = nil, points: CGFloat? = nil) -> some View {
        modifier(PadFontModifier(role: role, weight: weight, points: points))
    }
}

extension RoundedRectangle {
    static func smooth(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

@MainActor
enum Haptics {
    private static let selector = UISelectionFeedbackGenerator()
    private static let impact = UIImpactFeedbackGenerator(style: .light)
    private static let notifier = UINotificationFeedbackGenerator()

    static func prepare() {
        selector.prepare()
        impact.prepare()
        notifier.prepare()
    }

    static func selection() { selector.selectionChanged(); selector.prepare() }
    static func light() { impact.impactOccurred(); impact.prepare() }
    static func success() { notifier.notificationOccurred(.success) }
    static func error() { notifier.notificationOccurred(.error) }
}

extension Date {
    var relativeLabel: String { formatted(.relative(presentation: .named)) }
}

@MainActor
enum NavigationStyle {
    static func install() {
        let proxy = UINavigationBar.appearance()
        proxy.largeTitleTextAttributes = [.font: PadFont.ui(.wordmark), .foregroundColor: Theme.textUI]
        proxy.titleTextAttributes = [.font: PadFont.ui(.title), .foregroundColor: Theme.textUI]
    }
}

enum WaveInk {
    static let background = Color(red: 0.067, green: 0.067, blue: 0.071)
    static let surface = Color(red: 0.143, green: 0.143, blue: 0.148)
    static let text = Color(red: 0.977, green: 0.973, blue: 0.958)
    static let secondary = Color(red: 0.763, green: 0.763, blue: 0.776)
    static let accent = Color(red: 1, green: 0.358, blue: 0.259)
    static let coral = Color(red: 1, green: 0.44, blue: 0.37)
    static let vermilion = Color(red: 0.972, green: 0.21, blue: 0.12)
    static let pressed = Color(red: 0.73, green: 0.087, blue: 0.05)
    static let peach = Color(red: 1, green: 0.67, blue: 0.53)
    static let forest = Color(red: 0.08, green: 0.247, blue: 0.21)
    static let selection = Color(red: 1, green: 0.888, blue: 0.85)
    static let moved = Color(red: 0.84, green: 0.92, blue: 0.86)

    private static func axis(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .bold: 725
        case .heavy, .black: 810
        case .regular: 440
        case .medium: 535
        default: 635
        }
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        Font(PadFont.ui(.body, weight: axis(weight), points: size))
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight, italic: Bool) -> Font {
        guard italic else { return font(size, weight) }
        let upright = PadFont.ui(.body, weight: axis(weight), points: size)
        let slant = upright.fontDescriptor.withMatrix(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0))
        return Font(UIFont(descriptor: slant, size: upright.pointSize))
    }
}

#if DEBUG
enum FixtureInk {
    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    static let skyTop = rgb(0xE6E2CC)
    static let skyLow = rgb(0xF4E0B4)
    static let sun = rgb(0xEBA456)
    static let haze = rgb(0x95A68A)
    static let sage = rgb(0x5A7B66)
    static let pine = rgb(0x335C4A)
    static let forest = rgb(0x163F33)
    static let paper = rgb(0xF8F4E9)
    static let rule = rgb(0xE3DDCE)
    static let badge = rgb(0xE2E8DA)
    static let ink = rgb(0x1B3D31)
}
#endif
