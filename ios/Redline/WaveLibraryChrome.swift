import SwiftUI

struct WaveLibrarySidebar: View {
    let top: CGFloat
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selected: WaveLibrarySection
    let select: (WaveLibrarySection) -> Void
    let settings: () -> Void
    let toggle: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                WaveInk.background
                WaveSidebarArt()
                    .frame(width: geo.size.width, height: 264)
                    .offset(y: geo.size.height * 483 / 834)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        WaveBrand().frame(width: 160, height: 38)
                        Spacer(minLength: 0)
                        Button(action: toggle) {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(WaveInk.text)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ChromePressStyle())
                        .accessibilityLabel("Hide sidebar")
                    }
                    .padding(.leading, 38)
                    .padding(.trailing, 25)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(WaveLibrarySection.allCases, id: \.self) { item in
                                sectionRow(item)
                            }
                        }
                        .padding(.horizontal, 22)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: selected)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .padding(.top, 32)
                    row(active: false, action: settings) {
                        Image(systemName: "gearshape").frame(width: 24)
                        Text("Settings")
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 22)
                }
                .padding(.top, top)
                .padding(.bottom, 52)
            }
        }
    }

    private func row<Content: View>(active: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            HStack(spacing: 16, content: content)
                .font(WaveInk.font(20, active ? .bold : .medium))
                .foregroundStyle(WaveInk.text)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background {
                    if active {
                        RoundedRectangle.smooth(16).fill(Theme.separator.opacity(0.75))
                            .matchedGeometryEffect(id: "selection", in: selection)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
    }

    private func sectionRow(_ item: WaveLibrarySection) -> some View {
        row(active: item == selected, action: { select(item) }) {
            Image(systemName: item.symbol).frame(width: 24)
            Text(item.title)
            Spacer(minLength: 0)
        }
        .accessibilityAddTraits(item == selected ? .isSelected : [])
    }
}

struct WaveLibraryTabBar: View {
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selected: WaveLibrarySection
    let select: (WaveLibrarySection) -> Void

    var body: some View {
        HStack(spacing: 16) {
            ForEach(WaveLibrarySection.allCases, id: \.self) { item in
                Button { select(item) } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(item == selected ? WaveInk.background : WaveInk.secondary)
                        .frame(width: 50, height: 50)
                        .background {
                            if item == selected {
                                Circle().fill(WaveInk.text).matchedGeometryEffect(id: "selection", in: selection)
                            }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 66)
        .background(Theme.surface, in: Capsule())
        .hairlineBorder(Capsule())
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: selected)
    }
}

struct WaveRoundLabel: View {
    enum Style {
        case light
        case quiet
        case accent
    }

    let symbol: String
    let style: Style

    private var fill: Color {
        switch style {
        case .light: WaveInk.text
        case .quiet: Theme.surface
        case .accent: WaveInk.accent
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(style == .light ? WaveInk.background : WaveInk.text)
            .frame(width: 50, height: 50)
            .background(fill, in: Circle())
            .contentShape(Circle())
    }
}

struct WaveRoundButton: View {
    let symbol: String
    let label: String
    let style: WaveRoundLabel.Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            WaveRoundLabel(symbol: symbol, style: style)
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel(label)
    }
}
