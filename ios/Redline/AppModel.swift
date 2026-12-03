import Foundation
import Observation
import OSLog
import SwiftUI
import UIKit
import UserNotifications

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
            pushAvailable = false
            Task { await postDevice() }
        }
    }
    var pairingURL: String?
    private(set) var items: [Item] = []
    private(set) var state: LoadState = .loading
    private(set) var toast: Toast?
    var selection: Item.ID?
    private(set) var pushAvailable = false
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var pushCardDismissed = UserDefaults.standard.bool(forKey: "pushCardDismissed")

    @ObservationIgnored private var deviceToken: String?
    @ObservationIgnored private let log = Logger(subsystem: "dev.tevci.redline", category: "push")

    private var hidden: Set<String> = []
    @ObservationIgnored private var pendingDeletes: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    #if DEBUG
    let debugAutoSend = UserDefaults.standard.bool(forKey: "RedlineDebugAutoSend")
    let debugAutoSendDelay = UserDefaults.standard.double(forKey: "RedlineDebugAutoSendDelay")
    let debugLoadDelay = UserDefaults.standard.double(forKey: "RedlineDebugLoadDelay")
    let debugOpenDone = UserDefaults.standard.bool(forKey: "RedlineDebugOpenDone")
    let debugSetupURL = UserDefaults.standard.string(forKey: "RedlineDebugSetupURL")
    let debugOpenItem = UserDefaults.standard.string(forKey: "RedlineDebugOpenItem")
    private var debugOpened = false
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
        #if DEBUG
        if let raw = defaults.string(forKey: "RedlineDebugOpenURL"), let url = URL(string: raw) {
            handleConnect(url)
        }
        #endif
    }

    nonisolated static func pairingTarget(link: URL) -> String? {
        guard link.scheme == "redline", link.host() == "connect",
              let target = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
              !target.isEmpty
        else { return nil }
        return target
    }

    nonisolated static func pairingTarget(scanned payload: String) -> String? {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = URL(string: text) else { return nil }
        if let target = pairingTarget(link: link) { return target }
        guard let scheme = link.scheme?.lowercased(), scheme == "http" || scheme == "https",
              link.host() != nil
        else { return nil }
        return text
    }

    func handleConnect(_ link: URL) {
        if let target = Self.pairingTarget(link: link) { pairingURL = target }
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
            if !debugOpened, let id = debugOpenItem {
                debugOpened = true
                Task { await open(itemId: id) }
            }
            #endif
        } catch is CancellationError {
            return
        } catch {
            guard requested == serverURL else { return }
            state = .failed(Plain.message(error))
        }
    }

    var showPushCard: Bool {
        pushAvailable && authorization == .notDetermined && !pushCardDismissed
    }

    var pushEnabled: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    func syncPush(register: Bool = false) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorization = settings.authorizationStatus
        if register, pushEnabled { UIApplication.shared.registerForRemoteNotifications() }
        guard !serverURL.isEmpty else { return }
        let requested = serverURL
        let available = (try? await api.health().push) ?? false
        if requested == serverURL { pushAvailable = available }
    }

    func enablePush() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            log.error("Authorization request failed: \(error.localizedDescription)")
        }
        await syncPush(register: true)
    }

    func dismissPushCard() {
        UserDefaults.standard.set(true, forKey: "pushCardDismissed")
        pushCardDismissed = true
    }

    func didRegister(token: Data) async {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
        await postDevice()
    }

    func postDevice() async {
        guard let token = deviceToken, !serverURL.isEmpty else { return }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        do {
            try await api.registerDevice(token: token, environment: environment, name: UIDevice.current.name)
        } catch {
            log.error("Device registration failed: \(error.localizedDescription)")
        }
    }

    func open(itemId: String) async {
        await refresh()
        if items.contains(where: { $0.id == itemId }) {
            selection = itemId
        } else {
            show("That review is no longer here.")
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
