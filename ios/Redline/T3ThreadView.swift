import PhotosUI
import SwiftUI

@MainActor
@Observable
final class T3ThreadText {
    private(set) var items: [T3Item] = []
    private(set) var full: [String: String] = [:]
    private(set) var loading = false
    private(set) var error: String?

    func load(threadId: String, connection: T3Connection) async {
        guard let reviewer = connection.reviewer, !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            items = try await reviewer.api.recentItems(threadId: threadId)
                .filter { ($0.type == "user_message" || $0.type == "assistant_message") && !($0.text ?? "").isEmpty }
            T3Log.library.info("thread text items=\(self.items.count, privacy: .public)")
        } catch T3Error.unauthorized {
            connection.expired()
        } catch {
            self.error = "Couldn\u{2019}t read this thread. \(T3Connection.describe(error))"
        }
    }

    func expand(_ item: T3Item, threadId: String, connection: T3Connection) async {
        guard let reviewer = connection.reviewer else { return }
        if let text = try? await reviewer.api.fullText(threadId: threadId, item: item) { full[item.itemId] = text }
    }

    func text(_ item: T3Item) -> String { full[item.itemId] ?? item.text ?? "" }
}

struct T3ThreadView: View {
    let thread: T3Thread
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var text = T3ThreadText()
    @State private var reviewing: T3ReviewTarget?
    @State private var pairing = false
    @State private var pickingImage = false
    @State private var photo: PhotosPickerItem?
    @State private var failedImport = false
    @State private var zoomSource: String?
    @Namespace private var zoom
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s24) {
                    header
                    work
                    messages
                }
                .padding(.horizontal, sizeClass == .compact ? 20 : 40)
                .padding(.vertical, 24)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(WaveInk.surface)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Threads", systemImage: "chevron.left", action: close) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Open image from Photos", systemImage: "photo") { pickingImage = true }
                        Button("Image access", systemImage: "ipad.and.arrow.forward") { pairing = true }
                        Button("Reload", systemImage: "arrow.clockwise") { Task { await reload() } }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More")
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await reload() }
        .onChange(of: model.device.paired) { _, paired in if paired { Task { await reloadDevice() } } }
        .sheet(isPresented: $pairing) { T3PairSheet { pairing = false } }
        .photosPicker(isPresented: $pickingImage, selection: $photo, matching: .images)
        .task(id: photo) {
            guard let photo else { return }
            let data = try? await photo.loadTransferable(type: Data.self)
            let image = await Task.detached(priority: .userInitiated) { data.flatMap { Composer.decode($0, maxDimension: 4096) } }.value
            self.photo = nil
            if let image {
                zoomSource = nil
                reviewing = T3ReviewTarget(image: image, title: "Photo")
            } else {
                failedImport = true
            }
        }
        .alert("Couldn\u{2019}t open that image", isPresented: $failedImport) { Button("OK", role: .cancel) {} }
        .fullScreenCover(item: $reviewing, onDismiss: { Task { await reloadDevice() } }) { target in
            T3ReviewFlow(target: target, threadId: thread.threadId) { reviewing = nil }
                .interactiveDismissDisabled()
                .modifier(T3ZoomDestination(source: zoomSource, namespace: zoom))
        }
    }

    private func reload() async {
        async let a: Void = text.load(threadId: thread.threadId, connection: model.t3)
        async let b: Void = reloadDevice()
        _ = await (a, b)
    }

    private func reloadDevice() async {
        await model.t3.loadEnvironment()
        await model.device.load(threadId: thread.threadId, mcpEnvironmentId: model.t3.environmentId)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.t3.project(thread.projectId)?.title ?? "Project")
                .font(WaveInk.font(17, .bold))
                .foregroundStyle(WaveInk.secondary)
            Text(thread.title)
                .font(WaveInk.font(sizeClass == .compact ? 32 : 40, .bold))
                .tracking(-1.2)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(WaveInk.text)
                .accessibilityAddTraits(.isHeader)
            if thread.blocked {
                Label("Needs your answer in T3 Code", systemImage: "questionmark.bubble")
                    .font(WaveInk.font(15, .bold))
                    .foregroundStyle(WaveInk.coral)
            }
        }
    }

    @ViewBuilder
    private var work: some View {
        let device = model.device
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Images and notes")
                .font(WaveInk.font(24, .bold))
                .foregroundStyle(WaveInk.text)
                .accessibilityAddTraits(.isHeader)
            if !device.paired {
                callout("Pair this iPad once to see the images and notes in this thread. It is read-only.",
                        action: "Set up image access") { pairing = true }
            } else if let problem = device.contentErrors[thread.threadId] {
                switch problem.fix {
                case .pair: callout(problem.message, action: "Image access") { pairing = true }
                case .retry: callout(problem.message, action: "Try again", icon: "arrow.clockwise") { Task { await reloadDevice() } }
                case .none: callout(problem.message)
                }
            } else if let content = device.contents[thread.threadId] {
                if content.items.isEmpty {
                    Text("No images or notes in this thread yet.")
                        .font(WaveInk.font(16, .medium))
                        .foregroundStyle(WaveInk.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 260 : 300), spacing: Space.s20)],
                              alignment: .leading, spacing: Space.s24) {
                        let repeats = T3AssetRepeat.marks(content.items, partial: content.partial)
                        ForEach(content.items.reversed()) { item in
                            T3AssetTile(item: item, threadId: thread.threadId, zoom: zoom, repeated: repeats[item.id]) { image in
                                zoomSource = item.id
                                reviewing = T3ReviewTarget(image: image, title: item.label,
                                                           source: T3ReviewSource(threadId: thread.threadId, itemId: item.id, label: item.label))
                            }
                        }
                    }
                }
                if content.partial { older }
            } else {
                ProgressView("Loading images\u{2026}").tint(WaveInk.text)
            }
            linked
        }
    }

    @ViewBuilder
    private var linked: some View {
        let paths = Array(Set(text.items.flatMap { T3LinkedFiles.paths(in: text.text($0)) })).sorted()
        if !paths.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Linked notes")
                    .font(WaveInk.font(19, .bold))
                    .foregroundStyle(WaveInk.text)
                    .accessibilityAddTraits(.isHeader)
                if model.device.credential?.readsLinkedFiles == true {
                    ForEach(paths, id: \.self) { path in T3LinkedFileRow(threadId: thread.threadId, path: path) }
                } else if model.device.native {
                    Text("\(paths.count) linked note\(paths.count == 1 ? "" : "s"). This pairing is older and cannot read files. Pair again to open them.")
                        .font(WaveInk.font(15, .medium))
                        .foregroundStyle(WaveInk.secondary)
                } else {
                    Text("\(paths.count) linked note\(paths.count == 1 ? "" : "s"). To open them, turn on linked notes when you pair. That allows reading any project file, so it is off by default.")
                        .font(WaveInk.font(15, .medium))
                        .foregroundStyle(WaveInk.secondary)
                }
            }
            .padding(.top, Space.s8)
        }
    }

    @ViewBuilder
    private var messages: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Conversation")
                .font(WaveInk.font(22, .bold))
                .foregroundStyle(WaveInk.text)
                .accessibilityAddTraits(.isHeader)
            if let error = text.error {
                Text(error).font(WaveInk.font(16, .medium)).foregroundStyle(WaveInk.coral)
            } else if text.loading && text.items.isEmpty {
                ProgressView("Reading the thread\u{2026}").tint(WaveInk.text)
            } else if text.items.isEmpty {
                Text("No messages yet.").font(WaveInk.font(16, .medium)).foregroundStyle(WaveInk.secondary)
            }
            ForEach(Array(text.items.reversed().enumerated()), id: \.element.itemId) { index, item in
                let agent = item.type == "assistant_message"
                VStack(alignment: .leading, spacing: Space.s8) {
                    if index > 0 {
                        Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.bottom, Space.s12).accessibilityHidden(true)
                    }
                    Text(agent ? "Agent" : "You")
                        .font(WaveInk.font(15, .bold))
                        .foregroundStyle(agent ? WaveInk.accent : WaveInk.secondary)
                        .accessibilityLabel(agent ? "Agent said" : "You said")
                        .accessibilityAddTraits(.isHeader)
                    T3MarkdownView(text: text.text(item))
                    if item.textTruncated, text.full[item.itemId] == nil {
                        Button("Show the full message") { Task { await text.expand(item, threadId: thread.threadId, connection: model.t3) } }
                            .font(WaveInk.font(15, .bold))
                            .foregroundStyle(WaveInk.text)
                            .frame(minHeight: 44)
                    }
                }
                .padding(.leading, agent ? 0 : Space.s16)
                .overlay(alignment: .leading) {
                    if !agent {
                        Capsule().fill(WaveInk.secondary.opacity(0.35)).frame(width: 2).padding(.top, index > 0 ? 26 : 0)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, Space.s8)
                .frame(maxWidth: 720, alignment: .leading)
            }
        }
    }

    private var older: some View {
        let device = model.device
        let loading = device.olderLoading.contains(thread.threadId)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Space.s12) {
                Text("Showing the newest part of this long thread.")
                    .font(WaveInk.font(15, .medium))
                    .foregroundStyle(WaveInk.secondary)
                Spacer(minLength: 0)
                if loading {
                    ProgressView().tint(WaveInk.text).frame(minWidth: 44, minHeight: 44)
                } else if device.contents[thread.threadId]?.canLoadOlder == true {
                    Button("Load older") { Task { await device.loadOlder(threadId: thread.threadId) } }
                        .font(WaveInk.font(15, .bold))
                        .foregroundStyle(WaveInk.accent)
                        .frame(minHeight: 44)
                }
            }
            if let error = device.olderErrors[thread.threadId] {
                Text(error).font(WaveInk.font(14, .medium)).foregroundStyle(WaveInk.coral)
            }
        }
    }

    private func callout(_ message: String, action: String? = nil, icon: String = "ipad.and.arrow.forward",
                         perform: @escaping () -> Void = {}) -> some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text(message)
                .font(WaveInk.font(17, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let action { WaveAction(action, icon: icon, action: perform).frame(maxWidth: 320) }
        }
        .padding(.vertical, Space.s8)
    }
}

