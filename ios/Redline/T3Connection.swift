import Foundation
import Observation
import OSLog
import UIKit

enum T3Log {
    static let library = Logger(subsystem: "dev.tevci.redline", category: "t3")
}

@MainActor
@Observable
final class T3Connection {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(T3Credential)
        case paired(T3DeviceCredential)
    }

    private static let endpointKey = "t3Endpoint"
    private static let threadKey = "t3LastThread"

    var endpointText: String {
        didSet { UserDefaults.standard.set(endpointText, forKey: Self.endpointKey) }
    }
    private(set) var state = State.signedOut
    private(set) var message: String?
    private(set) var projects: [T3Project] = []
    private(set) var threads: [String: [T3Thread]] = [:]
    private(set) var loading = false
    private(set) var loadError: String?
    private(set) var lastThreadId = UserDefaults.standard.string(forKey: "t3LastThread")
    private(set) var settledThreads: [T3Thread] = []
    private(set) var loadedSettled = false
    private(set) var environmentId: String?

    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private let browser = T3BrowserSignIn()
    @ObservationIgnored private var stateBeforeSignIn: State?
    @ObservationIgnored private weak var device: T3DeviceLink?
    @ObservationIgnored private var pairTask: Task<T3DeviceCredential, Error>?

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        if defaults.bool(forKey: "RedlineDebugSetup") { endpointText = ""; return }
        if let debug = defaults.string(forKey: "RedlineT3Endpoint"), !debug.isEmpty { defaults.set(debug, forKey: Self.endpointKey) }
        #endif
        endpointText = defaults.string(forKey: Self.endpointKey) ?? ""
        if let saved = T3CredentialStore.load(), saved.endpoint == Self.endpoint(from: endpointText) {
            state = .signedIn(saved)
        }
    }

    var signedIn: Bool {
        switch state {
        case .signedIn, .paired: true
        case .signedOut, .signingIn: false
        }
    }

    var needsSupervisedAccess: Bool { credential?.readOnly == true }

    var credential: T3Credential? { if case .signedIn(let c) = state { c } else { nil } }

    var nativeCredential: T3DeviceCredential? { if case .paired(let c) = state { c } else { nil } }

    var host: String? {
        if let native = nativeCredential { return native.origin.host(percentEncoded: false) }
        return credential.flatMap { $0.endpoint.host(percentEncoded: false) }
    }

    var reviewer: T3Reviewer? {
        if let native = nativeCredential { return T3Reviewer(api: T3NativeClient(credential: native)) }
        guard let credential else { return nil }
        let token = credential.accessToken
        return T3Reviewer(api: T3Api(mcp: T3McpClient(endpoint: credential.endpoint, token: { token })))
    }

    func attach(_ device: T3DeviceLink) {
        self.device = device
        guard case .signedOut = state, let saved = device.credential, saved.native else { return }
        state = .paired(saved)
        environmentId = saved.environmentId
    }

    func connectDevice(_ target: T3PairingTarget, device: T3DeviceLink) async {
        guard case .signedOut = state else { return }
        self.device = device
        message = nil
        guard !target.hosted, target.origin.scheme?.lowercased() == "https" else {
            message = T3DeviceError.notDirect.message
            return
        }
        state = .signingIn
        let task = Task { try await T3DeviceClient.pair(target, profile: .native) }
        pairTask = task
        defer { pairTask = nil }
        do {
            let paired = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            guard !task.isCancelled else { throw CancellationError() }
            guard paired.native else { throw T3DeviceError.tooBroad(paired.permissions) }
            device.adopt(paired)
            state = .paired(paired)
            environmentId = paired.environmentId
            Haptics.success()
            await loadProjects()
        } catch {
            state = .signedOut
            message = switch error {
            case let e as T3DeviceError: e.message
            case is CancellationError: "Pairing cancelled."
            default: "Pairing failed. \(Self.describe(error))"
            }
        }
    }

    func deviceForgot(message: String?) {
        guard case .paired = state else { return }
        clear(message: message ?? "This iPad is no longer paired with T3 Code. Pair again.")
    }

    static func endpoint(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased() else { return nil }
        let loopback = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        guard scheme == "https" || (scheme == "http" && loopback) else { return nil }
        return url
    }

    var endpointProblem: String? {
        let trimmed = endpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Self.endpoint(from: trimmed) == nil ? "Use the https MCP URL from T3 Code. Plain http works only for localhost." : nil
    }

    func signIn(supervised: Bool = false, approved: (@MainActor () -> Void)? = nil) {
        guard state == .signedOut, let endpoint = Self.endpoint(from: endpointText) else { return }
        stateBeforeSignIn = state
        signIn(supervised: supervised, endpoint: endpoint, approved: approved)
    }

    func reconnectWithSupervisedAccess() {
        guard needsSupervisedAccess, case .signedIn(let current) = state else { return }
        endpointText = current.endpoint.absoluteString
        stateBeforeSignIn = state
        message = nil
        state = .signingIn
        signIn(supervised: true, endpoint: current.endpoint)
    }

    private func signIn(supervised: Bool, endpoint: URL, approved: (@MainActor () -> Void)? = nil) {
        message = nil
        state = .signingIn
        signInTask = Task {
            do {
                let credential = try await browser.signIn(endpoint: endpoint, supervised: supervised)
                try Task.checkCancellation()
                if supervised && credential.readOnly, case .signedIn = stateBeforeSignIn {
                    state = stateBeforeSignIn ?? .signedOut
                    message = "Select Supervised to enable sending."
                    stateBeforeSignIn = nil
                    signInTask = nil
                    return
                }
                T3CredentialStore.save(credential)
                state = .signedIn(credential)
                stateBeforeSignIn = nil
                Haptics.success()
                approved?()
                await loadProjects()
            } catch {
                let previousState = stateBeforeSignIn
                state = previousState ?? .signedOut
                stateBeforeSignIn = nil
                if supervised, case .signedIn = previousState, Self.wasAccessDeclined(error) {
                    message = "Supervised access was declined. Your current sign-in is still active."
                } else {
                    let retained = previousState.map { if case .signedIn = $0 { true } else { false } } ?? false
                    message = error is CancellationError ? (retained ? "Sign-in cancelled. Your current sign-in is still active." : "Sign-in cancelled.") : "Sign-in failed. \(Self.describe(error))"
                }
            }
            signInTask = nil
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        pairTask?.cancel()
        browser.cancel()
    }

    func signOut(message: String? = nil) {
        if case .paired = state {
            device?.forget(message: nil, notify: false)
            clear(message: message)
            return
        }
        T3CredentialStore.clear()
        clear(message: message)
    }

    private func clear(message: String?) {
        signInTask?.cancel()
        stateBeforeSignIn = nil
        state = .signedOut
        projects = []
        threads = [:]
        settledThreads = []
        loadedSettled = false
        environmentId = nil
        loadError = nil
        self.message = message
    }

    func expired() {
        if case .paired = state {
            signOut(message: "T3 Code ended this pairing. Pair again. Your review is kept.")
        } else {
            signOut(message: "Your T3 Code sign-in ended. Sign in again. Your review is kept.")
        }
    }

    func loadProjects() async {
        guard let reviewer, !loading else { return }
        loading = true
        loadError = nil
        defer { loading = false }
        do {
            let list = try await reviewer.api.projects()
            var all: [String: [T3Thread]] = [:]
            do {
                for thread in try await reviewer.api.allThreads() { all[thread.projectId, default: []].append(thread) }
            } catch T3Error.unauthorized {
                throw T3Error.unauthorized(resourceMetadata: nil)
            } catch {
                for project in list { all[project.id] = try await reviewer.api.threads(projectId: project.id) }
            }
            projects = list
            threads = all
            T3Log.library.info("library ready projects=\(list.count, privacy: .public) threads=\(all.values.reduce(0) { $0 + $1.count }, privacy: .public)")
            await loadEnvironment()
        } catch T3Error.unauthorized {
            expired()
        } catch {
            loadError = "Couldn\u{2019}t load threads. \(Self.describe(error))"
        }
    }

    func loadSettled() async {
        guard let reviewer, !loadedSettled else { return }
        do {
            settledThreads = try await reviewer.api.allThreads(settled: true)
            loadedSettled = true
        } catch T3Error.unauthorized {
            expired()
        } catch {
            loadError = "Couldn\u{2019}t load settled threads. \(Self.describe(error))"
        }
    }

    func loadEnvironment() async {
        if let native = nativeCredential {
            environmentId = native.environmentId
            return
        }
        guard let endpoint = credential?.endpoint, environmentId == nil, let origin = Self.origin(endpoint) else { return }
        environmentId = try? await T3DeviceClient.descriptor(origin: origin).environmentId
    }

    static func origin(_ url: URL) -> URL? {
        var c = URLComponents()
        c.scheme = url.scheme
        c.host = url.host()
        c.port = url.port
        return c.url
    }

    var allThreads: [T3Thread] {
        var seen = Set<String>()
        return (threads.values.flatMap { $0 } + settledThreads).filter { seen.insert($0.threadId).inserted }
    }

    func thread(_ id: String?) -> T3Thread? {
        guard let id else { return nil }
        return allThreads.first { $0.threadId == id }
    }

    func project(_ id: String) -> T3Project? { projects.first { $0.id == id } }

    func remember(_ threadId: String) {
        lastThreadId = threadId
        UserDefaults.standard.set(threadId, forKey: Self.threadKey)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case T3OAuthError.discovery(let m), T3OAuthError.registration(let m), T3OAuthError.callback(let m), T3OAuthError.token(let m): m
        default: T3Delivery.describe(error)
        }
    }

    private static func wasAccessDeclined(_ error: Error) -> Bool {
        guard case T3OAuthError.callback(let message) = error else { return false }
        return message.localizedCaseInsensitiveContains("access_denied") || message.localizedCaseInsensitiveContains("declined")
    }
}
