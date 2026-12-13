import CryptoKit
import Foundation
import Network

struct T3OAuthServer: Decodable, Equatable, Sendable {
    let issuer: String
    let authorization_endpoint: String
    let token_endpoint: String
    let registration_endpoint: String
    let code_challenge_methods_supported: [String]?
}

struct T3Credential: Codable, Equatable, Sendable {
    let endpoint: URL
    let clientId: String
    let accessToken: String
    let expiresAt: Date
    let scope: String

    var expired: Bool { expiresAt <= Date() }

    var readOnly: Bool {
        let scopes = Set(scope.split(whereSeparator: \.isWhitespace).map(String.init))
        return scopes.contains("orchestration:read") && !scopes.contains("orchestration:operate")
    }
}

struct T3Pkce: Equatable, Sendable {
    let verifier: String
    let challenge: String
    let state: String

    static func make() -> T3Pkce {
        let verifier = randomToken(32)
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return T3Pkce(verifier: verifier, challenge: base64url(Data(digest)), state: randomToken(16))
    }

    static func randomToken(_ bytes: Int) -> String {
        var g = SystemRandomNumberGenerator()
        return base64url(Data((0..<bytes).map { _ in UInt8.random(in: 0...255, using: &g) }))
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum T3OAuthError: Error, Equatable, Sendable {
    case discovery(String)
    case registration(String)
    case callback(String)
    case token(String)
}

struct T3OAuth: Sendable {
    static let redirectPath = "/redline/callback"

    let endpoint: URL
    let session: URLSession

    init(endpoint: URL, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    func discover() async throws -> T3OAuthServer {
        var probe = URLRequest(url: endpoint)
        probe.httpMethod = "POST"
        probe.setValue("application/json", forHTTPHeaderField: "Content-Type")
        probe.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        probe.httpBody = Data(#"{"jsonrpc":"2.0","id":0,"method":"ping"}"#.utf8)
        let (_, response) = try await session.data(for: probe)
        guard let http = response as? HTTPURLResponse, http.statusCode == 401,
              let metadataUrl = T3McpClient.resourceMetadata(http.value(forHTTPHeaderField: "WWW-Authenticate")) else {
            throw T3OAuthError.discovery("the MCP endpoint did not ask for OAuth")
        }
        let metadata = try await json(URLRequest(url: metadataUrl))
        guard case .array(let servers)? = metadata["authorization_servers"], let issuer = servers.first?.string,
              let issuerUrl = URL(string: issuer) else {
            throw T3OAuthError.discovery("no authorization server")
        }
        let server = try await json(URLRequest(url: issuerUrl.appendingPathComponent(".well-known/oauth-authorization-server")))
            .decode(T3OAuthServer.self)
        guard server.issuer == issuer, server.code_challenge_methods_supported?.contains("S256") == true else {
            throw T3OAuthError.discovery("authorization server does not offer S256 for \(issuer)")
        }
        return server
    }

    func register(_ server: T3OAuthServer) async throws -> String {
        guard let url = URL(string: server.registration_endpoint) else { throw T3OAuthError.registration("bad endpoint") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode([
            "client_name": T3Json.string("Redline for iPad"),
            "redirect_uris": .array([.string("http://127.0.0.1\(Self.redirectPath)")]),
            "token_endpoint_auth_method": .string("none"),
        ])
        guard let id = try await json(req)["client_id"]?.string else { throw T3OAuthError.registration("no client_id") }
        return id
    }

    static func redirectUri(port: UInt16) -> String { "http://127.0.0.1:\(port)\(redirectPath)" }

    func authorizeUrl(_ server: T3OAuthServer, clientId: String, redirectUri: String, pkce: T3Pkce,
                      supervised: Bool = false) -> URL? {
        var c = URLComponents(string: server.authorization_endpoint)
        c?.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientId),
            .init(name: "redirect_uri", value: redirectUri),
            .init(name: "code_challenge", value: pkce.challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: pkce.state),
            .init(name: "resource", value: endpoint.absoluteString),
        ]
        if supervised { c?.queryItems?.append(.init(name: "scope", value: "orchestration:read orchestration:operate")) }
        return c?.url
    }

    static func code(from callback: URL, server: T3OAuthServer, pkce: T3Pkce) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        if let error = value("error") { throw T3OAuthError.callback(value("error_description") ?? error) }
        guard value("state") == pkce.state else { throw T3OAuthError.callback("state mismatch") }
        if let iss = value("iss"), iss != server.issuer { throw T3OAuthError.callback("issuer mismatch") }
        guard let code = value("code") else { throw T3OAuthError.callback("no code") }
        return code
    }

    func exchange(_ server: T3OAuthServer, clientId: String, redirectUri: String, code: String, pkce: T3Pkce) async throws -> T3Credential {
        guard let url = URL(string: server.token_endpoint) else { throw T3OAuthError.token("bad endpoint") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "code", value: code),
            .init(name: "redirect_uri", value: redirectUri),
            .init(name: "client_id", value: clientId),
            .init(name: "code_verifier", value: pkce.verifier),
            .init(name: "resource", value: endpoint.absoluteString),
        ]
        req.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let body = try await json(req)
        guard let token = body["access_token"]?.string, body["token_type"]?.string == "Bearer",
              case .number(let seconds)? = body["expires_in"] else {
            throw T3OAuthError.token("bad token response")
        }
        return T3Credential(endpoint: endpoint, clientId: clientId, accessToken: token,
                            expiresAt: Date().addingTimeInterval(seconds), scope: body["scope"]?.string ?? "")
    }

    func signIn(supervised: Bool = false, open: @Sendable (URL) async throws -> Void) async throws -> T3Credential {
        let server = try await discover()
        let clientId = try await register(server)
        let listener = try T3LoopbackReceiver(path: Self.redirectPath)
        defer { listener.stop() }
        let port = try await listener.start()
        let redirect = Self.redirectUri(port: port)
        let pkce = T3Pkce.make()
        guard let url = authorizeUrl(server, clientId: clientId, redirectUri: redirect, pkce: pkce, supervised: supervised) else {
            throw T3OAuthError.discovery("bad authorize URL")
        }
        try await open(url)
        let code = try Self.code(from: try await listener.callback(), server: server, pkce: pkce)
        return try await exchange(server, clientId: clientId, redirectUri: redirect, code: code, pkce: pkce)
    }

    private func json(_ req: URLRequest) async throws -> T3Json {
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw T3OAuthError.discovery("\(req.url?.path ?? "") returned \(status): \(String(decoding: data, as: UTF8.self))")
        }
        return try JSONDecoder().decode(T3Json.self, from: data)
    }
}