struct T3AssetTile: View {
    let item: T3ContentItem
    let threadId: String
    var zoom: Namespace.ID? = nil
    var repeated: T3AssetRepeat? = nil
    let review: (UIImage) -> Void
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    init(item: T3ContentItem, threadId: String, zoom: Namespace.ID? = nil, repeated: T3AssetRepeat? = nil,
         review: @escaping (UIImage) -> Void) {
        self.item = item
        self.threadId = threadId
        self.zoom = zoom
        self.repeated = repeated
        self.review = review
    }

    private var originLine: String {
        guard let repeated else { return origin }
        return "\(origin) \u{00B7} \(repeated.text)"
    }

    private var symbol: String {
        item.kind == .markdown ? "doc.text" : item.fromAgent ? "sparkles" : "person.crop.square"
    }

    private var origin: String {
        if item.kind == .markdown { return "Note" }
        return item.fromAgent ? "From the agent" : "From you"
    }

    var body: some View {
        Group {
            if case .image(let image)? = model.device.asset(item, threadId: threadId) {
                Button { review(image) } label: {
                    VStack(alignment: .leading, spacing: Space.s12) {
                        artwork(image)
                        caption
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(T3LibraryPress())
                .accessibilityLabel([item.label, repeated?.text, origin].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Opens it for review")
            } else {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Group {
                        if item.kind == .image {
                            WaveInk.background
                                .aspectRatio(4 / 3, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .overlay { content }
                        } else {
                            content
                                .frame(maxWidth: .infinity, minHeight: 180, maxHeight: expanded ? nil : 240, alignment: .topLeading)
                                .background(WaveInk.background)
                        }
                    }
                    .clipShape(RoundedRectangle.smooth(16))
                    HStack(alignment: .center) {
                        caption
                        Spacer(minLength: 0)
                        if item.kind == .markdown {
                            Button(expanded ? "Less" : "More") { expanded.toggle() }
                                .font(WaveInk.font(15, .bold))
                                .foregroundStyle(WaveInk.text)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel(expanded ? "Show less of \(item.label)" : "Show more of \(item.label)")
                        }
                    }
                }
            }
        }
        .task(id: model.device.contents[threadId]?.updatedAt) { await model.device.load(item, threadId: threadId) }
    }

    private func artwork(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            ZStack {
                WaveInk.background
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
            .aspectRatio(4 / 3, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle.smooth(16))
            .overlay(RoundedRectangle.smooth(16).strokeBorder(WaveInk.text.opacity(0.08)))
            .modifier(T3ZoomSource(id: item.id, namespace: zoom))
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label)
                .font(WaveInk.font(17, .bold))
                .foregroundStyle(WaveInk.text)
                .lineLimit(1)
            Label(originLine, systemImage: symbol)
                .font(WaveInk.font(14, .medium))
                .foregroundStyle(WaveInk.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.device.asset(item, threadId: threadId) {
        case .image?:
            EmptyView()
        case .markdown(let text)?:
            ScrollView { T3MarkdownView(text: text, size: 15).padding(14) }.scrollDisabled(!expanded)
        case .failed(let message)?:
            Text(message).font(WaveInk.font(15, .medium)).foregroundStyle(WaveInk.coral).padding(14)
        case .loading?, nil:
            ProgressView().frame(maxWidth: .infinity, minHeight: item.kind == .image ? nil : 180).tint(WaveInk.text)
                .accessibilityLabel("Loading \(item.label)")
        }
    }
}

struct T3LinkedFileRow: View {
    let threadId: String
    let path: String
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        let key = T3DeviceLink.linkedKey(threadId: threadId, path: path)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                open.toggle()
                if open { Task { await model.device.loadLinked(threadId: threadId, path: path) } }
            } label: {
                HStack {
                    Label(path, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                }
                .font(WaveInk.font(15, .bold))
                .foregroundStyle(WaveInk.text)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressStyle())
            .task(id: open && model.device.assets[key] == nil) {
                if open { await model.device.loadLinked(threadId: threadId, path: path) }
            }
            if open {
                switch model.device.assets[key] {
                case .markdown(let text)?: T3MarkdownView(text: text, size: 15)
                case .failed(let message)?: Text(message).font(WaveInk.font(15, .medium)).foregroundStyle(WaveInk.coral)
                default: ProgressView().tint(WaveInk.text)
                }
            }
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Line.hairline).accessibilityHidden(true) }
    }
}
