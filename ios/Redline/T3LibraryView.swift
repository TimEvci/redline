import SwiftUI

struct T3LibraryFilter: Equatable {
    var query = ""
    var projectId: String?
    var settled = false

    func apply(_ threads: [T3Thread], projects: [T3Project]) -> [T3Thread] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let titles = Dictionary(projects.map { ($0.id, $0.title.lowercased()) }, uniquingKeysWith: { a, _ in a })
        return threads
            .filter { settled ? true : $0.settled != true }
            .filter { projectId == nil || $0.projectId == projectId }
            .filter { t in
                q.isEmpty || t.title.lowercased().contains(q) || t.threadId.lowercased() == q || (titles[t.projectId]?.contains(q) ?? false)
            }
            .sorted { a, b in
                if (a.pinned == true) != (b.pinned == true) { return a.pinned == true }
                return (a.updatedAt ?? "") > (b.updatedAt ?? "")
            }
    }

    #if DEBUG
    static func verify() {
        func t(_ id: String, _ p: String, _ title: String, _ at: String, settled: Bool = false) -> T3Thread {
            T3Thread(threadId: id, projectId: p, title: title, status: "idle", model: "", link: nil, waitingForInput: nil,
                     updatedAt: at, settled: settled, pinned: nil)
        }
        let all = [t("a", "p1", "Header polish", "2026-12-01"), t("b", "p2", "Login bug", "2026-12-03"),
                   t("c", "p1", "Old work", "2026-11-01", settled: true)]
        let projects = [T3Project(id: "p1", title: "Redline"), T3Project(id: "p2", title: "Site")]
        assert(T3LibraryFilter().apply(all, projects: projects).map(\.threadId) == ["b", "a"], "newest first, settled hidden")
        assert(T3LibraryFilter(projectId: "p1").apply(all, projects: projects).map(\.threadId) == ["a"], "project filter")
        assert(T3LibraryFilter(query: "redline", settled: true).apply(all, projects: projects).map(\.threadId) == ["a", "c"], "project title search")
        assert(T3LibraryFilter(query: "b").apply(all, projects: projects).map(\.threadId) == ["b"], "exact id search")
    }
    #endif
}

