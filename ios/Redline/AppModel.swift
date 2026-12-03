import Foundation
import Observation
import SwiftUI

enum LoadState: Equatable {
    case loading
    case loaded
    case failed(String)
}

@MainActor
@Observable
final class AppModel {
    private static let urlKey = "serverURL"
    private static let undoWindow: Duration = .seconds(4)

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
    private(set) var toast: Toast?
    var selection: Item.ID?

    private var hidden: Set<String> = []
    @ObservationIgnored private var pendingDeletes: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    #if DEBUG
    let debugAutoSend = UserDefaults.standard.bool(forKey: "RedlineDebugAutoSend")
    let debugAutoSendDelay = UserDefaults.standard.double(forKey: "RedlineDebugAutoSendDelay")
    let debugLoadDelay = UserDefaults.standard.double(forKey: "RedlineDebugLoadDelay")
    let debugOpenDone = UserDefaults.standard.bool(forKey: "RedlineDebugOpenDone")
    let debugSetupURL = UserDefaults.standard.string(forKey: "RedlineDebugSetupURL")
    private var autoOpened = false
    private var loadDelayed = false
    #endif

    var api: Api { Api(base: serverURL) }

    var visibleItems: [Item] { items.filter { !hidden.contains($0.id) } }

    var sortedItems: [Item] {
        let visible = visibleItems
        return visible.filter { !$0.isDone } + visible.filter(\.isDone)
    }

    var selectedItem: Item? {
        guard let selection else { return nil }
        return items.first { $0.id == selection }
    }

    var host: String {
        URL(string: serverURL)?.host() ?? serverURL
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
        #if DEBUG
        if !loadDelayed {
            loadDelayed = true
            if debugLoadDelay > 0 { try? await Task.sleep(for: .seconds(debugLoadDelay)) }
        }
        #endif
        do {
            let loaded = try await api.items()
            guard requested == serverURL else { return }
            items = loaded
            state = .loaded
            #if DEBUG
            if !autoOpened {
                if debugAutoSend, let first = loaded.first(where: { !$0.isDone }) {
                    autoOpened = true
                    selection = first.id
                } else if debugOpenDone, let first = loaded.first(where: \.isDone) {
                    autoOpened = true
                    selection = first.id
                }
            }
            #endif
        } catch is CancellationError {
            return
        } catch {
            guard requested == serverURL else { return }
            state = .failed(Plain.message(error))
        }
    }

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func delete(_ item: Item) {
        hidden.insert(item.id)
        if selection == item.id { selection = nil }
        pendingDeletes[item.id]?.cancel()
        pendingDeletes[item.id] = Task {
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled else { return }
            await commitDelete(item)
        }
        show("Deleted \u{201C}\(item.title)\u{201D}", actionTitle: "Undo", duration: Self.undoWindow) { [weak self] in
            self?.undoDelete(item)
        }
    }

    private func undoDelete(_ item: Item) {
        pendingDeletes[item.id]?.cancel()
        pendingDeletes[item.id] = nil
        hidden.remove(item.id)
        dismissToast()
        Haptics.light()
    }

    private func commitDelete(_ item: Item) async {
        pendingDeletes[item.id] = nil
        do {
            try await api.delete(item.id)
            items.removeAll { $0.id == item.id }
            hidden.remove(item.id)
        } catch {
            hidden.remove(item.id)
            show("Couldn\u{2019}t delete \u{201C}\(item.title)\u{201D}")
        }
    }

    func sendSucceeded() async {
        Haptics.success()
        selection = nil
        show("Sent to your agent")
        await refresh()
    }

    func show(
        _ message: String,
        actionTitle: String? = nil,
        duration: Duration = .seconds(2.5),
        action: (@MainActor () -> Void)? = nil
    ) {
        toastTask?.cancel()
        toast = Toast(message: message, actionTitle: actionTitle, action: action)
        AccessibilityNotification.Announcement(message).post()
        toastTask = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }
}
