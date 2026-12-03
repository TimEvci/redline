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

    static let bgUI = adaptive(0xF5F5F6, 0x111214)
    static let surfaceUI = adaptive(0xFFFFFF, 0x1A1B1E)
    static let surfaceRaisedUI = adaptive(0xFFFFFF, 0x232428)
    static let surfaceSunkenUI = adaptive(0xECECEE, 0x0B0C0D)
    static let separatorUI = adaptive(0xE2E2E5, 0x2A2B2F)
    static let textUI = adaptive(0x16171A, 0xEDEDEF)
    static let textSecondaryUI = adaptive(0x565861, 0xA3A5AC)
    static let textTertiaryUI = adaptive(0x6B6D75, 0x878991)
    static let accentUI = adaptive(0xE0352B, 0xF2513F)
    static let onAccentUI = adaptive(0xFFFFFF, 0xFFFFFF)
    static let successUI = adaptive(0x2F7D55, 0x6DB48F)
    static let warningUI = adaptive(0xA76A12, 0xD6A24E)
    static let dangerUI = adaptive(0xC0352B, 0xE8695C)
    static let paperUI = adaptive(0xFFFFFF, 0xFFFFFF)
    static let inkTintUI = adaptive(0xF6D3D0, 0x4A2421)
    static let voiceTintUI = adaptive(0xDFE0E4, 0x2E3035)

    static let bg = Color(bgUI)
    static let surface = Color(surfaceUI)
    static let surfaceRaised = Color(surfaceRaisedUI)
    static let surfaceSunken = Color(surfaceSunkenUI)
    static let separator = Color(separatorUI)
    static let text = Color(textUI)
    static let textSecondary = Color(textSecondaryUI)
    static let textTertiary = Color(textTertiaryUI)
    static let accent = Color(accentUI)
    static let onAccent = Color(onAccentUI)
    static let success = Color(successUI)
    static let warning = Color(warningUI)
    static let danger = Color(dangerUI)
    static let paper = Color(paperUI)
    static let inkTint = Color(inkTintUI)
    static let voiceTint = Color(voiceTintUI)

    static func light(_ color: UIColor) -> UIColor {
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
    }

    static func shadowOpacity(dark: Bool) -> Float { dark ? 0.5 : 0.18 }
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
}

enum Line {
    static let hairline: CGFloat = 0.5
}

struct Elevation<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(Theme.surfaceRaised, in: shape)
            .overlay(shape.strokeBorder(Theme.separator, lineWidth: Line.hairline))
            .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.12), radius: 16, y: 6)
    }
}

extension View {
    func floating<S: InsettableShape>(in shape: S) -> some View {
        modifier(Elevation(shape: shape))
    }

    func hairlineBorder<S: InsettableShape>(_ shape: S) -> some View {
        overlay(shape.strokeBorder(Theme.separator, lineWidth: Line.hairline))
    }
}

extension Image {
    static func icon(_ name: String) -> some View {
        Image(systemName: name).fontWeight(.medium)
    }
}

extension Font {
    static func display(_ style: Font.TextStyle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }

    static func mono(_ style: Font.TextStyle) -> Font {
        .system(style, design: .monospaced)
    }
}

extension RoundedRectangle {
    static func smooth(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

@MainActor
enum Haptics {
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

extension Date {
    var relativeLabel: String { formatted(.relative(presentation: .named)) }
}

@MainActor
enum NavigationStyle {
    static func install() {
        func serif(_ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont.preferredFont(forTextStyle: style).fontDescriptor
            let descriptor = (base.withDesign(.serif) ?? base).addingAttributes([
                .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold],
            ])
            return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: 0))
        }
        let proxy = UINavigationBar.appearance()
        proxy.largeTitleTextAttributes = [.font: serif(.largeTitle), .foregroundColor: Theme.textUI]
        proxy.titleTextAttributes = [.font: serif(.headline), .foregroundColor: Theme.textUI]
    }
}
