import Foundation
import Observation

@MainActor
@Observable
final class T3Connection {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(T3Credential)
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

    @ObservationIgnored private let browser = T3BrowserSignIn()
    @ObservationIgnored private var signInTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        if let debug = defaults.string(forKey: "RedlineT3Endpoint"), !debug.isEmpty { defaults.set(debug, forKey: Self.endpointKey) }
        #endif
        endpointText = defaults.string(forKey: Self.endpointKey) ?? ""
        if let saved = T3CredentialStore.load(), saved.endpoint == Self.endpoint(from: endpointText) {
            state = .signedIn(saved)
        }
    }

    var signedIn: Bool { if case .signedIn = state { true } else { false } }

    var credential: T3Credential? { if case .signedIn(let c) = state { c } else { nil } }

    var host: String? { credential.flatMap { $0.endpoint.host(percentEncoded: false) } }

    var reviewer: T3Reviewer? {
        guard let credential else { return nil }
        let token = credential.accessToken
        return T3Reviewer(api: T3Api(mcp: T3McpClient(endpoint: credential.endpoint, token: { token })))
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

    func signIn() {
        guard state == .signedOut, let endpoint = Self.endpoint(from: endpointText) else { return }
        message = nil
        state = .signingIn
        signInTask = Task {
            do {
                let credential = try await browser.signIn(endpoint: endpoint)
                T3CredentialStore.save(credential)
                state = .signedIn(credential)
                Haptics.success()
                await loadProjects()
            } catch {
                state = .signedOut
                message = error is CancellationError ? "Sign-in cancelled." : "Sign-in failed. \(Self.describe(error))"
            }
            signInTask = nil
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        browser.cancel()
    }

    func signOut(message: String? = nil) {
        signInTask?.cancel()
        T3CredentialStore.clear()
        state = .signedOut
        projects = []
        threads = [:]
        loadError = nil
        self.message = message
    }

    func expired() {
        signOut(message: "Your T3 Code sign-in ended. Sign in again. Your review is kept.")
    }

    func loadProjects() async {
        guard let reviewer, !loading else { return }
        loading = true
        loadError = nil
        defer { loading = false }
        do {
            let list = try await reviewer.api.projects()
            var all: [String: [T3Thread]] = [:]
            for project in list { all[project.id] = try await reviewer.api.threads(projectId: project.id) }
            projects = list
            threads = all
        } catch T3Error.unauthorized {
            expired()
        } catch {
            loadError = "Couldn\u{2019}t load threads. \(Self.describe(error))"
        }
    }

    func thread(_ id: String?) -> T3Thread? {
        guard let id else { return nil }
        return threads.values.lazy.flatMap { $0 }.first { $0.threadId == id }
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
}
