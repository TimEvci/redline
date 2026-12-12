import PhotosUI
import SwiftUI

enum WaveLibrarySection: CaseIterable {
    case reviews
    case drafts
    case sent

    var title: String {
        switch self {
        case .reviews: "Reviews"
        case .drafts: "Drafts"
        case .sent: "Sent"
        }
    }

    var symbol: String {
        switch self {
        case .reviews: "tray"
        case .drafts: "pencil"
        case .sent: "checkmark.circle"
        }
    }
}

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var section = WaveLibrarySection.reviews
    @State private var showSettings = false
    @State private var settingsAfterCover = false
    @State private var practicing = false
    @State private var pickingImage = false
    @State private var photo: PhotosPickerItem?
    @State private var localReview: LocalReview?
    @State private var failedImport = false
    @State private var showSample = false
    @State private var sidebarHidden = false
    @State private var drawerOpen = false
    @State private var searching = false
    @State private var query = ""
    @State private var filterOpen = false
    @State private var showAllReviewed = false
    @FocusState private var searchFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let safe = WindowInsets.merged(with: geo.safeAreaInsets)
                let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
                let wide = full.width >= 900
                ZStack(alignment: .topLeading) {
                    WaveInk.background
                    HStack(spacing: 0) {
                        if wide, !sidebarHidden {
                            sidebar { sidebarHidden = true }
                                .frame(width: 324)
                        }
                        panel(wide: wide, safe: safe, size: full)
                    }
                    if !wide { compactChrome(safe: safe, size: full) }
                    if filterOpen, showsFilter, let facets = model.facets {
                        filterOverlay(facets, safe: safe, size: full, wide: wide)
                    }
                }
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .ignoresSafeArea()
                .onChange(of: wide) { _, _ in
                    drawerOpen = false
                    filterOpen = false
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.showPushCard)
            .animation(.easeOut(duration: 0.15), value: filterOpen)
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: sidebarHidden)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: drawerOpen)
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
        .preferredColorScheme(.dark)
        .onChange(of: model.selection) { _, new in
            guard new != nil else { return }
            Haptics.selection()
            closeCovers()
        }
        .fullScreenCover(isPresented: $practicing, onDismiss: presentPendingSettings) {
            WaveWelcomePracticeFlow(
                openReviews: {
                    section = .reviews
                    practicing = false
                },
                close: { practicing = false }
            )
        }
        .fullScreenCover(isPresented: $showSample, onDismiss: presentPendingSettings) {
            SampleFlow(connected: !model.serverURL.isEmpty) { exit in
                if exit == .connect { settingsAfterCover = true }
                showSample = false
            }
        }
        .photosPicker(isPresented: $pickingImage, selection: $photo, matching: .images)
        .task(id: photo) {
            guard let photo else { return }
            let data = try? await photo.loadTransferable(type: Data.self)
            let image = await Task.detached(priority: .userInitiated) {
                data.flatMap { Composer.decode($0, maxDimension: 4096) }
            }.value
            guard !Task.isCancelled else { return }
            self.photo = nil
            if let image { localReview = LocalReview(image) } else { failedImport = true }
        }
        .overlay {
            if photo != nil { ProgressView("Opening image…").padding(24).background(.regularMaterial, in: Capsule()) }
        }
        .alert("Couldn’t open that image", isPresented: $failedImport) {
            Button("OK", role: .cancel) {}
        }
        .fullScreenCover(item: $localReview, onDismiss: presentPendingSettings) { review in
            WaveImageReview(review: review) { localReview = nil }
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
            guard link != nil else { return }
            if !practicing && !showSample && localReview == nil { showSettings = true }
        }
        .onChange(of: model.pendingPairing) { _, pending in
            if pending != nil { closeCovers() }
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

    private var waiting: [Item] { model.sortedItems.filter { !$0.isDone } }

    private var drafted: [Item] {
        waiting
            .filter { model.drafts[$0.id] != nil }
            .sorted { (model.drafts[$0.id] ?? .distantPast) > (model.drafts[$1.id] ?? .distantPast) }
    }

    private func matches(_ item: Item) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard searching, !text.isEmpty else { return true }
        return [item.title, item.project, item.agent].compactMap { $0 }.contains { $0.localizedStandardContains(text) }
    }

    private func closeCovers() {
        practicing = false
        showSample = false
    }

    private func presentPendingSettings() {
        guard settingsAfterCover || model.pairingURL != nil else { return }
        settingsAfterCover = false
        showSettings = true
    }

    private func sidebar(toggle: @escaping () -> Void) -> some View {
        let drafts = drafted.count
        return WaveLibrarySidebar(
            selected: section,
            counts: [.reviews: waiting.count - drafts, .drafts: drafts],
            projects: model.facets?.projects.map(\.name) ?? [],
            project: model.projectFilter,
            select: {
                Haptics.selection()
                section = $0
                drawerOpen = false
            },
            selectProject: { name in
                model.setFilter(project: model.projectFilter == name ? nil : name, agent: model.agentFilter)
                drawerOpen = false
            },
            settings: {
                drawerOpen = false
                showSettings = true
            },
            toggle: toggle
        )
    }

    private func panel(wide: Bool, safe: EdgeInsets, size: CGSize) -> some View {
        ZStack(alignment: .topTrailing) {
            (wide ? WaveInk.surface : WaveInk.background)
            if wide {
                WaveHeaderArt()
                    .frame(height: 106)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(wide: wide)
                        if searching { searchField.padding(.top, 20) }
                        if model.hasFilter {
                            WaveFilterChip(label: model.filterLabel) { model.clearFilter() }
                                .padding(.top, 12)
                        }
                        if model.showPushCard {
                            WavePushCard(turnOn: { Task { await model.enablePush() } }, notNow: { model.dismissPushCard() })
                                .padding(.top, 24)
                                .transition(.opacity)
                        }
                        content(wide: wide, height: size.height)
                        #if DEBUG
                        Color.clear.frame(height: 1).id(Self.bottomID)
                        #endif
                    }
                    .padding(.leading, wide ? 44 : (size.width < 600 ? 20 : 40) + safe.leading)
                    .padding(.trailing, wide ? 45 : (size.width < 600 ? 20 : 40) + safe.trailing)
                    .padding(.top, wide ? 43 : safe.top + 70)
                    .padding(.bottom, wide ? 48 : safe.bottom + 120)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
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
        }
        .clipShape(RoundedRectangle.smooth(wide ? 30 : 0))
        .padding(.top, wide ? max(34, safe.top + 10) : 0)
        .padding(.bottom, wide ? max(31, safe.bottom + 8) : 0)
        .padding(.leading, wide && sidebarHidden ? 16 + safe.leading : 0)
        .padding(.trailing, wide ? 16 + safe.trailing : 0)
    }

    private func header(wide: Bool) -> some View {
        HStack(spacing: 16) {
            if wide, sidebarHidden {
                WaveRoundButton(symbol: "sidebar.left", label: "Show sidebar", style: .quiet) { sidebarHidden = false }
            }
            Text(section.title)
                .font(WaveInk.font(wide ? 48 : 43, .bold))
                .tracking(-2)
                .foregroundStyle(WaveInk.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if showsFilter {
                WaveRoundButton(symbol: "line.3.horizontal.decrease", label: "Filter", style: model.hasFilter ? .light : .quiet) {
                    Haptics.selection()
                    filterOpen.toggle()
                }
                .accessibilityValue(model.hasFilter ? "On" : "Off")
            }
            if !model.sortedItems.isEmpty {
                WaveRoundButton(symbol: searching ? "xmark" : "magnifyingglass", label: searching ? "Close search" : "Search", style: .light) {
                    searching.toggle()
                    searchFocused = searching
                    if !searching { query = "" }
                }
            }
            if wide { addMenu }
        }
        .frame(minHeight: 50)
        .background(alignment: .trailing) {
            if !wide {
                WaveSidebarArt()
                    .frame(width: 200, height: 120)
                    .offset(x: 20)
                    .opacity(model.sortedItems.isEmpty ? 1 : 0.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Open image", systemImage: "photo") { pickingImage = true }
            Button("Practice a review", systemImage: "scribble") { practicing = true }
            Button("Open sample review", systemImage: "photo") { showSample = true }
            if model.t3.signedIn || !model.serverURL.isEmpty {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            } else {
                Button("Connect T3 Code", systemImage: "link") { showSettings = true }
            }
        } label: {
            WaveRoundLabel(symbol: "plus", style: .accent)
        }
        .accessibilityLabel("Add")
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(WaveInk.secondary).accessibilityHidden(true)
            TextField("Search reviews", text: $query)
                .font(WaveInk.font(19, .medium))
                .foregroundStyle(WaveInk.text)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 50)
        .background(Theme.surface, in: Capsule())
    }

    @ViewBuilder
    private func content(wide: Bool, height: CGFloat) -> some View {
        let empty = max(400, height - 200)
        if model.serverURL.isEmpty {
            if section == .reviews {
                emptyState(connected: false).frame(maxWidth: .infinity, minHeight: empty)
            } else {
                sectionEmpty.frame(maxWidth: .infinity, minHeight: empty)
            }
        } else {
            switch model.state {
            case .loading where model.items.isEmpty:
                WaveLibrarySkeleton().padding(.top, 40)
            case .failed(let message) where model.items.isEmpty:
                WaveUnreachableState(message: message, url: model.serverURL) {
                    Task { await model.refresh() }
                } openSettings: {
                    showSettings = true
                }
                .frame(maxWidth: .infinity, minHeight: empty)
            default:
                if model.sortedItems.isEmpty, model.hasFilter {
                    WaveFilteredEmpty(label: model.filterLabel) { model.clearFilter() }
                        .frame(maxWidth: .infinity, minHeight: empty)
                } else if model.sortedItems.isEmpty, section == .reviews {
                    emptyState(connected: true).frame(maxWidth: .infinity, minHeight: empty)
                } else {
                    library(wide: wide)
                }
            }
        }
    }

    private func emptyState(connected: Bool) -> some View {
        WaveLibraryEmpty(
            host: connected ? model.host : nil,
            t3Host: model.t3.host,
            openImage: { pickingImage = true },
            sample: { practicing = true },
            connectT3: { showSettings = true }
        )
    }

    private var sectionEmpty: some View {
        let text = switch section {
        case .reviews: ("All clear", "Nothing is waiting for you.")
        case .drafts: ("No drafts", "Reviews you start and do not send stay here.")
        case .sent: ("Nothing sent yet", "Reviews you send to your agent stay here.")
        }
        return WaveLibraryMessage(
            title: searching && !query.isEmpty ? "No matches" : text.0,
            detail: searching && !query.isEmpty ? "Try another word." : text.1
        )
    }

    @ViewBuilder
    private func library(wide: Bool) -> some View {
        #if DEBUG
        let _ = Trace.sinceLaunch("inbox cards")
        #endif
        switch section {
        case .reviews:
            let resume = drafted.first
            let rows = waiting.filter { $0.id != resume?.id && matches($0) }
            let featured = resume.flatMap { matches($0) ? $0 : nil }
            if let featured {
                label("Continue").padding(.top, 43).padding(.bottom, 16)
                opening(featured) {
                    WaveContinueCard(item: featured, api: model.api, draft: model.drafts[featured.id], wide: wide, zoom: zoom)
                }
            }
            if !rows.isEmpty {
                label("Waiting for you").padding(.top, featured == nil ? 43 : 52).padding(.bottom, 1)
                list(rows, wide: wide)
            }
            if featured == nil, rows.isEmpty {
                sectionEmpty.frame(maxWidth: .infinity, minHeight: 360)
            }
        case .drafts:
            let rows = drafted.filter(matches)
            if rows.isEmpty {
                sectionEmpty.frame(maxWidth: .infinity, minHeight: 360)
            } else {
                list(rows, wide: wide).padding(.top, 28)
            }
        case .sent:
            let done = model.sortedItems.filter { $0.isDone && matches($0) }
            if done.isEmpty {
                sectionEmpty.frame(maxWidth: .infinity, minHeight: 360)
            } else {
                list(showAllReviewed || searching ? done : Array(done.prefix(Self.reviewedLimit)), wide: wide)
                    .padding(.top, 28)
                if done.count > Self.reviewedLimit, !searching {
                    Button { showAllReviewed.toggle() } label: {
                        Text(showAllReviewed ? "Show fewer" : "Show all \(done.count)")
                            .font(WaveInk.font(17))
                            .foregroundStyle(WaveInk.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ChromePressStyle())
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(WaveInk.font(19, .bold))
            .foregroundStyle(WaveInk.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func list(_ items: [Item], wide: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id {
                    Rectangle().fill(WaveInk.secondary.opacity(0.22)).frame(height: 1)
                }
                opening(item) {
                    WaveLibraryRow(
                        item: item,
                        api: model.api,
                        isNew: !model.openedIDs.contains(item.id),
                        draft: model.drafts[item.id],
                        wide: wide,
                        zoom: zoom
                    )
                }
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: items.map(\.id))
    }

    private func opening<Label: View>(_ item: Item, @ViewBuilder label: () -> Label) -> some View {
        Button { model.selection = item.id } label: { label() }
            .buttonStyle(WaveCardPressStyle())
            .contextMenu {
                Button(role: .destructive) { model.delete(item) } label: {
                    SwiftUI.Label { Text("Delete") } icon: { Image.icon("trash") }
                }
            }
    }

    @ViewBuilder
    private func compactChrome(safe: EdgeInsets, size: CGSize) -> some View {
        HStack {
            WaveRoundButton(symbol: "sidebar.left", label: "Show sidebar", style: .quiet) { drawerOpen = true }
            Spacer()
            addMenu
        }
        .padding(.leading, 14 + safe.leading)
        .padding(.trailing, 14 + safe.trailing)
        .padding(.top, safe.top + 12)
        WaveLibraryTabBar(selected: section) {
            Haptics.selection()
            section = $0
        }
        .padding(.bottom, max(20, safe.bottom + 8))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        if drawerOpen {
            Button { drawerOpen = false } label: {
                WaveInk.background.opacity(0.7)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close sidebar")
            .transition(.opacity)
            sidebar { drawerOpen = false }
                .frame(width: min(324, size.width))
                .accessibilityAddTraits(.isModal)
                .transition(reduceMotion ? .opacity : .move(edge: .leading))
        }
    }

    private func filterOverlay(_ facets: Facets, safe: EdgeInsets, size: CGSize, wide: Bool) -> some View {
        let top = wide ? max(34, safe.top + 10) + 101 : safe.top + 128
        return ZStack(alignment: .topTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { filterOpen = false }
                .accessibilityHidden(true)
            WaveFilterPanel(facets: facets, project: model.projectFilter, agent: model.agentFilter, maxHeight: size.height - top - safe.bottom - 24) {
                model.setFilter(project: $0, agent: $1)
                filterOpen = false
            }
            .padding(.top, top)
            .padding(.trailing, (wide ? 61 : 20) + safe.trailing)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .topTrailing)))
        }
        .frame(width: size.width, height: size.height, alignment: .topTrailing)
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
