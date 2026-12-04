import SwiftUI

struct GalleryMetrics {
    let size: CGSize
    let safe: EdgeInsets

    var phone: Bool { size.width < 500 }
    var landscape: Bool { size.width > size.height && !phone }
    var marginX: CGFloat { (phone ? 16 : (landscape ? 44 : 28)) + safe.leading }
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
    @State private var filterOpen = false
    @State private var showAllReviewed = false
    @ScaledMetric(relativeTo: .largeTitle) private var capHalf: CGFloat = 10
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let safe = WindowInsets.merged(with: geo.safeAreaInsets)
                let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
                let m = GalleryMetrics(size: full, safe: safe)
                ZStack(alignment: .topLeading) {
                    Theme.bg
                    ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            header(m)
                            if model.showPushCard {
                                PushCard(turnOn: { Task { await model.enablePush() } }, notNow: { model.dismissPushCard() })
                                    .padding(.top, Space.s24)
                                    .transition(.opacity)
                            }
                            content(m, height: full.height - safe.top - safe.bottom)
                            #if DEBUG
                            Color.clear.frame(height: 1).id(Self.bottomID)
                            #endif
                        }
                        .padding(.leading, m.left)
                        .padding(.trailing, m.right)
                        .padding(.top, 30 + m.safe.top)
                        .padding(.bottom, Space.s48)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .refreshable { await model.refresh() }
                    #if DEBUG
                    .task {
                        guard model.debugScrollBottom else { return }
                        try? await Task.sleep(for: .seconds(3))
                        let meter = FrameMeter()
                        meter.start()
                        withAnimation(.linear(duration: 4)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                        try? await Task.sleep(for: .seconds(4.5))
                        meter.stop("inbox scroll")
                    }
                    #endif
                    }
                    MarginLines(x: m.marginX, double: !m.phone, top: m.safe.top)
                    ZStack(alignment: .topTrailing) {
                        if filterOpen, showsFilter, let facets = model.facets {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { filterOpen = false }
                                .accessibilityHidden(true)
                            FilterPanel(facets: facets, project: model.projectFilter, agent: model.agentFilter, maxHeight: full.height - (30 + m.safe.top + 46) - m.safe.bottom - Space.s24) {
                                model.setFilter(project: $0, agent: $1)
                                filterOpen = false
                            }
                            .padding(.top, 30 + m.safe.top + 46)
                            .padding(.trailing, m.right + 34)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .topTrailing)))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .animation(.easeOut(duration: 0.15), value: filterOpen)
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
                    .zoomTransition(from: item.id, in: zoom, enabled: !reduceMotion)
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
        .task {
            guard model.debugFilter else { return }
            try? await Task.sleep(for: .seconds(2))
            filterOpen = true
        }
        #endif
        .task(id: model.serverURL) { await model.poll() }
        .task(id: model.serverURL) { await model.syncPush() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.syncPush() } }
        }
    }

    #if DEBUG
    private static let bottomID = "debugBottom"
    #endif

    private static let reviewedLimit = 12

    private var showsFilter: Bool {
        guard model.filterAvailable, let facets = model.facets else { return false }
        return facets.projects.count > 1 || facets.agents.count > 1
    }

    private func header(_ m: GalleryMetrics) -> some View {
        let items = model.sortedItems
        let waiting = items.filter { !$0.isDone }.count
        let capHalf = capHalf
        return VStack(alignment: .leading, spacing: Space.s8) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s16) {
                Wordmark()
                    .tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                if !items.isEmpty || model.hasFilter {
                    ReviewCount(waiting: waiting)
                    if model.hasFilter, !m.phone {
                        FilterChip(label: model.filterLabel) { model.clearFilter() }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    if showsFilter {
                        FilterButton(active: model.hasFilter, open: $filterOpen)
                    }
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ChromePressStyle())
                    .accessibilityLabel("Settings")
                }
                .padding(.trailing, -13)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + capHalf }
            }
            if m.phone, model.hasFilter {
                FilterChip(label: model.filterLabel) { model.clearFilter() }
            }
        }
        .transaction { $0.animation = nil }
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
        let shown = showAllReviewed ? done : Array(done.prefix(Self.reviewedLimit))
        return VStack(alignment: .leading, spacing: 36) {
            #if DEBUG
            let _ = Trace.sinceLaunch("inbox cards")
            #endif
            if !waiting.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: m.waitingGap, alignment: .top), count: m.waitingColumns),
                    alignment: .leading,
                    spacing: m.waitingGap
                ) {
                    ForEach(waiting) { item in
                        Button { model.selection = item.id } label: {
                            WaitingCard(
                                item: item,
                                api: model.api,
                                isNew: !model.openedIDs.contains(item.id),
                                draft: model.drafts[item.id],
                                zoom: zoom
                            )
                        }
                        .buttonStyle(CardPressStyle())
                        .contextMenu { deleteAction(item) }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
            }
            if !done.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: Space.s12) {
                        Text("Reviewed")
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
                        ForEach(shown) { item in
                            Button { model.selection = item.id } label: {
                                SentThumb(item: item, api: model.api, zoom: zoom)
                            }
                            .buttonStyle(CardPressStyle())
                            .contextMenu { deleteAction(item) }
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                        }
                    }
                    if done.count > Self.reviewedLimit {
                        Button { showAllReviewed.toggle() } label: {
                            Text(showAllReviewed ? "Show fewer" : "Show all \(done.count)")
                                .padFont(.label)
                                .foregroundStyle(Theme.textSecondary)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ChromePressStyle())
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.top, 36)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: waiting.map(\.id) + shown.map(\.id))
    }

    private func deleteAction(_ item: Item) -> some View {
        Button(role: .destructive) { model.delete(item) } label: {
            Label { Text("Delete") } icon: { Image.icon("trash") }
        }
    }
}