final class T3LoopbackReceiver: @unchecked Sendable {
    private let listener: NWListener
    private let path: String
    private let queue = DispatchQueue(label: "redline.t3.loopback")
    private var waiter: CheckedContinuation<URL, Error>?
    private var received: URL?
    private var started = false
    private var stopped = false

    init(path: String) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
        self.path = path
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<UInt16, Error>) in
            listener.stateUpdateHandler = { [self] state in
                guard !started else { return }
                switch state {
                case .ready:
                    started = true
                    c.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let e):
                    started = true
                    c.resume(throwing: e)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            listener.start(queue: queue)
        }
    }

    func callback() async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                queue.async {
                    if let r = self.received { c.resume(returning: r) }
                    else if self.stopped { c.resume(throwing: CancellationError()) }
                    else { self.waiter = c }
                }
            }
        } onCancel: {
            stop()
        }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.listener.cancel()
            self.waiter?.resume(throwing: CancellationError())
            self.waiter = nil
        }
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let head = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let target = head.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let url = URL(string: "http://127.0.0.1\(target)")
            let ok = url?.path == self.path
            let body = ok ? "Redline is signed in. Return to the app." : "Not found"
            let reply = "HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: Data(reply.utf8), completion: .contentProcessed { _ in conn.cancel() })
            guard ok, let url, self.received == nil else { return }
            self.received = url
            self.waiter?.resume(returning: url)
            self.waiter = nil
        }
    }
}
