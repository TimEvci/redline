import Foundation

struct Size: Codable, Hashable, Sendable {
    let w: Double
    let h: Double
}

struct Rect: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct Item: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let note: String
    let createdAt: String
    let status: String
    let imageSize: Size
    let imageUrl: String
    let annotatedUrl: String?
    let reviewedAt: String?
    var project: String? = nil
    var agent: String? = nil
    var branch: String? = nil
    var link: String? = nil
    var kind: String? = nil
    var pages: Int? = nil
    var thumbUrl: String? = nil
    var hasElements: Bool? = nil

    var isDone: Bool { status == "done" }

    var isDocument: Bool { kind == "document" || imageSize.h / max(1, imageSize.w) > 1.6 }

    var date: Date? { IsoDate.parse(createdAt) }

    var reviewedDate: Date? { reviewedAt.flatMap(IsoDate.parse) }

    var displayDate: Date? { isDone ? (reviewedDate ?? date) : date }
}

struct Stroke: Codable, Sendable {
    let id: String
    let tool: String
    let color: String
    let width: Double
    let bbox: Rect
    let createdAt: String?
}

struct SpeechSegment: Codable, Hashable, Sendable {
    let text: String
    let start: String
    let end: String
}

struct ReviewBody: Codable, Sendable {
    let annotatedPng: String
    let imageSize: Size
    let canvasSize: Size
    let strokes: [Stroke]
    let speech: [SpeechSegment]?
    let steps: [StepBody]?
}

struct Mark: Codable, Sendable {
    let strokeIds: [String]
    let bbox: Rect?
    let kind: String
}

struct Review: Codable, Sendable {
    let itemId: String
    let reviewedAt: String
    let imageSize: Size
    let canvasSize: Size
    let strokes: [Stroke]
    let marks: [Mark]
}

struct Facet: Codable, Hashable, Sendable {
    let name: String
    let pending: Int
    let total: Int
}

struct Facets: Codable, Hashable, Sendable {
    let projects: [Facet]
    let agents: [Facet]

    var isEmpty: Bool { projects.isEmpty && agents.isEmpty }
}

struct DeviceBody: Codable, Sendable {
    let token: String
    let environment: String
    let name: String
}

struct Health: Codable, Sendable {
    let ok: Bool
    let name: String
    let version: String
    let push: Bool?
}

enum IsoDate {
    static func parse(_ s: String) -> Date? {
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let d = try? fractional.parse(s) { return d }
        return try? Date.ISO8601FormatStyle().parse(s)
    }

    static func string(_ d: Date) -> String {
        d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

struct ApiError: LocalizedError {
    let message: String
    var status: Int? = nil
    var errorDescription: String? { message }
}

struct ItemsPage: Sendable {
    let items: [Item]
    let etag: String?
}

struct Api: Sendable {
    let base: String

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config)
    }()

    func url(_ path: String) throws -> URL {
        guard let u = SharedConfig.endpoint(base: base, path: path) else {
            throw ApiError(message: "That is not a valid server URL.")
        }
        return u
    }

    private func perform(_ req: URLRequest, timeout: TimeInterval = 20) async throws -> Data {
        try await exchange(req, timeout: timeout).0
    }

