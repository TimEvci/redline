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
    private static let onboardingKey = "completedOnboarding"
    private static let projectKey = "filterProject"
    private static let agentKey = "filterAgent"
    private static let undoWindow: Duration = .seconds(4)

    var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: Self.urlKey)
            SharedConfig.publishServerURL(serverURL)
            if oldValue != serverURL, !oldValue.isEmpty, let token = deviceToken {
                let old = Api(base: oldValue)
                Task { try? await old.unregisterDevice(token: token) }
            }
            items = []
            itemsTag = nil
            facets = nil
            selection = nil
            state = serverURL.isEmpty ? .loaded : .loading
            pushAvailable = false
            Task { await postDevice() }
        }
    }
    let t3 = T3Connection()
    var pairingURL: String?
    var pendingPairing: String?
    private(set) var items: [Item] = []
    private(set) var state: LoadState = .loading
    private(set) var toast: Toast?
    var selection: Item.ID? {
        didSet {
            selectedItem = selection.flatMap { id in items.first { $0.id == id } }
            if let selection { markOpened(selection) }
            #if DEBUG
            if selection != nil, selection != oldValue { Trace.begin("open canvas"); Trace.begin("open chrome") }
            #endif
        }
    }
    private(set) var selectedItem: Item?
    private(set) var drafts = AppModel.draftStamps()
    private(set) var openedIDs = Set(UserDefaults.standard.stringArray(forKey: "openedItemIDs") ?? [])
    private(set) var pushAvailable = false
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var pushCardDismissed = UserDefaults.standard.bool(forKey: "pushCardDismissed")
    private(set) var facets: Facets?
    private(set) var projectFilter: String? = UserDefaults.standard.string(forKey: "filterProject")
    private(set) var agentFilter: String? = UserDefaults.standard.string(forKey: "filterAgent")
    private(set) var onboarding: Bool

    @ObservationIgnored private var deviceToken: String?
    @ObservationIgnored private let log = Logger(subsystem: "dev.tevci.redline", category: "push")

    private var hidden: Set<String> = []
    @ObservationIgnored private var pendingDeletes: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var itemsTag: (query: String, etag: String)?
    @ObservationIgnored private var failures = 0

    #if DEBUG
    let debugAutoSend = UserDefaults.standard.bool(forKey: "RedlineDebugAutoSend")
    let debugDrawOnly = UserDefaults.standard.bool(forKey: "RedlineDebugDrawOnly")
    let debugAutoSendDelay = UserDefaults.standard.double(forKey: "RedlineDebugAutoSendDelay")
    let debugLoadDelay = UserDefaults.standard.double(forKey: "RedlineDebugLoadDelay")
    let debugOpenDone = UserDefaults.standard.bool(forKey: "RedlineDebugOpenDone")
    let debugSetupURL = UserDefaults.standard.string(forKey: "RedlineDebugSetupURL")
    let debugSettings = UserDefaults.standard.bool(forKey: "RedlineDebugSettings")
    let debugFilter = UserDefaults.standard.bool(forKey: "RedlineDebugFilter")
    let debugOpenItem = UserDefaults.standard.string(forKey: "RedlineDebugOpenItem")
    let debugOnboardingPage = UserDefaults.standard.integer(forKey: "RedlineDebugOnboardingPage")
    let debugSample = UserDefaults.standard.bool(forKey: "RedlineDebugSample")
    let debugWaves = UserDefaults.standard.bool(forKey: "RedlineDebugWaves")
    let debugPencilTap = UserDefaults.standard.bool(forKey: "RedlineDebugPencilTap")
    let debugPencilSqueeze = UserDefaults.standard.bool(forKey: "RedlineDebugPencilSqueeze")
    let debugHighlight = UserDefaults.standard.integer(forKey: "RedlineDebugHighlight")
    let debugAllPermissions = UserDefaults.standard.bool(forKey: "RedlineDebugAllPermissions")
    let debugDisclosure = UserDefaults.standard.bool(forKey: "RedlineDebugDisclosure")
    let debugVoice = UserDefaults.standard.string(forKey: "RedlineDebugVoice")
    let debugVoiceOnly = UserDefaults.standard.bool(forKey: "RedlineDebugVoiceOnly")
    let debugTools = UserDefaults.standard.bool(forKey: "RedlineDebugTools")
    let debugConnectHold = UserDefaults.standard.double(forKey: "RedlineDebugConnectHold")
    let debugScrollBottom = UserDefaults.standard.bool(forKey: "RedlineDebugScrollBottom")
    let debugStrokes = UserDefaults.standard.integer(forKey: "RedlineDebugStrokes")
    let debugDocument = UserDefaults.standard.bool(forKey: "RedlineDebugDocument")
    let debugScrollMode = UserDefaults.standard.bool(forKey: "RedlineDebugScrollMode")
    private var debugOpened = false
    private var autoOpened = false
    private var loadDelayed = false
    #endif

    var api: Api { Api(base: serverURL) }

    private func markOpened(_ id: String) {
        guard openedIDs.insert(id).inserted else { return }
        UserDefaults.standard.set(Array(openedIDs), forKey: "openedItemIDs")
    }

    private func pruneOpened(keeping live: Set<String>) {
        let kept = openedIDs.intersection(live)
        guard kept != openedIDs else { return }
        openedIDs = kept
        UserDefaults.standard.set(Array(kept), forKey: "openedItemIDs")
    }

    var visibleItems: [Item] { items.filter { !hidden.contains($0.id) } }

    var sortedItems: [Item] {
        let visible = visibleItems
        return visible.filter { !$0.isDone } + visible.filter(\.isDone)
    }

    var hasFilter: Bool { projectFilter != nil || agentFilter != nil }

    var filterLabel: String { [projectFilter, agentFilter].compactMap { $0 }.joined(separator: "\u{00A0}\u{00B7} ") }

    var filterAvailable: Bool {
        guard let facets else { return false }
        return !facets.isEmpty || hasFilter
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
        var stored = defaults.string(forKey: Self.urlKey) ?? ""
        #if DEBUG
        if defaults.bool(forKey: "RedlineDebugOffline") { stored = "" }
        #endif
        serverURL = stored
        #if DEBUG
        if !defaults.bool(forKey: "RedlineDebugOffline") { SharedConfig.publishServerURL(stored) }
        #else
        SharedConfig.publishServerURL(stored)
        #endif
        if !stored.isEmpty { defaults.set(true, forKey: Self.onboardingKey) }
        onboarding = !defaults.bool(forKey: Self.onboardingKey)
        if stored.isEmpty { state = .loaded }
        #if DEBUG
        if defaults.integer(forKey: "RedlineDebugOnboardingPage") > 0 || defaults.bool(forKey: "RedlineDebugSample") {
            onboarding = true
        }
        #endif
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
        if let target = Self.pairingTarget(link: link) { pendingPairing = target }
    }

    func confirmPairing() {
        pairingURL = pendingPairing
        pendingPairing = nil
    }

    func cancelPairing() { pendingPairing = nil }

    func refresh() async {
        guard !serverURL.isEmpty else { return }
        let requested = serverURL
        let project = projectFilter
        let agent = agentFilter
        #if DEBUG
        if !loadDelayed {
            loadDelayed = true
            if debugLoadDelay > 0 { try? await Task.sleep(for: .seconds(debugLoadDelay)) }
        }
        #endif
        #if DEBUG
        Trace.flush("renders since last poll")
        Trace.begin("poll")
        #endif
        let query = "\(requested)|\(project ?? "")|\(agent ?? "")"
        do {
            let page = try await api.items(project: project, agent: agent, etag: itemsTag?.query == query ? itemsTag?.etag : nil)
            #if DEBUG
            Trace.end("poll", page.map { "n=\($0.items.count)" } ?? "304")
            #endif
            guard requested == serverURL, project == projectFilter, agent == agentFilter else { return }
            failures = 0
            if state != .loaded { state = .loaded }
            guard let page else { return }
            itemsTag = page.etag.map { (query, $0) }
            let loaded = page.items
            if loaded != items { items = loaded }
            if project == nil, agent == nil {
                pruneOpened(keeping: Set(loaded.map(\.id)))
                ReviewArchive.prune(keeping: Set(loaded.map(\.id)))
                let stamps = Self.draftStamps()
                if stamps != drafts { drafts = stamps }
            }
            await refreshFacets(for: requested)
            #if DEBUG
            if !autoOpened {
                if debugDocument, let first = loaded.first(where: { $0.isDocument && !$0.isDone }) ?? loaded.first(where: \.isDocument) {
                    autoOpened = true
                    selection = first.id
                } else if debugAutoSend || debugStrokes > 0, let first = loaded.first(where: { !$0.isDone }) {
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
            failures += 1
            if state == .loading || failures > 1 { state = .failed(Plain.message(error)) }
        }
    }

    private static func draftStamps() -> [String: Date] {
        var stamps: [String: Date] = [:]
        for id in ReviewArchive.draftIDs() { stamps[id] = ReviewArchive.draftStamp(id) ?? .distantPast }
        return stamps
    }

    private func refreshFacets(for requested: String) async {
        do {
            let loaded = try await api.facets()
            guard requested == serverURL else { return }
            if loaded != facets { facets = loaded }
            if loaded == nil, hasFilter { clearFilter() }
        } catch {}
    }

    func setFilter(project: String?, agent: String?) {
        guard project != projectFilter || agent != agentFilter else { return }
        let defaults = UserDefaults.standard
        defaults.set(project, forKey: Self.projectKey)
        defaults.set(agent, forKey: Self.agentKey)
        projectFilter = project
        agentFilter = agent
        items = []
        itemsTag = nil
        state = serverURL.isEmpty ? .loaded : .loading
        Task { await refresh() }
    }

    func clearFilter() { setFilter(project: nil, agent: nil) }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
        if pairingURL == serverURL { pairingURL = nil }
        onboarding = false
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
        if !items.contains(where: { $0.id == itemId }), hasFilter {
            clearFilter()
            await refresh()
        }
        if items.contains(where: { $0.id == itemId }) {
            selection = itemId
        } else {
            show("That review is no longer here.")
        }
    }

    func poll() async {
        guard !serverURL.isEmpty else { return }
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
            ReviewArchive.remove(item.id)
            drafts[item.id] = nil
            items.removeAll { $0.id == item.id }
            hidden.remove(item.id)
        } catch {
            hidden.remove(item.id)
            show("Couldn\u{2019}t delete \u{201C}\(item.title)\u{201D}")
        }
    }

    func setDraft(_ id: String, _ exists: Bool) {
        drafts[id] = exists ? (ReviewArchive.draftStamp(id) ?? .now) : nil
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
