import SwiftUI

struct GalleryMetrics {
    let size: CGSize
    let safe: EdgeInsets

    var phone: Bool { size.width < 500 }
    var landscape: Bool { size.width > size.height && !phone }
    var marginX: CGFloat { phone ? 16 : (landscape ? 44 : 28) }
    var left: CGFloat { (phone ? 36 : (landscape ? 92 : 52)) + safe.leading }
    var right: CGFloat { (phone ? 16 : (landscape ? 40 : 24)) + safe.trailing }
    var waitingColumns: Int { phone ? 1 : (landscape ? 3 : 2) }
    var waitingGap: CGFloat { phone ? 20 : (landscape ? 28 : 20) }
    var sentColumns: Int { phone ? 3 : (landscape ? 5 : 4) }
    var sentGap: CGFloat { phone ? 12 : (landscape ? 20 : 14) }
}

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let safe = WindowInsets.merged(with: geo.safeAreaInsets)
                let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
                let m = GalleryMetrics(size: full, safe: safe)
                ZStack(alignment: .topLeading) {
                    Theme.bg
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            header(m)
                            if model.showPushCard {
                                PushCard(turnOn: { Task { await model.enablePush() } }, notNow: { model.dismissPushCard() })
                                    .padding(.top, Space.s24)
                                    .transition(.opacity)
                            }
                            content(m, height: full.height - safe.top - safe.bottom)
                        }
                        .padding(.leading, m.left)
                        .padding(.trailing, m.right)
                        .padding(.top, 30 + m.safe.top)
                        .padding(.bottom, Space.s48)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .refreshable { await model.refresh() }
                    MarginLines(x: m.marginX, double: !m.phone)
                }
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .ignoresSafeArea()
            }
            .animation(.easeOut(duration: 0.2), value: model.showPushCard)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(
                item: Binding(
                    get: { model.selectedItem },
                    set: { model.selection = $0?.id }
                )
            ) { item in
                ReviewView(item: item).id(item.id)
            }
        }
        .onChange(of: model.selection) { _, new in
            if new != nil { Haptics.selection() }
        }
        .sheet(isPresented: $showSettings) {
            SetupView(
                initialURL: model.pairingURL ?? model.serverURL,
                fromLink: model.pairingURL != nil,
                onCancel: { showSettings = false },
                onSave: {
                    if $0 != model.serverURL { model.serverURL = $0 }
                    showSettings = false
                }
            )
            .id(model.pairingURL)
        }
        .onChange(of: showSettings) { _, shown in
            if !shown { model.pairingURL = nil }
        }
        .onChange(of: model.pairingURL, initial: true) { _, link in
            if link != nil { showSettings = true }
        }
        #if DEBUG
        .onAppear { if model.debugSettings { showSettings = true } }
        #endif
        .task(id: model.serverURL) { await model.poll() }
        .task(id: model.serverURL) { await model.syncPush() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.syncPush() } }
        }
    }

    private var showsFilter: Bool { model.filterAvailable && model.facets != nil }

    private func header(_ m: GalleryMetrics) -> some View {
        let items = model.sortedItems
        let waiting = items.filter { !$0.isDone }.count
        let sent = items.count - waiting
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s16) {
                Text("Redline")
                    .padFont(.wordmark)
                    .tracking(-0.6)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if !items.isEmpty, !m.phone {
                    Text("\(waiting) waiting \u{00B7} \(sent) sent")
                        .padFont(.note)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if showsFilter, let facets = model.facets {
                    FilterMenu(facets: facets, project: model.projectFilter, agent: model.agentFilter, iconOnly: m.phone) {
                        model.setFilter(project: $0, agent: $1)
                    }
                }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -13)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                .accessibilityLabel("Settings")
            }
            if model.hasFilter, !showsFilter {
                FilterLine(label: model.filterLabel) { model.clearFilter() }
            }
        }
    }

    @ViewBuilder
    private func content(_ m: GalleryMetrics, height: CGFloat) -> some View {
        let visible = model.sortedItems
        let empty = height - 200
        switch model.state {
        case .loading where model.items.isEmpty:
            SkeletonGrid(metrics: m).padding(.top, 36)
        case .failed(let message) where model.items.isEmpty:
            UnreachableState(message: message, url: model.serverURL) {
                Task { await model.refresh() }
            } openSettings: {
                showSettings = true
            }
            .frame(maxWidth: .infinity, minHeight: empty)
        default:
            if visible.isEmpty, model.hasFilter {
                FilteredEmpty(label: model.filterLabel) { model.clearFilter() }
                    .frame(maxWidth: .infinity, minHeight: empty)
            } else if visible.isEmpty {
                EmptyInbox(host: model.host)
                    .frame(maxWidth: .infinity, minHeight: empty)
            } else {
                gallery(visible, m)
            }
        }
    }

    private func gallery(_ items: [Item], _ m: GalleryMetrics) -> some View {
        let waiting = items.filter { !$0.isDone }
        let done = items.filter(\.isDone)
        return VStack(alignment: .leading, spacing: 36) {
            if !waiting.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: m.waitingGap, alignment: .top), count: m.waitingColumns),
                    alignment: .leading,
                    spacing: m.waitingGap
                ) {
                    ForEach(waiting) { item in
                        Button { model.selection = item.id } label: {
                            WaitingCard(item: item, api: model.api, isNew: !model.openedIDs.contains(item.id))
                        }
                        .buttonStyle(CardPressStyle())
                        .contextMenu { deleteAction(item) }
                    }
                }
            }
            if !done.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: Space.s12) {
                        Text("Sent")
                            .padFont(.label)
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                        Rectangle().fill(Theme.separator).frame(height: 1)
                    }
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: m.sentGap, alignment: .top), count: m.sentColumns),
                        alignment: .leading,
                        spacing: m.sentGap
                    ) {
                        ForEach(done) { item in
                            Button { model.selection = item.id } label: {
                                SentThumb(item: item, api: model.api)
                            }
                            .buttonStyle(CardPressStyle())
                            .contextMenu { deleteAction(item) }
                        }
                    }
                }
            }
        }
        .padding(.top, 36)
    }

    private func deleteAction(_ item: Item) -> some View {
        Button(role: .destructive) { model.delete(item) } label: {
            Label { Text("Delete") } icon: { Image.icon("trash") }
        }
    }
}