struct T3LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var filter: T3LibraryFilter
    let open: (T3Thread) -> Void
    private var compact: Bool { sizeClass == .compact }

    var body: some View {
        let t3 = model.t3
        VStack(alignment: .leading, spacing: Space.s16) {
            if t3.signedIn {
                controls
                if let error = t3.loadError {
                    Text(error).font(WaveInk.font(16, .medium)).foregroundStyle(WaveInk.coral)
                }
                let list = filter.apply(t3.allThreads, projects: t3.projects)
                if list.isEmpty {
                    WaveLibraryMessage(
                        title: t3.loading ? "Loading threads\u{2026}" : "No threads",
                        detail: t3.loading ? "Reading your T3 Code threads." : "Nothing matches. Clear the search or pick another project."
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    let artwork = recentArtwork(list)
                    if artwork.count > 1 {
                        recentArtStrip(artwork)
                    }
                    Text("\(list.count) thread\(list.count == 1 ? "" : "s")")
                        .font(.mono(.footnote))
                        .foregroundStyle(WaveInk.secondary)
                        .accessibilityIdentifier("threadCount")
                    let pinned = list.filter { $0.pinned == true }
                    let rest = list.filter { $0.pinned != true }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !pinned.isEmpty {
                            group("Pinned", pinned)
                            if !rest.isEmpty {
                                Color.clear.frame(height: Space.s24).accessibilityHidden(true)
                                group("Recent", rest)
                            }
                        } else {
                            group(nil, rest)
                        }
                    }
                }
            }
        }
        .task(id: t3.signedIn) {
            if t3.signedIn, t3.threads.isEmpty { await t3.loadProjects() }
        }
        .task(id: filter.settled) {
            if filter.settled { await t3.loadSettled() }
        }
    }

    @ViewBuilder
    private func group(_ title: String?, _ threads: [T3Thread]) -> some View {
        if let title {
            Text(title)
                .font(WaveInk.font(17, .bold))
                .foregroundStyle(WaveInk.secondary)
                .padding(.bottom, Space.s8)
                .accessibilityAddTraits(.isHeader)
        }
        ForEach(Array(threads.enumerated()), id: \.element.threadId) { index, thread in
            row(thread)
            if index < threads.count - 1 {
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: Line.hairline)
                    .padding(.leading, thumbSize.width + Space.s20)
                    .accessibilityHidden(true)
            }
        }
    }

    private var controls: some View {
        let t3 = model.t3
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s8) {
                HStack(spacing: Space.s8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(WaveInk.secondary).accessibilityHidden(true)
                    TextField("Search threads", text: $filter.query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .font(WaveInk.font(18, .medium))
                        .foregroundStyle(WaveInk.text)
                        .accessibilityIdentifier("threadSearch")
                    if !filter.query.isEmpty {
                        Button { filter.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .foregroundStyle(WaveInk.secondary)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, filter.query.isEmpty ? 14 : 2)
                .frame(minHeight: 48)
                .background(WaveInk.background, in: RoundedRectangle.smooth(16))
                Button { Task { await t3.loadProjects() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(ChromePressStyle())
                .foregroundStyle(WaveInk.text)
                .disabled(t3.loading)
                .accessibilityLabel("Refresh threads")
            }
            HStack(spacing: Space.s8) {
                Menu {
                    Button { filter.projectId = nil } label: {
                        if filter.projectId == nil { Label("All projects", systemImage: "checkmark") } else { Text("All projects") }
                    }
                    ForEach(t3.projects, id: \.id) { project in
                        Button { filter.projectId = project.id } label: {
                            if filter.projectId == project.id { Label(project.title, systemImage: "checkmark") } else { Text(project.title) }
                        }
                    }
                } label: {
                    chip(filter.projectId.flatMap { t3.project($0)?.title } ?? "All projects", symbol: "folder", menu: true)
                }
                .accessibilityLabel("Project")
                Button { filter.settled.toggle() } label: {
                    chip(filter.settled ? "Showing settled" : "Active only", symbol: filter.settled ? "tray.full" : "tray", menu: false)
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityHint("Shows or hides settled threads")
                Spacer(minLength: 0)
            }
        }
    }

    private func chip(_ title: String, symbol: String, menu: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(title).lineLimit(1)
            if menu {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            }
        }
        .font(WaveInk.font(15, .bold))
        .foregroundStyle(WaveInk.text)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(WaveInk.background, in: Capsule())
    }

    private var thumbSize: CGSize { compact ? CGSize(width: 88, height: 66) : CGSize(width: 148, height: 100) }

    private func recentArtwork(_ threads: [T3Thread]) -> [(thread: T3Thread, image: UIImage)] {
        Array(threads.compactMap { thread in
            T3LibraryArtwork.loadedImage(model.device, threadId: thread.threadId).map { (thread, $0) }
        }.prefix(6))
    }

    private func recentArtStrip(_ artwork: [(thread: T3Thread, image: UIImage)]) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Recent artwork")
                .font(WaveInk.font(17, .bold))
                .foregroundStyle(WaveInk.secondary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s12) {
                    ForEach(artwork, id: \.thread.threadId) { entry in
                        Button { open(entry.thread) } label: {
                            VStack(alignment: .leading, spacing: Space.s8) {
                                T3ThreadArtwork(image: entry.image,
                                                title: model.t3.project(entry.thread.projectId)?.title ?? "Project",
                                                seed: entry.thread.projectId)
                                    .frame(width: compact ? 148 : 184, height: compact ? 100 : 124)
                                Text(entry.thread.title)
                                    .font(WaveInk.font(15, .bold))
                                    .foregroundStyle(WaveInk.text)
                                    .lineLimit(1)
                                    .frame(width: compact ? 148 : 184, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(T3LibraryPress())
                        .accessibilityLabel("\(entry.thread.title), recent artwork")
                        .accessibilityHint("Opens the thread")
                    }
                }
                .padding(.vertical, 2)
            }
            .contentMargins(.horizontal, 0)
        }
        .accessibilityIdentifier("recentArtworkStrip")
    }

    private func row(_ thread: T3Thread) -> some View {
        let project = model.t3.project(thread.projectId)?.title ?? "Project"
        let when = T3Relative.text(thread.updatedAt)
        let running = thread.status == "running" || thread.status == "starting"
        return Button { open(thread) } label: {
            HStack(alignment: .center, spacing: Space.s20) {
                T3ThreadArtwork(
                    image: T3LibraryArtwork.loadedImage(model.device, threadId: thread.threadId),
                    title: project,
                    seed: thread.projectId
                )
                .frame(width: thumbSize.width, height: thumbSize.height)
                VStack(alignment: .leading, spacing: 6) {
                    Text(thread.title)
                        .font(WaveInk.font(compact ? 19 : 22, .bold))
                        .tracking(-0.4)
                        .foregroundStyle(WaveInk.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if thread.pinned == true {
                            Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold))
                        }
                        Text(project)
                        if let when { Text("\u{00B7}"); Text(when) }
                    }
                    .font(WaveInk.font(compact ? 15 : 16, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .lineLimit(1)
                    if thread.blocked {
                        Label("Needs your answer", systemImage: "questionmark.bubble")
                            .font(WaveInk.font(15, .bold))
                            .foregroundStyle(WaveInk.coral)
                    } else if running {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(WaveInk.secondary)
                            Text("Working")
                        }
                        .font(WaveInk.font(15, .medium))
                        .foregroundStyle(WaveInk.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WaveInk.secondary.opacity(0.7))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Space.s12)
            .padding(.horizontal, Space.s8)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(T3LibraryPress())
        .padding(.horizontal, -Space.s8)
        .accessibilityLabel(label(thread, project: project, when: when, running: running))
        .accessibilityHint("Opens the thread")
    }

    private func label(_ thread: T3Thread, project: String, when: String?, running: Bool) -> String {
        var parts = [thread.title, project]
        if let when { parts.append(when) }
        if thread.pinned == true { parts.append("Pinned") }
        if thread.blocked { parts.append("Needs your answer") } else if running { parts.append("Working") }
        return parts.joined(separator: ", ")
    }
}

enum T3Relative {
    static func text(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return nil }
        return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }
}
