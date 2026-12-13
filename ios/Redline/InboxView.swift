import SwiftUI

enum WaveLibrarySection: CaseIterable {
    case threads
    case drafts
    case sent

    var title: String {
        switch self {
        case .threads: "Threads"
        case .drafts: "Drafts"
        case .sent: "Sent"
        }
    }

    var symbol: String {
        switch self {
        case .threads: "bubble.left.and.text.bubble.right"
        case .drafts: "pencil"
        case .sent: "checkmark.circle"
        }
    }
}

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var section = WaveLibrarySection.threads
    @State private var filter = T3LibraryFilter()
    @State private var openThread: T3Thread?
    #if DEBUG
    @State private var debugLoop = false
    #endif
    @State private var showSettings = false
    @State private var localReview: LocalReview?
    @State private var sidebarHidden = false
    @State private var drawerOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.t3.signedIn || showSettings || openThread != nil || localReview != nil {
                library
            } else {
                OnboardingView()
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.t3.signedIn)
        .preferredColorScheme(.dark)
    }

    private var library: some View {
        NavigationStack {
            GeometryReader { geo in
                let safe = WindowInsets.merged(with: geo.safeAreaInsets)
                let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
                let wide = full.width >= 900
                ZStack(alignment: .topLeading) {
                    WaveInk.background
                    HStack(spacing: 0) {
                        if wide, !sidebarHidden {
                            sidebar(top: max(34, safe.top + 10) + 49) { sidebarHidden = true }
                                .frame(width: 324)
                        }
                        panel(wide: wide, safe: safe, size: full)
                    }
                    if !wide { compactChrome(safe: safe, size: full) }
                }
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .ignoresSafeArea()
                .onChange(of: wide) { _, _ in drawerOpen = false }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: sidebarHidden)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: drawerOpen)
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(item: $localReview) { review in
            let entry = review.recovery?.entry
            if let source = entry?.source {
                T3ReviewFlow(target: T3ReviewTarget(review: review), threadId: source.threadId) { localReview = nil }
            } else {
                WaveImageReview(review: review, threadId: entry?.thread) { localReview = nil }
            }
        }
        .sheet(isPresented: $showSettings) {
            SetupView { showSettings = false }
                .onChange(of: model.t3.state) { _, state in
                    if case .signedOut = state { showSettings = false }
                }
        }
        .fullScreenCover(item: $openThread) { thread in
            T3ThreadView(thread: thread) { openThread = nil }
        }
        #if DEBUG
        .onAppear {
            if model.debugSettings { showSettings = true }
            if let q = model.debugLibraryQuery { filter.query = q }
            if T3DebugLoop.enabled { Task { try? await Task.sleep(for: .milliseconds(300)); debugLoop = true } }
        }
        .task(id: model.t3.threads.count) {
            guard openThread == nil, let id = model.debugOpenThread, let thread = model.t3.thread(id) else { return }
            openThread = thread
        }
        .fullScreenCover(isPresented: $debugLoop) {
            T3ReviewFlow(target: T3DebugLoop.target(), threadId: T3DebugLoop.threadId) { debugLoop = false }
        }
        #endif
    }

    #if DEBUG
    private static let bottomID = "debugBottom"
    #endif

    private func sidebar(top: CGFloat = 58, toggle: @escaping () -> Void) -> some View {
        WaveLibrarySidebar(
            top: top, selected: section,
            select: {
                Haptics.selection()
                section = $0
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
                            .contentTransition(.opacity)
                            .padding(.bottom, wide ? 22 : 16)
                        content(height: size.height)
                            .id(section)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                        #if DEBUG
                        Color.clear.frame(height: 1).id(Self.bottomID)
                        #endif
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: section)
                    .padding(.leading, wide ? 44 : (size.width < 600 ? 20 : 40) + safe.leading)
                    .padding(.trailing, wide ? 44 : (size.width < 600 ? 20 : 40) + safe.trailing)
                    .padding(.top, wide ? 40 : safe.top + 70)
                    .padding(.bottom, wide ? 48 : safe.bottom + 120)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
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
            if wide && sidebarHidden { settingsButton }
        }
        .frame(minHeight: 50)
        .background(alignment: .trailing) {
            if !wide {
                WaveSidebarArt()
                    .frame(width: 200, height: 120)
                    .offset(x: 20)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private var settingsButton: some View {
        WaveRoundButton(symbol: "gearshape", label: "Settings", style: .quiet) { showSettings = true }
    }

    @ViewBuilder
    private func content(height: CGFloat) -> some View {
        let empty = max(400, height - 200)
        if section == .threads {
            T3LibraryView(filter: $filter, open: { openThread = $0 })
                .frame(maxWidth: .infinity, minHeight: empty, alignment: .top)
        } else {
            SavedReviewList(sent: section == .sent) { localReview = $0 }
                .frame(maxWidth: .infinity, minHeight: empty, alignment: .top)
                .alert("Saved reviews", isPresented: Binding(get: { model.library.error != nil }, set: { if !$0 { model.library.error = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(model.library.error ?? "") }
        }
    }

    @ViewBuilder
    private func compactChrome(safe: EdgeInsets, size: CGSize) -> some View {
        HStack {
            WaveRoundButton(symbol: "sidebar.left", label: "Show sidebar", style: .quiet) { drawerOpen = true }
            Spacer()
            settingsButton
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
}
