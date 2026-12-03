import Foundation
import Observation

enum LoadState: Equatable {
    case loading
    case loaded
    case failed(String)
}

@MainActor
@Observable
final class AppModel {
    private static let urlKey = "serverURL"

    var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: Self.urlKey)
            items = []
            selection = nil
            state = .loading
        }
    }
    private(set) var items: [Item] = []
    private(set) var state: LoadState = .loading
    var selection: Item.ID?

    #if DEBUG
    let debugAutoSend = UserDefaults.standard.bool(forKey: "RedlineDebugAutoSend")
    private var autoOpened = false
    #endif

    var api: Api { Api(base: serverURL) }

    var sortedItems: [Item] {
        items.filter { !$0.isDone } + items.filter(\.isDone)
    }

    var selectedItem: Item? {
        guard let selection else { return nil }
        return items.first { $0.id == selection }
    }

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        if let url = defaults.string(forKey: "RedlineServerURL"), !url.isEmpty {
            defaults.set(url, forKey: Self.urlKey)
        }
        #endif
        serverURL = defaults.string(forKey: Self.urlKey) ?? ""
    }

    func refresh() async {
        guard !serverURL.isEmpty else { return }
        let requested = serverURL
        do {
            let loaded = try await api.items()
            guard requested == serverURL else { return }
            items = loaded
            state = .loaded
            #if DEBUG
            if debugAutoSend, !autoOpened, let first = loaded.first(where: { !$0.isDone }) {
                autoOpened = true
                selection = first.id
            }
            #endif
        } catch is CancellationError {
            return
        } catch {
            guard requested == serverURL else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func delete(_ item: Item) async {
        let previous = items
        items.removeAll { $0.id == item.id }
        if selection == item.id { selection = nil }
        do {
            try await api.delete(item.id)
        } catch {
            items = previous
        }
    }
}
