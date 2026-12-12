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
    @State private var practicing = false
    @State private var pickingImage = false
    @State private var photo: PhotosPickerItem?
    @State private var localReview: LocalReview?
    @State private var failedImport = false
    @State private var showSample = false
    @State private var sidebarHidden = false
    @State private var drawerOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .fullScreenCover(isPresented: $practicing) {
            WaveWelcomePracticeFlow(
                openReviews: {
                    section = .reviews
                    practicing = false
                },
                close: { practicing = false }
            )
        }
        .fullScreenCover(isPresented: $showSample) {
            SampleFlow { showSample = false }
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
        .fullScreenCover(item: $localReview) { review in
            WaveImageReview(review: review) { localReview = nil }
        }
        .sheet(isPresented: $showSettings) {
            SetupView { showSettings = false }
        }
        #if DEBUG
        .onAppear { if model.debugSettings { showSettings = true } }
        #endif
    }

    #if DEBUG
    private static let bottomID = "debugBottom"
    #endif

    private func sidebar(toggle: @escaping () -> Void) -> some View {
        WaveLibrarySidebar(
            selected: section,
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
                        content(height: size.height)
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
            if wide { addMenu }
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

    private var addMenu: some View {
        Menu {
            Button("Open image", systemImage: "photo") { pickingImage = true }
            Button("Practice a review", systemImage: "scribble") { practicing = true }
            Button("Open sample review", systemImage: "photo") { showSample = true }
            if model.t3.signedIn {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            } else {
                Button("Connect T3 Code", systemImage: "link") { showSettings = true }
            }
        } label: {
            WaveRoundLabel(symbol: "plus", style: .accent)
        }
        .accessibilityLabel("Add")
    }

    @ViewBuilder
    private func content(height: CGFloat) -> some View {
        let empty = max(400, height - 200)
        if section == .reviews {
            WaveLibraryEmpty(
                t3Host: model.t3.host,
                openImage: { pickingImage = true },
                sample: { practicing = true },
                connectT3: { showSettings = true }
            )
            .frame(maxWidth: .infinity, minHeight: empty)
        } else {
            sectionEmpty.frame(maxWidth: .infinity, minHeight: empty)
        }
    }

    private var sectionEmpty: some View {
        let text = switch section {
        case .reviews: ("All clear", "Nothing is waiting for you.")
        case .drafts: ("No drafts", "Reviews you start and do not send stay here.")
        case .sent: ("Nothing sent yet", "Reviews you send to your agent stay here.")
        }
        return WaveLibraryMessage(title: text.0, detail: text.1)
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
}