private struct CardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

private struct WaitingCard: View {
    let item: Item
    let api: Api
    let isNew: Bool

    private var time: String { item.displayDate?.relativeLabel ?? "" }

    private var meta: String {
        ([item.project, item.agent].compactMap { $0 } + [time]).filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Thumbnail(item: item, api: api, radius: Radius.thumb)
                .overlay(RoundedRectangle.smooth(Radius.thumb).strokeBorder(Theme.accent, lineWidth: 2))
                .shadow(color: Theme.shadow.opacity(0.16), radius: 14, y: 10)
                .overlay(alignment: .topTrailing) {
                    Text("new")
                        .padFont(.scribble)
                        .foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(-6))
                        .padding(.top, 8)
                        .padding(.trailing, 10)
                        .opacity(isNew ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: isNew)
                        .accessibilityHidden(true)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .padFont(.cardTitle)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if !meta.isEmpty {
                    Text(meta)
                        .padFont(.meta)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (["Waiting", item.title, item.project, item.agent, time].compactMap { $0 }.filter { !$0.isEmpty })
                .joined(separator: ", ")
        )
    }
}

private struct SentThumb: View {
    let item: Item
    let api: Api

    var body: some View {
        Thumbnail(item: item, api: api, radius: 5)
            .opacity(0.55)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                (["Sent", item.title, item.displayDate?.relativeLabel].compactMap { $0 }.filter { !$0.isEmpty })
                    .joined(separator: ", ")
            )
    }
}

private struct SkeletonGrid: View {
    let metrics: GalleryMetrics

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: metrics.waitingGap, alignment: .top), count: metrics.waitingColumns),
            spacing: metrics.waitingGap
        ) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonBlock(radius: Radius.thumb, fill: Theme.surfaceSunken)
                        .aspectRatio(16 / 10, contentMode: .fit)
                    SkeletonBlock(radius: 4, fill: Theme.surfaceSunken).frame(height: 14)
                    SkeletonBlock(radius: 4, fill: Theme.surfaceSunken).frame(width: 120, height: 10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

private struct PushCard: View {
    let turnOn: () -> Void
    let notNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Know when a review waits")
                    .padFont(.button)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Get a notification when an agent asks for your review.")
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Space.s12) {
                Button("Turn on", action: turnOn).buttonStyle(PrimaryButtonStyle())
                Button("Not now", action: notNow).buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s16)
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
    }
}

