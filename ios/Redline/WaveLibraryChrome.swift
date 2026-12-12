import SwiftUI

struct WaveLibrarySidebar: View {
    let selected: WaveLibrarySection
    let counts: [WaveLibrarySection: Int]
    let projects: [String]
    let project: String?
    let select: (WaveLibrarySection) -> Void
    let selectProject: (String) -> Void
    let settings: () -> Void
    let toggle: () -> Void

    private static let tints = [Theme.success, Theme.voiceInk, Theme.warning, Theme.accentFill]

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
                    .padding(.leading, 34)
                    .padding(.trailing, 25)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(WaveLibrarySection.allCases, id: \.self) { item in
                                sectionRow(item)
                            }
                            if !projects.isEmpty {
                                Text("Projects")
                                    .font(WaveInk.font(17))
                                    .foregroundStyle(WaveInk.secondary)
                                    .padding(.leading, 18)
                                    .padding(.top, 49)
                                    .padding(.bottom, 4)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(Array(projects.enumerated()), id: \.element) { index, name in
                                    projectRow(name, tint: Self.tints[index % Self.tints.count])
                                }
                            }
                        }
                        .padding(.horizontal, 22)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .padding(.top, 45)
                    row(active: false, action: settings) {
                        Image(systemName: "gearshape").frame(width: 24)
                        Text("Settings")
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 22)
                }
                .padding(.top, 58)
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
                .background(active ? Theme.separator.opacity(0.75) : Color.clear, in: RoundedRectangle.smooth(16))
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
    }

    private func sectionRow(_ item: WaveLibrarySection) -> some View {
        row(active: item == selected, action: { select(item) }) {
            Image(systemName: item.symbol).frame(width: 24)
            Text(item.title)
            Spacer(minLength: 0)
            if let count = counts[item], count > 0 {
                Text("\(count)")
                    .font(WaveInk.font(18))
                    .foregroundStyle(WaveInk.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityAddTraits(item == selected ? .isSelected : [])
    }

    private func projectRow(_ name: String, tint: Color) -> some View {
        row(active: name == project, action: { selectProject(name) }) {
            Text(name.prefix(1).uppercased())
                .font(WaveInk.font(15, .bold))
                .frame(width: 24, height: 24)
                .background(tint, in: RoundedRectangle.smooth(7))
                .accessibilityHidden(true)
            Text(name)
            Spacer(minLength: 0)
        }
        .accessibilityAddTraits(name == project ? .isSelected : [])
    }
}

struct WaveLibraryTabBar: View {
    let selected: WaveLibrarySection
    let select: (WaveLibrarySection) -> Void

    var body: some View {
        HStack(spacing: 28) {
            ForEach(WaveLibrarySection.allCases, id: \.self) { item in
                Button { select(item) } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(item == selected ? WaveInk.background : WaveInk.secondary)
                        .frame(width: 50, height: 50)
                        .background(item == selected ? WaveInk.text : Color.clear, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 26)
        .frame(height: 66)
        .background(Theme.surface, in: Capsule())
        .hairlineBorder(Capsule())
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

struct WaveFilterChip: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            HStack(spacing: Space.s8) {
                Text(label)
                    .font(WaveInk.font(15))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(WaveInk.text)
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s8)
            .background(Theme.surface, in: Capsule())
            .hairlineBorder(Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Clear filter, \(label)")
    }
}

struct WaveFilterPanel: View {
    let facets: Facets
    let project: String?
    let agent: String?
    let maxHeight: CGFloat
    let apply: (String?, String?) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }.scrollIndicators(.visible)
        }
        .frame(maxHeight: max(200, maxHeight))
        .frame(width: 280)
        .floating(in: RoundedRectangle.smooth(Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !facets.projects.isEmpty {
                section("Project")
                row("All projects", pending: nil, selected: project == nil) { apply(nil, agent) }
                ForEach(facets.projects, id: \.name) { facet in
                    row(facet.name, pending: facet.pending, selected: project == facet.name) { apply(facet.name, agent) }
                }
            }
            if !facets.projects.isEmpty, !facets.agents.isEmpty {
                Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.vertical, Space.s8)
            }
            if !facets.agents.isEmpty {
                section("Agent")
                row("All agents", pending: nil, selected: agent == nil) { apply(project, nil) }
                ForEach(facets.agents, id: \.name) { facet in
                    row(facet.name, pending: facet.pending, selected: agent == facet.name) { apply(project, facet.name) }
                }
            }
        }
        .padding(.vertical, Space.s8)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .padFont(.meta)
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, Space.s16)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ name: String, pending: Int?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: Space.s8) {
                Text(name)
                    .padFont(.body)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let pending, pending > 0 {
                    Text("\(pending)")
                        .padFont(.note)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: Space.s8)
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, Space.s16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel(pending.map { $0 > 0 ? "\(name), \($0) waiting" : name } ?? name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