    private func exchange(_ req: URLRequest, timeout: TimeInterval = 20) async throws -> (Data, HTTPURLResponse) {
        var r = req
        r.timeoutInterval = timeout
        let (data, response) = try await Self.session.data(for: r)
        guard let http = response as? HTTPURLResponse else { throw ApiError(message: "No response from server.") }
        if http.statusCode == 304 { return (data, http) }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 404 {
                throw ApiError(message: "Nothing answered at that path (404). Check the address and any path prefix.", status: 404)
            }
            throw ApiError(message: "The server returned \(http.statusCode). Check that it is a Redline server.", status: http.statusCode)
        }
        return (data, http)
    }

    private func get(_ path: String) async throws -> Data {
        try await perform(URLRequest(url: try url(path)))
    }

    func health() async throws -> Health {
        let health = try JSONDecoder().decode(Health.self, from: try await get("/api/health"))
        guard health.ok else { throw ApiError(message: "Server is not healthy.") }
        return health
    }

    func items(project: String? = nil, agent: String? = nil, etag: String? = nil) async throws -> ItemsPage? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?")
        func pair(_ name: String, _ value: String?) -> String? {
            value.flatMap { $0.addingPercentEncoding(withAllowedCharacters: allowed) }.map { "\(name)=\($0)" }
        }
        let query = [pair("project", project), pair("agent", agent)].compactMap { $0 }.joined(separator: "&")
        let path = query.isEmpty ? "/api/items" : "/api/items?\(query)"
        var req = URLRequest(url: try url(path), cachePolicy: .reloadIgnoringLocalCacheData)
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, http) = try await exchange(req)
        if http.statusCode == 304 { return nil }
        return ItemsPage(items: try JSONDecoder().decode([Item].self, from: data), etag: http.value(forHTTPHeaderField: "ETag"))
    }

    func facets() async throws -> Facets? {
        do {
            return try JSONDecoder().decode(Facets.self, from: try await get("/api/facets"))
        } catch let error as ApiError where error.status == 404 {
            return nil
        }
    }

    func elements(_ item: Item) async throws -> [PageElement] {
        guard item.hasElements == true else { return [] }
        return try JSONDecoder().decode([PageElement].self, from: try await get("/api/items/\(item.id)/elements"))
    }

    func image(_ item: Item) async throws -> Data {
        try await get(item.imageUrl)
    }

    func thumb(_ item: Item, width: Int) async throws -> Data {
        guard let thumb = item.thumbUrl else { return try await image(item) }
        return try await get("\(thumb)\(thumb.contains("?") ? "&" : "?")w=\(width)")
    }

    func annotated(_ item: Item) async throws -> Data {
        guard let path = item.annotatedUrl else { throw ApiError(message: "No annotated image yet.") }
        return try await get(path)
    }

    @discardableResult
    func send(_ id: String, body: ReviewBody) async throws -> Review {
        var req = URLRequest(url: try url("/api/items/\(id)/review"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        return try JSONDecoder().decode(Review.self, from: try await perform(req, timeout: 60))
    }

    func registerDevice(token: String, environment: String, name: String) async throws {
        var req = URLRequest(url: try url("/api/devices"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(DeviceBody(token: token, environment: environment, name: name))
        _ = try await perform(req)
    }

    func unregisterDevice(token: String) async throws {
        var req = URLRequest(url: try url("/api/devices/\(token)"))
        req.httpMethod = "DELETE"
        _ = try await perform(req)
    }

    func delete(_ id: String) async throws {
        var req = URLRequest(url: try url("/api/items/\(id)"))
        req.httpMethod = "DELETE"
        _ = try await perform(req)
    }
}

enum Plain {
    static func message(_ error: Error) -> String {
        if let e = error as? ApiError { return e.message }
        if let e = error as? URLError {
            switch e.code {
            case .timedOut:
                return "The server did not answer in time. Check that your Mac is awake and that this device can reach it."
            case .cannotConnectToHost, .networkConnectionLost:
                return "Nothing is listening at that address. Start the server with redline serve, then try again."
            case .cannotFindHost, .dnsLookupFailed:
                return "That host name was not found. Check the spelling, or connect to Tailscale."
            case .notConnectedToInternet:
                return "This device is offline. Connect to your network and try again."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot:
                return "The secure connection failed. Check the address uses the right scheme, http or https."
            default:
                return "Could not connect. \(e.localizedDescription)"
            }
        }
        if error is DecodingError {
            return "That address answered, but it is not a Redline server. Check the address and path."
        }
        return error.localizedDescription
    }
}