private struct FilterLine: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        HStack(spacing: Space.s8) {
            Text("Filtered: \(label)")
                .padFont(.meta)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Space.s8)
            Button("Clear", action: clear)
                .padFont(.label)
                .foregroundStyle(Theme.text)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .frame(minHeight: 32)
    }
}

private struct FilterMenu: View {
    let facets: Facets
    let project: String?
    let agent: String?
    let iconOnly: Bool
    let apply: (String?, String?) -> Void

    private var active: Bool { project != nil || agent != nil }

    private var title: String {
        active ? [project, agent].compactMap { $0 }.joined(separator: " \u{00B7} ") : "All projects"
    }

    private func count(_ facet: Facet) -> String {
        facet.pending == 0 ? "none waiting" : "\(facet.pending) waiting"
    }

    var body: some View {
        Menu {
            if !facets.projects.isEmpty {
                Section("Project") {
                    entry("All projects", selected: project == nil) { apply(nil, agent) }
                    ForEach(facets.projects, id: \.name) { facet in
                        entry("\(facet.name) \u{00B7} \(count(facet))", selected: project == facet.name) {
                            apply(facet.name, agent)
                        }
                    }
                }
            }
            if !facets.agents.isEmpty {
                Section("Agent") {
                    entry("All agents", selected: agent == nil) { apply(project, nil) }
                    ForEach(facets.agents, id: \.name) { facet in
                        entry("\(facet.name) \u{00B7} \(count(facet))", selected: agent == facet.name) {
                            apply(project, facet.name)
                        }
                    }
                }
            }
        } label: {
            Group {
                if iconOnly {
                    Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                        .font(.system(size: 18, weight: .medium))
                } else {
                    HStack(spacing: 4) {
                        Text(title).padFont(.meta).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                }
            }
            .foregroundStyle(active ? Theme.text : Theme.textSecondary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Filter")
        .accessibilityValue(project == nil && agent == nil ? "Off" : "On")
    }

    private func entry(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if selected {
                Label { Text(title) } icon: { Image.icon("checkmark") }
            } else {
                Text(title)
            }
        }
    }
}

private struct FilteredEmpty: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        VStack(spacing: Space.s12) {
            Text("Nothing waiting for \(label)")
                .padFont(.display)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Other reviews are hidden by this filter.")
                .padFont(.note)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Clear filter", action: clear)
                .buttonStyle(SecondaryButtonStyle())
                .padding(.top, Space.s12)
        }
        .frame(maxWidth: 360)
    }
}

private struct UnreachableState: View {
    let message: String
    let url: String
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: Space.s12) {
            Text("Can\u{2019}t reach your Mac")
                .padFont(.display)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .padFont(.note)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            ServerAddress(text: url, font: .mono(.footnote), color: Theme.textTertiary)
            VStack(spacing: Space.s12) {
                Button("Try again", action: retry).buttonStyle(PrimaryButtonStyle(fullWidth: true))
                Button("Server settings", action: openSettings).buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
            .padding(.top, Space.s12)
        }
        .frame(maxWidth: 360)
    }
}

private struct EmptyInbox: View {
    let host: String
    @State private var progress: CGFloat = 0
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let command = "redline request screenshot.png"

    var body: some View {
        VStack(spacing: Space.s16) {
            StrokeMark(width: 96, progress: progress)
                .padding(.bottom, Space.s8)
            Text("Nothing waiting")
                .padFont(.display)
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("When an agent asks for a review, it lands here.")
                .padFont(.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            VStack(spacing: Space.s12) {
                Text(Self.command)
                    .font(.mono(.callout))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity)
                    .background(Theme.surface, in: RoundedRectangle.smooth(Radius.field))
                    .hairlineBorder(RoundedRectangle.smooth(Radius.field))
                Button {
                    UIPasteboard.general.string = Self.command
                    Haptics.selection()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                } label: {
                    Label {
                        Text(copied ? "Copied" : "Copy")
                    } icon: {
                        Image.icon(copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, Space.s8)
            HStack(spacing: Space.s8) {
                Circle().fill(Theme.success).frame(width: 6, height: 6)
                Text("Connected to")
                    .font(.mono(.footnote))
                    .foregroundStyle(Theme.textTertiary)
                ServerAddress(text: host, font: .mono(.footnote), color: Theme.textTertiary)
            }
            .padding(.top, Space.s16)
        }
        .frame(maxWidth: 360)
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            }
        }
    }
}
