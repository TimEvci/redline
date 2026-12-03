import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
                .navigationTitle("Redline")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    }
                }
        } detail: {
            if let item = model.selectedItem {
                ReviewView(item: item).id(item.id)
            } else {
                ContentUnavailableView("Select an item", systemImage: "pencil.and.scribble")
            }
        }
        .sheet(isPresented: $showSettings) {
            SetupView(
                initialURL: model.serverURL,
                onCancel: { showSettings = false },
                onSave: {
                    if $0 != model.serverURL { model.serverURL = $0 }
                    showSettings = false
                }
            )
        }
        .task(id: model.serverURL) { await model.poll() }
    }

    @ViewBuilder
    private var sidebar: some View {
        @Bindable var model = model
        switch model.state {
        case .loading where model.items.isEmpty:
            ProgressView("Loading")
        case .failed(let message) where model.items.isEmpty:
            ContentUnavailableView {
                Label("Server unreachable", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") { Task { await model.refresh() } }
                    .buttonStyle(.borderedProminent)
                Button("Settings") { showSettings = true }
            }
        default:
            if model.items.isEmpty {
                ContentUnavailableView("Nothing to review", systemImage: "tray")
            } else {
                List(model.sortedItems, selection: $model.selection) { item in
                    ItemRow(item: item)
                        .tag(item.id)
                        .swipeActions(edge: .trailing) {
                            Button("Delete", role: .destructive) { Task { await model.delete(item) } }
                        }
                }
                .refreshable { await model.refresh() }
            }
        }
    }
}

private struct ItemRow: View {
    let item: Item

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline)
                if !item.note.isEmpty {
                    Text(item.note).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if let date = item.date {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if item.isDone {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
        .padding(.vertical, 2)
        .opacity(item.isDone ? 0.5 : 1)
    }
}
