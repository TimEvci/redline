import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.showPushCard {
                    PushCard(turnOn: { Task { await model.enablePush() } }, notNow: { model.dismissPushCard() })
                        .padding(.horizontal, Space.screen)
                        .padding(.top, Space.s8)
                        .padding(.bottom, Space.s12)
                        .transition(.opacity)
                }
                content
            }
                .animation(.easeOut(duration: 0.2), value: model.showPushCard)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(Theme.surfaceSunken.ignoresSafeArea())
                .navigationTitle("Redline")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showSettings = true } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel("Settings")
                    }
                }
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
        .task(id: model.serverURL) { await model.poll() }
        .task(id: model.serverURL) { await model.syncPush() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.syncPush() } }
        }
    }

    @ViewBuilder
    private var content: some View {
        let visible = model.sortedItems
        switch model.state {
        case .loading where model.items.isEmpty:
            SkeletonList()
        case .failed(let message) where model.items.isEmpty:
            StateScroll {
                UnreachableState(message: message, url: model.serverURL) {
                    Task { await model.refresh() }
                } openSettings: {
                    showSettings = true
                }
            }
            .refreshable { await model.refresh() }
        default:
            if visible.isEmpty {
                StateScroll { EmptyInbox(host: model.host) }
                    .refreshable { await model.refresh() }
            } else {
                itemList(visible)
            }
        }
    }

    private func itemList(_ items: [Item]) -> some View {
        let waiting = items.filter { !$0.isDone }
        let done = items.filter(\.isDone)
        return List {
            if !waiting.isEmpty {
                Section {
                    rows(waiting)
                } header: {
                    SectionHeader(title: "Waiting", count: waiting.count)
                }
            }
            if !done.isEmpty {
                Section {
                    rows(done)
                } header: {
                    SectionHeader(title: "Done", count: nil)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.surfaceSunken)
        .refreshable { await model.refresh() }
    }

    private func rows(_ items: [Item]) -> some View {
        ForEach(items) { item in
            Button { model.selection = item.id } label: {
                ItemRow(item: item, api: model.api)
            }
            .buttonStyle(.plain)
                .listRowBackground(Theme.surfaceSunken)
                .listRowSeparatorTint(Theme.separator)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { model.delete(item) } label: { Label("Delete", systemImage: "trash") }
                        .tint(Theme.danger)
                }
        }
    }
}

private struct PushCard: View {
    let turnOn: () -> Void
    let notNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Know when a review waits")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Get a notification when an agent asks for your review.")
                    .font(.subheadline)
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
        .overlay(RoundedRectangle.smooth(Radius.card).stroke(Theme.separator, lineWidth: 1))
    }
}

private struct StateScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s48)
        }
        .background(Theme.surfaceSunken)
    }
}

private struct SectionHeader: View {
    let title: String
    let count: Int?

    var body: some View {
        HStack(spacing: Space.s8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            if let count {
                Text("\(count)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .textCase(nil)
        .accessibilityAddTraits(.isHeader)
        .accessibilityElement(children: .combine)
    }
}

private struct ItemRow: View {
    let item: Item
    let api: Api

    private var time: String { item.displayDate?.relativeLabel ?? "" }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            Thumbnail(item: item, api: api)
                .opacity(item.isDone ? 0.6 : 1)
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(item.isDone ? Theme.textSecondary : Theme.text)
                    .lineLimit(2)
                if !item.note.isEmpty {
                    Text(item.note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s8) {
                        item.statusLabel
                        if !time.isEmpty { Text("\u{00B7} \(time)") }
                    }
                    VStack(alignment: .leading, spacing: Space.s4) {
                        item.statusLabel
                        if !time.isEmpty { Text(time) }
                    }
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.s8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title), \(item.isDone ? "Sent" : "Waiting"), \(time)")
    }
}

private struct SkeletonList: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(alignment: .top, spacing: Space.s12) {
                    SkeletonBlock().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: Space.s8) {
                        SkeletonBlock(radius: 4).frame(height: 16)
                        SkeletonBlock(radius: 4).frame(height: 12).padding(.trailing, Space.s32)
                        SkeletonBlock(radius: 4).frame(width: 96, height: 10)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s12)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surfaceSunken)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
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
                .font(.display(.title2))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Text(url)
                .font(.mono(.footnote))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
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
                .font(.display(.title))
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("When an agent asks for a review, it lands here.")
                .font(.body)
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
                    .overlay(RoundedRectangle.smooth(Radius.field).stroke(Theme.separator, lineWidth: 1))
                Button {
                    UIPasteboard.general.string = Self.command
                    Haptics.selection()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, Space.s8)
            HStack(spacing: 6) {
                Circle().fill(Theme.success).frame(width: 6, height: 6)
                Text("Connected to \(host)")
                    .font(.mono(.footnote))
            }
            .foregroundStyle(Theme.textTertiary)
            .padding(.top, Space.s16)
            .accessibilityElement(children: .combine)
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