private extension View {
    @ViewBuilder
    func zoomTransition(from id: String, in namespace: Namespace.ID, enabled: Bool) -> some View {
        if enabled {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

private struct CardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

private struct WaitingCard: View {
    let item: Item
    let api: Api
    let isNew: Bool
    let draft: Date?
    let zoom: Namespace.ID
    @Environment(\.colorScheme) private var colorScheme

    private var hasDraft: Bool { draft != nil }

    private var time: String { item.displayDate?.relativeLabel ?? "" }

    private var meta: String {
        ([item.project, item.agent, pagesLabel].compactMap { $0 } + [time]).filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    }

    private var pagesLabel: String? {
        guard item.isDocument, let pages = item.pages else { return nil }
        return pages == 1 ? "1 page" : "\(pages) pages"
    }

    private var tag: String? { hasDraft ? "draft" : (isNew ? "new" : nil) }

    var body: some View {
        #if DEBUG
        let _ = Trace.bump("card")
        #endif
        VStack(alignment: .leading, spacing: 10) {
            Thumbnail(item: item, api: api, radius: Radius.thumb, draft: draft)
                .matchedTransitionSource(id: item.id, in: zoom)
                .overlay(alignment: .topTrailing) {
                    ScribbleTag(text: tag ?? "new")
                        .padding(.top, 8)
                        .padding(.trailing, 10)
                        .opacity(tag == nil ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: tag)
                        .accessibilityHidden(true)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .padFont(.cardTitle)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2, reservesSpace: true)
                if !meta.isEmpty {
                    Text(meta)
                        .padFont(.meta)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s8)
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        .overlay(alignment: .leading) {
            Capsule()
                .fill(Theme.accent)
                .frame(width: 3, height: 28)
                .offset(x: -1.5)
                .accessibilityHidden(true)
        }
        .shadow(color: Theme.shadow.opacity(colorScheme == .dark ? 0.45 : 0.16), radius: 14, y: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (["To review", hasDraft ? "Draft" : nil, item.title, item.project, item.agent, time].compactMap { $0 }.filter { !$0.isEmpty })
                .joined(separator: ", ")
        )
    }
}

private struct SentThumb: View {
    let item: Item
    let api: Api
    let zoom: Namespace.ID

    var body: some View {
        Thumbnail(item: item, api: api, radius: Radius.thumb)
            .matchedTransitionSource(id: item.id, in: zoom)
            .opacity(0.55)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                (["Reviewed", item.title, item.displayDate?.relativeLabel].compactMap { $0 }.filter { !$0.isEmpty })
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
                    SkeletonBlock(radius: Radius.block, fill: Theme.surfaceSunken).frame(height: 14)
                    SkeletonBlock(radius: Radius.block, fill: Theme.surfaceSunken).frame(width: 120, height: 10)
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

private struct ReviewCount: View {
    let waiting: Int

    var body: some View {
        Group {
            if waiting > 0 {
                Text("\(waiting) to review")
                    .padFont(.scribble)
                    .foregroundStyle(Theme.accent)
                    .overlay(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
                        WavyUnderline()
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .frame(height: 4)
                            .padding(.horizontal, 2)
                            .alignmentGuide(.firstTextBaseline) { $0[.top] - 3 }
                    }
            } else {
                Text("all clear")
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .lineLimit(1)
        .accessibilityLabel(waiting > 0 ? "\(waiting) to review" : "All clear")
    }
}

private struct WavyUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let waves = 3
        let step = rect.width / CGFloat(waves * 2)
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + 0.5))
        for i in 0..<(waves * 2) {
            let x = rect.minX + step * CGFloat(i + 1)
            let bend = i.isMultiple(of: 2) ? rect.minY : rect.maxY
            path.addQuadCurve(to: CGPoint(x: x, y: rect.midY + (i.isMultiple(of: 2) ? -0.5 : 0.5)), control: CGPoint(x: x - step / 2, y: bend))
        }
        return path
    }
}

private struct FilterChip: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            HStack(spacing: Space.s4) {
                Text(label)
                    .padFont(.meta)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Space.s12)
            .padding(.vertical, Space.s4)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Clear filter, \(label)")
    }
}

private struct FilterButton: View {
    let active: Bool
    @Binding var open: Bool

    var body: some View {
        Button {
            Haptics.selection()
            open.toggle()
        } label: {
            Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(active || open ? Theme.text : Theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Filter")
        .accessibilityValue(active ? "On" : "Off")
    }
}

private struct FilterPanel: View {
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
    @State private var copyTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let command = "redline request page.png"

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
                    copyTask?.cancel()
                    copyTask = Task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        copied = false
                    }
                } label: {
                    Label {
                        Text(copied ? "Copied" : "Copy")
                    } icon: {
                        Image.icon(copied ? "checkmark" : "doc.on.doc").symbolReplace(reduceMotion: reduceMotion)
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

struct ScribbleTag: View {
    let text: String

    var body: some View {
        Text(text)
            .padFont(.scribble)
            .foregroundStyle(Theme.accentInk)
            .padding(.horizontal, Space.s8)
            .padding(.vertical, 2)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.thumb))
            .rotationEffect(.degrees(-6))
    }
}
