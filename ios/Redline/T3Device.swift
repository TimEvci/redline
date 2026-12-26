import Foundation

enum T3DeviceScope {
    static let read = "orchestration:read"
    static let operate = "orchestration:operate"
    static let filesystemRead = "filesystem:read"
    static let native = [read, operate, filesystemRead]
    static let nativeRequired: Set<String> = [read, operate]

    static func requested(linkedFiles: Bool) -> [String] { linkedFiles ? [read, filesystemRead] : [read] }
    static func allowed(linkedFiles: Bool) -> Set<String> { Set(requested(linkedFiles: linkedFiles)) }
}

enum T3PairingProfile: Equatable, Sendable {
    case images(linkedFiles: Bool)
    case native

    var requested: [String] {
        switch self {
        case .images(let linkedFiles): T3DeviceScope.requested(linkedFiles: linkedFiles)
        case .native: T3DeviceScope.native
        }
    }

    var allowed: Set<String> { Set(requested) }

    var required: Set<String> {
        switch self {
        case .images: [T3DeviceScope.read]
        case .native: T3DeviceScope.nativeRequired
        }
    }

    func check(_ granted: [String]) throws {
        let set = Set(granted)
        guard set.isSubset(of: allowed) else { throw T3DeviceError.tooBroad(granted) }
        guard required.isSubset(of: set) else {
            throw self == .native ? T3DeviceError.sendNotAllowed : T3DeviceError.tooBroad(granted)
        }
    }
}

struct T3PairingTarget: Equatable, Sendable {
    let origin: URL
    let code: String
    let hosted: Bool
}

enum T3ThreadPath {
    static func transcript(origin: URL, threadId: String) -> URL? { url(origin, threadId, "transcript") }

    static func bounded(origin: URL, threadId: String) -> URL? { url(origin, threadId, "bounded") }

    static func history(origin: URL, threadId: String, cursor: String) -> URL? {
        guard !cursor.isEmpty, cursor.count <= 4096,
              let value = cursor.addingPercentEncoding(withAllowedCharacters: queryAllowed) else { return nil }
        return url(origin, threadId, "history", query: "cursor=\(value)")
    }

    private static func url(_ origin: URL, _ threadId: String, _ leaf: String, query: String? = nil) -> URL? {
        guard !threadId.isEmpty, threadId.count <= 512,
              let segment = threadId.addingPercentEncoding(withAllowedCharacters: segmentAllowed) else { return nil }
        var c = URLComponents(url: origin, resolvingAgainstBaseURL: false)
        c?.percentEncodedPath = "/api/orchestration/threads/\(segment)/\(leaf)"
        c?.percentEncodedQuery = query
        return c?.url
    }

    private static let queryAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    private static let segmentAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%?#;"))
}

enum T3PairingProblem: Error, Equatable, Sendable {
    case empty
    case noCode
    case badAddress
    case insecure
    case mcpCode

    var message: String {
        switch self {
        case .empty: "Paste a pairing link, or enter the address and code."
        case .noCode: "This link has no pairing code. Create a new pairing link in T3 Code."
        case .badAddress: "That address is not a T3 Code host."
        case .insecure: "Use an https address. Plain http works only for this iPad (localhost)."
        case .mcpCode: "This is an MCP sign-in code. Enter it on the T3 Code sign-in page, not here."
        }
    }
}

enum T3Pairing {
    static let mcpPrefixes: Set<String> = ["READ", "SUPERVISED", "EDITS", "AUTO", "FULL"]

    static func parse(link: String) -> Result<T3PairingTarget, T3PairingProblem> {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else {
            return isMcpCode(text) ? .failure(.mcpCode) : .failure(.badAddress)
        }
        if scheme.hasPrefix("t3code") {
            guard url.host() == "pair", let inner = query(url, "pairingUrl") else { return .failure(.badAddress) }
            return parse(link: inner)
        }
        guard scheme == "https" || scheme == "http" else { return .failure(.badAddress) }
        let token = fragment(url, "token") ?? query(url, "token")
        guard let token, !token.isEmpty else { return .failure(.noCode) }
        if let host = query(url, "host") {
            return target(host: host, code: token, hosted: true)
        }
        return target(host: text, code: token, hosted: false)
    }

    static func parse(host: String, code: String) -> Result<T3PairingTarget, T3PairingProblem> {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty || !c.isEmpty else { return .failure(.empty) }
        guard !c.isEmpty else { return .failure(.noCode) }
        return target(host: h, code: c, hosted: false)
    }

    static func isMcpCode(_ code: String) -> Bool {
        let parts = code.trimmingCharacters(in: .whitespaces).split(separator: "-", maxSplits: 1)
        guard parts.count == 2, mcpPrefixes.contains(parts[0].uppercased()) else { return false }
        return parts[1].count == 12 && parts[1].allSatisfy { $0.isLetter || $0.isNumber }
    }

    static func origin(_ text: String) -> Result<URL, T3PairingProblem> {
        let raw = text.contains("://") ? text : "https://\(text)"
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil else { return .failure(.badAddress) }
        let loopback = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        guard scheme == "https" || (scheme == "http" && loopback) else {
            return scheme == "http" ? .failure(.insecure) : .failure(.badAddress)
        }
        var c = URLComponents()
        c.scheme = scheme
        c.host = url.host()
        c.port = url.port
        guard let origin = c.url else { return .failure(.badAddress) }
        return .success(origin)
    }

    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        let port = { (u: URL) in u.port ?? (u.scheme?.lowercased() == "https" ? 443 : 80) }
        return a.scheme?.lowercased() == b.scheme?.lowercased() && a.host()?.lowercased() == b.host()?.lowercased() && port(a) == port(b)
    }

    private static func target(host: String, code: String, hosted: Bool) -> Result<T3PairingTarget, T3PairingProblem> {
        if isMcpCode(code) { return .failure(.mcpCode) }
        let compact = code.replacingOccurrences(of: " ", with: "")
        guard (6...512).contains(compact.count), compact.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != "#" && $0 != "&" }) else {
            return .failure(.noCode)
        }
        return origin(host).map { T3PairingTarget(origin: $0, code: compact, hosted: hosted) }
    }

    private static func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value?
            .trimmingCharacters(in: .whitespaces)
    }

    private static func fragment(_ url: URL, _ name: String) -> String? {
        guard let f = url.fragment(percentEncoded: true), !f.isEmpty else { return nil }
        var c = URLComponents()
        c.percentEncodedQuery = f
        return c.queryItems?.first { $0.name == name }?.value?.trimmingCharacters(in: .whitespaces)
    }
}

struct T3DeviceCredential: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let origin: URL
    let environmentId: String
    let environmentLabel: String
    let serverVersion: String
    let accessToken: String
    let expiresAt: Date
    let permissions: [String]

    var expired: Bool { expiresAt <= Date() }
    var readsLinkedFiles: Bool { permissions.contains(T3DeviceScope.filesystemRead) }
    var native: Bool {
        let set = Set(permissions)
        return T3DeviceScope.nativeRequired.isSubset(of: set) && set.isSubset(of: Set(T3DeviceScope.native))
    }
    var description: String { "T3DeviceCredential(\(origin.absoluteString), \(environmentLabel), \(permissions.joined(separator: " ")))" }
    var debugDescription: String { description }
}

enum T3DeviceError: Error, Equatable, Sendable {
    case revoked
    case expired
    case signedOut
    case insufficientScope(String)
    case notFound
    case protocolIncompatible(String)
    case tooLarge
    case wrongHost
    case tooBroad([String])
    case badCode
    case approvalPending
    case readNotAllowed
    case malformed(String)
    case http(Int)
    case transport(String)
    case otherHost(String)
    case sendNotAllowed
    case notDirect

    var message: String {
        switch self {
        case .revoked: "T3 Code revoked this iPad. Pair again to read threads."
        case .expired: "The pairing expired. Pair again to read threads."
        case .signedOut: "T3 Code no longer accepts this pairing. Pair again."
        case .insufficientScope(let scope): "This pairing cannot do that. It needs \(scope)."
        case .notFound: "T3 Code does not have this thread anymore."
        case .protocolIncompatible(let v): "This T3 Code version (\(v)) is not supported. Update T3 Code."
        case .tooLarge: "This thread is too long to load here."
        case .wrongHost: "This address now answers as a different T3 Code host. Pair again."
        case .tooBroad(let granted):
            "T3 Code gave access Redline did not ask for (\(granted.joined(separator: ", "))). Redline did not keep it. Revoke \u{201C}Redline for iPad\u{201D} in T3 Code \u{203A} Settings \u{203A} Sharing & access."
        case .badCode: "This code is wrong, used or expired. Create a new pairing link."
        case .approvalPending: "Approve this iPad in T3 Code, then pair again."
        case .readNotAllowed: "This pairing link does not allow the access Redline asked for. Create a link with only \u{201C}View environment\u{201D}, and \u{201C}Read files\u{201D} only if you turned on linked files."
        case .malformed(let what): "T3 Code sent \(what) Redline cannot read."
        case .http(let code): "T3 Code answered \(code)."
        case .transport(let m), .otherHost(let m): m
        case .sendNotAllowed: "This pairing link does not allow sending. Create a link with only \u{201C}View environment\u{201D} and \u{201C}Operate tasks\u{201D}."
        case .notDirect: "Use a direct https pairing link from T3 Code \u{203A} Settings \u{203A} Sharing & access."
        }
    }

    var endsPairing: Bool {
        switch self {
        case .revoked, .expired, .signedOut, .wrongHost: true
        default: false
        }
    }

    var fix: T3Fix {
        switch self {
        case .revoked, .expired, .signedOut, .wrongHost, .insufficientScope, .tooBroad, .badCode, .approvalPending, .readNotAllowed, .otherHost,
             .sendNotAllowed, .notDirect: .pair
        case .protocolIncompatible: .none
        default: .retry
        }
    }
}

enum T3Fix: Equatable, Sendable {
    case pair
    case retry
    case none
}

struct T3ContentProblem: Equatable, Sendable {
    let message: String
    let fix: T3Fix

    init(_ error: T3DeviceError) {
        message = error.message
        fix = error.fix
    }

    init(message: String, fix: T3Fix) {
        self.message = message
        self.fix = fix
    }
}

struct T3EnvironmentDescriptor: Decodable, Equatable, Sendable {
    let environmentId: String
    let label: String
    let serverVersion: String
    let orchestrationProtocolVersion: Int?
}

struct T3ShellProject: Equatable, Sendable, Identifiable {
    let id: String
    let title: String
}

struct T3ShellThread: Equatable, Sendable, Identifiable {
    let id: String
    let projectId: String
    let title: String
    let updatedAt: String
    let status: String
    let waiting: Bool
}

struct T3Shell: Equatable, Sendable {
    let projects: [T3ShellProject]
    let threads: [T3ShellThread]
}

struct T3AttachmentRef: Equatable, Hashable, Sendable {
    enum Kind: String, Sendable { case image, file }
    let id: String
    let kind: Kind
    let name: String
    let mimeType: String
    let sizeBytes: Int
}

struct T3ContentItem: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable { case image, markdown }
    enum Source: Equatable, Sendable {
        case attachment(T3AttachmentRef)
        case toolImage(threadId: String, itemId: String, index: Int)
        case inline(String)
        case hostFile(threadId: String, path: String)
    }

    let id: String
    let kind: Kind
    let title: String
    let fromAgent: Bool
    let position: Int
    let source: Source
    var runId: String? = nil
    var isToolImage: Bool { if case .toolImage = source { true } else { false } }

    var label: String {
        if case .attachment(let ref) = source, kind == .image { return T3AssetLabel.attachment(ref.name, fromAgent: fromAgent) }
        if case .hostFile(_, let path) = source, kind == .image {
            return T3AssetLabel.attachment((path as NSString).lastPathComponent, fromAgent: fromAgent)
        }
        return title
    }
}

enum T3AssetLabel {
    static func tool(_ name: String, index: Int) -> String {
        let n = name.lowercased()
        let base = if n.contains("screenshot") { "Screenshot" }
            else if n.contains("render") { "Rendered view" }
            else if n.contains("preview") { "Preview" }
            else if n.contains("frame") { "Frame" }
            else { "Agent image" }
        return index == 0 ? base : "\(base) \(index + 1)"
    }

    static func attachment(_ name: String, fromAgent: Bool) -> String {
        let stem = (name as NSString).deletingPathExtension
        if stem.lowercased().hasPrefix("redline-review") { return "Your review" }
        let words = stem.replacingOccurrences(of: "[-_.]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let letters = words.filter(\.isLetter).count
        let digits = words.filter(\.isNumber).count
        guard letters >= 3, words.count <= 48, digits * 3 <= words.count else {
            return fromAgent ? "Agent image" : "Your image"
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

struct T3ThreadContent: Equatable, Sendable {
    let threadId: String
    let title: String
    let updatedAt: String
    private(set) var items: [T3ContentItem]
    private(set) var skipped: Int
    var olderCursor: String? = nil
    var olderUnreachable = false
    var uncheckedTools: [ToolItem] = []
    var historyPages = 0

    var partial: Bool { canLoadOlder || olderUnreachable }
    var canLoadOlder: Bool { olderCursor != nil || !uncheckedTools.isEmpty }

    func merged(toolImages: [T3ContentItem]) -> T3ThreadContent {
        var known = Set(items.map(\.id))
        let all = (items + toolImages.filter { known.insert($0.id).inserted }).enumerated()
            .sorted { $0.element.position != $1.element.position ? $0.element.position < $1.element.position : $0.offset < $1.offset }
            .map(\.element)
        var out = self
        out.items = all
        return out
    }

    func prepending(_ older: T3ThreadContent) -> T3ThreadContent {
        guard older.threadId == threadId else { return self }
        let known = Set(items.map(\.id))
        var out = self
        out.items = older.items.filter { !known.contains($0.id) } + items
        out.skipped += older.skipped
        out.olderCursor = older.olderCursor
        out.olderUnreachable = older.olderUnreachable
        out.uncheckedTools = older.uncheckedTools + uncheckedTools
        out.historyPages += older.historyPages
        return out
    }

    static let maxHistoryPages = 8

    struct Window: Equatable, Sendable {
        let title: String
        let updatedAt: String
        let rows: [T3Json]
        let next: Next
    }

    struct Next: Equatable, Sendable {
        let cursor: String?
        let more: Bool

        init(_ value: T3Json?, more: T3Json?) {
            self.more = more != .bool(false)
            let c = value?.string
            cursor = self.more && c.map({ !$0.isEmpty && $0.count <= 4096 }) == true ? c : nil
        }
    }

    static func window(_ json: T3Json, threadId: String) throws -> Window {
        guard let projection = json["projection"], projection["thread"]?["id"]?.string == threadId else {
            throw T3DeviceError.malformed("a thread window for another thread")
        }
        guard case .array(let rows)? = projection["visibleTurnItems"] else { throw T3DeviceError.malformed("a thread window") }
        return Window(title: projection["thread"]?["title"]?.string ?? "", updatedAt: projection["updatedAt"]?.string ?? "",
                      rows: rows.compactMap(slim), next: Next(json["historyCursor"], more: json["hasMoreHistory"]))
    }

    static func historyPage(_ json: T3Json) throws -> (rows: [T3Json], next: Next) {
        guard case .array(let rows)? = json["items"] else { throw T3DeviceError.malformed("a history page") }
        return (rows.compactMap(slim), Next(json["nextCursor"], more: json["hasMoreHistory"]))
    }

    struct History: Equatable, Sendable {
        var rows: [T3Json] = []
        var cursor: String?
        var unreachable = false
        var pages = 0
    }

    static func slim(_ row: T3Json) -> T3Json? {
        guard let item = row["item"], let type = item["type"]?.string else { return nil }
        let keep: [String]
        switch type {
        case "user_message", "assistant_message":
            let attached = if case .array(let a)? = item["attachments"] { !a.isEmpty } else { false }
            let linked = item["text"]?.string.map { !T3LinkedFiles.imagePaths(in: $0).isEmpty } ?? false
            guard attached || linked else { return nil }
            keep = ["type", "id", "runId", "attachments", "text"]
        case "proposed_plan": keep = ["type", "id", "runId", "markdown"]
        case "dynamic_tool": keep = ["type", "id", "runId", "threadId", "toolName", "viewedImagePath", "status", "updatedAt"]
        default: return nil
        }
        var fields: [String: T3Json] = [:]
        for key in keep { if let value = item[key] { fields[key] = value } }
        var out: [String: T3Json] = ["item": .object(fields)]
        if let position = row["position"] { out["position"] = position }
        return .object(out)
    }

    static func transcript(threadId: String, title: String, updatedAt: String, rows: [T3Json]) -> T3Json {
        .object(["threadId": .string(threadId), "title": .string(title), "updatedAt": .string(updatedAt), "items": .array(rows)])
    }

    static let maxToolImagesPerItem = 8

    struct ToolItem: Equatable, Sendable {
        let threadId: String
        let itemId: String
        let toolName: String
        let position: Int
        var runId: String? = nil
        var finishedAt: String? = nil
    }

    static let finishedStatuses: Set<String> = ["completed", "failed", "cancelled", "interrupted"]

    static func finishedAt(_ item: T3Json) -> String? {
        guard let status = item["status"]?.string, finishedStatuses.contains(status),
              let updatedAt = item["updatedAt"]?.string, !updatedAt.isEmpty else { return nil }
        return updatedAt
    }

    static let maxToolItems = 40

    static func toolItems(_ json: T3Json, threadId: String) -> [ToolItem] {
        guard case .array(let rows)? = json["items"] else { return [] }
        var out: [ToolItem] = []
        var seen = Set<String>()
        for (offset, row) in rows.enumerated() {
            guard let item = row["item"], item["type"]?.string == "dynamic_tool", item["viewedImagePath"]?.string?.isEmpty ?? true,
                  let itemId = item["id"]?.string, !itemId.isEmpty, itemId.count <= 512 else { continue }
            let source = item["threadId"]?.string ?? threadId
            guard seen.insert("\(source):\(itemId)").inserted else { continue }
            out.append(ToolItem(threadId: source, itemId: itemId, toolName: item["toolName"]?.string ?? "Tool",
                                position: number(row["position"]) ?? offset, runId: item["runId"]?.string,
                                finishedAt: finishedAt(item)))
        }
        return out
    }

    static func toolImages(detail: T3Json, tool: ToolItem) -> [T3ContentItem] {
        guard let item = detail["item"], item["type"]?.string == "dynamic_tool", item["id"]?.string == tool.itemId,
              let output = item["output"] else { return [] }
        return self.toolImages(count: toolOutputImages(output).count, tool: tool)
    }

    static func toolImages(count: Int, tool: ToolItem) -> [T3ContentItem] {
        (0..<count).map { index in
            T3ContentItem(id: "tool:\(tool.threadId):\(tool.itemId):\(index)", kind: .image, title: T3AssetLabel.tool(tool.toolName, index: index),
                          fromAgent: true, position: tool.position,
                          source: .toolImage(threadId: tool.threadId, itemId: tool.itemId, index: index), runId: tool.runId)
        }
    }

    static let toolImageMimes: Set<String> = ["image/gif", "image/jpeg", "image/png", "image/webp"]

    static func toolOutputImages(_ output: T3Json) -> [String] {
        let blocks: [T3Json] = switch output {
        case .array(let list): list
        case .object: if case .array(let content)? = output["content"] { content } else { [output] }
        default: [output]
        }
        var mimes: [String] = []
        for block in blocks {
            guard block["type"]?.string == "image" else { continue }
            let source = block["source"]
            if let source, case .object = source, source["type"]?.string != "base64" { continue }
            let body = source.flatMap { if case .object = $0 { $0 } else { nil } }
            guard let mime = (body?["media_type"] ?? block["mimeType"])?.string?.lowercased(), toolImageMimes.contains(mime) else { continue }
            mimes.append(mime)
            if mimes.count == maxToolImagesPerItem { break }
        }
        return mimes
    }

    private static func number(_ value: T3Json?) -> Int? {
        if case .number(let n)? = value { Int(n) } else { nil }
    }

    func added(since before: T3ThreadContent?) -> Set<String> {
        guard let before, before.threadId == threadId else { return [] }
        return Set(items.map(\.id)).subtracting(before.items.map(\.id))
    }

    static func extract(_ json: T3Json, threadId: String) throws -> T3ThreadContent {
        guard json["threadId"]?.string == threadId else { throw T3DeviceError.malformed("a transcript for another thread") }
        guard case .array(let rows)? = json["items"] else { throw T3DeviceError.malformed("a transcript") }
        var items: [T3ContentItem] = []
        var seen = Set<String>()
        var skipped = 0
        for row in rows {
            guard let item = row["item"], let type = item["type"]?.string else { skipped += 1; continue }
            let position: Int = if case .number(let n)? = row["position"] { Int(n) } else { items.count }
            let agent = type == "assistant_message"
            let runId = item["runId"]?.string
            if type == "proposed_plan", let markdown = item["markdown"]?.string, !markdown.isEmpty, let id = item["id"]?.string {
                guard seen.insert("plan:\(id)").inserted else { continue }
                items.append(T3ContentItem(id: "plan:\(id)", kind: .markdown, title: "Plan", fromAgent: true, position: position,
                                           source: .inline(markdown), runId: runId))
                continue
            }
            guard type == "user_message" || agent else { continue }
            for path in T3LinkedFiles.imagePaths(in: item["text"]?.string ?? "") {
                let id = "file:\(position):\(path)"
                guard seen.insert(id).inserted else { continue }
                items.append(T3ContentItem(id: id, kind: .image, title: (path as NSString).lastPathComponent, fromAgent: agent,
                                           position: position, source: .hostFile(threadId: threadId, path: path), runId: runId))
            }
            guard case .array(let attachments)? = item["attachments"] else { continue }
            for a in attachments {
                guard let ref = attachment(a) else { skipped += 1; continue }
                let kind: T3ContentItem.Kind
                if ref.kind == .image, imageMimes.contains(ref.mimeType.lowercased()) { kind = .image }
                else if isMarkdown(ref) { kind = .markdown }
                else { skipped += 1; continue }
                guard seen.insert("att:\(ref.id)").inserted else { continue }
                items.append(T3ContentItem(id: "att:\(ref.id)", kind: kind, title: ref.name, fromAgent: agent, position: position,
                                           source: .attachment(ref), runId: runId))
            }
        }
        return T3ThreadContent(threadId: threadId, title: json["title"]?.string ?? "", updatedAt: json["updatedAt"]?.string ?? "",
                               items: items, skipped: skipped)
    }

    static let imageMimes: Set<String> = ["image/png", "image/jpeg", "image/gif", "image/webp", "image/heic"]

    private static func isMarkdown(_ ref: T3AttachmentRef) -> Bool {
        let name = ref.name.lowercased()
        let mime = ref.mimeType.lowercased()
        return ref.kind == .file && (name.hasSuffix(".md") || name.hasSuffix(".markdown") || mime == "text/markdown" || mime == "text/x-markdown")
    }

    private static func attachment(_ a: T3Json) -> T3AttachmentRef? {
        guard let type = a["type"]?.string, let kind = T3AttachmentRef.Kind(rawValue: type), let id = a["id"]?.string, !id.isEmpty,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }),
              let name = a["name"]?.string, !name.isEmpty, let mime = a["mimeType"]?.string, case .number(let size)? = a["sizeBytes"] else { return nil }
        return T3AttachmentRef(id: id, kind: kind, name: name, mimeType: mime, sizeBytes: Int(size))
    }
}

enum T3DeviceBytes {
    static let maxImage = 20_000_000
    static let maxMarkdown = 2_000_000

    static func image(_ data: Data) throws -> Data {
        guard data.count <= maxImage else { throw T3DeviceError.tooLarge }
        let b = [UInt8](data.prefix(12))
        let png = b.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let jpeg = b.starts(with: [0xFF, 0xD8, 0xFF])
        let gif = b.starts(with: [0x47, 0x49, 0x46, 0x38])
        let webp = b.count >= 12 && b[0..<4] == [0x52, 0x49, 0x46, 0x46] && b[8..<12] == [0x57, 0x45, 0x42, 0x50]
        let heic = b.count >= 8 && b[4..<8] == [0x66, 0x74, 0x79, 0x70]
        guard png || jpeg || gif || webp || heic else { throw T3DeviceError.malformed("an image") }
        return data
    }

    static func markdown(_ data: Data) throws -> String {
        guard data.count <= maxMarkdown else { throw T3DeviceError.tooLarge }
        guard let text = String(data: data, encoding: .utf8), !text.contains("\u{0}") else { throw T3DeviceError.malformed("a Markdown file") }
        return text
    }
}

enum T3DeviceMatch {
    static func problem(device: T3DeviceCredential?, mcpEnvironmentId: String?) -> String? {
        guard let device else { return nil }
        guard let mcpEnvironmentId else { return "Redline could not check which T3 Code host the sign-in uses." }
        guard device.environmentId == mcpEnvironmentId else {
            return "This iPad is paired with \(device.environmentLabel), but the sign-in uses another T3 Code host. Images stay hidden."
        }
        return nil
    }
}

final class T3ToolImageCache: @unchecked Sendable {
    private struct Key: Hashable {
        let threadId: String
        let itemId: String
        let finishedAt: String
    }

    private let lock = NSLock()
    private var counts: [Key: Int] = [:]

    func count(_ tool: T3ThreadContent.ToolItem) -> Int? {
        guard let key = key(tool) else { return nil }
        return lock.withLock { counts[key] }
    }

    func store(_ count: Int, for tool: T3ThreadContent.ToolItem, detail: T3Json) {
        guard let key = key(tool), let item = detail["item"], item["id"]?.string == tool.itemId,
              T3ThreadContent.finishedAt(item) == tool.finishedAt else { return }
        lock.withLock { counts[key] = count }
    }

    private func key(_ tool: T3ThreadContent.ToolItem) -> Key? {
        tool.finishedAt.map { Key(threadId: tool.threadId, itemId: tool.itemId, finishedAt: $0) }
    }
}

protocol T3DeviceReading: Sendable {
    func shell() async throws -> T3Shell
    func content(threadId: String) async throws -> T3ThreadContent
    func older(_ content: T3ThreadContent) async throws -> T3ThreadContent
    func bytes(_ item: T3ContentItem) async throws -> Data
    func linkedFile(threadId: String, path: String) async throws -> Data
}

final class T3DeviceClient: T3DeviceReading, @unchecked Sendable {
    static let protocolHeader = "x-t3-orchestration-protocol"
    static let protocolVersion = 2
    static let clientLabel = "Redline for iPad"

    typealias ToolImageReader = @Sendable ([T3ThreadContent.ToolItem]) async throws -> [T3ContentItem]

    let credential: T3DeviceCredential
    private let session: URLSession
    private let toolImageReader: ToolImageReader?
    private let toolWindow: Int
    private let toolStall: Duration
    private let toolCache: T3ToolImageCache?

    init(credential: T3DeviceCredential, session: URLSession = .shared, toolImages: ToolImageReader? = nil,
         toolWindow: Int = T3AssetSocket.window, toolStall: Duration = .seconds(20), toolCache: T3ToolImageCache? = nil) {
        self.credential = credential
        self.session = session
        toolImageReader = toolImages
        self.toolWindow = toolWindow
        self.toolStall = toolStall
        self.toolCache = toolCache
    }

    static func descriptor(origin: URL, session: URLSession = .shared) async throws -> T3EnvironmentDescriptor {
        let (data, status) = try await fetch(URLRequest(url: origin.appending(path: ".well-known/t3/environment")), session: session)
        guard status == 200 else { throw T3DeviceError.http(status) }
        guard let d = try? JSONDecoder().decode(T3EnvironmentDescriptor.self, from: data) else { throw T3DeviceError.malformed("its host details") }
        guard d.orchestrationProtocolVersion == protocolVersion else { throw T3DeviceError.protocolIncompatible(d.serverVersion) }
        return d
    }

    static func pair(_ target: T3PairingTarget, linkedFiles: Bool, session: URLSession = .shared) async throws -> T3DeviceCredential {
        try await pair(target, profile: .images(linkedFiles: linkedFiles), session: session)
    }

    static func pair(_ target: T3PairingTarget, profile: T3PairingProfile, session: URLSession = .shared) async throws -> T3DeviceCredential {
        if profile == .native {
            guard !target.hosted, target.origin.scheme?.lowercased() == "https" else { throw T3DeviceError.notDirect }
        }
        let host = try await descriptor(origin: target.origin, session: session)
        var req = URLRequest(url: target.origin.appending(path: "oauth/token"))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "urn:ietf:params:oauth:grant-type:token-exchange"),
            .init(name: "subject_token", value: target.code),
            .init(name: "subject_token_type", value: "urn:t3:params:oauth:token-type:environment-bootstrap"),
            .init(name: "requested_token_type", value: "urn:ietf:params:oauth:token-type:access_token"),
            .init(name: "scope", value: profile.requested.joined(separator: " ")),
            .init(name: "client_label", value: clientLabel),
            .init(name: "client_device_type", value: "tablet"),
            .init(name: "client_os", value: "iPadOS"),
        ]
        req.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, status) = try await fetch(req, session: session)
        let body = try? JSONDecoder().decode(T3Json.self, from: data)
        switch status {
        case 200: break
        case 400 where ["invalid_scope", "scope_not_granted"].contains(body?["reason"]?.string ?? ""):
            throw profile == .native ? T3DeviceError.sendNotAllowed : T3DeviceError.readNotAllowed
        case 401: throw T3DeviceError.badCode
        case 403 where body?["code"]?.string == "connect_approval_pending": throw T3DeviceError.approvalPending
        default: throw T3DeviceError.http(status)
        }
        guard let body, let token = body["access_token"]?.string, !token.isEmpty, body["token_type"]?.string == "Bearer",
              case .number(let seconds)? = body["expires_in"], let scope = body["scope"]?.string else {
            throw T3DeviceError.malformed("a pairing answer")
        }
        try profile.check(scope.split(separator: " ").map(String.init))
        let granted = try await sessionPermissions(origin: target.origin, token: token, session: session)
        try profile.check(granted)
        let bound = try await descriptor(origin: target.origin, session: session)
        guard bound.environmentId == host.environmentId else { throw T3DeviceError.wrongHost }
        return T3DeviceCredential(origin: target.origin, environmentId: host.environmentId, environmentLabel: host.label,
                                  serverVersion: host.serverVersion, accessToken: token,
                                  expiresAt: Date().addingTimeInterval(seconds), permissions: granted)
    }

    private static func sessionPermissions(origin: URL, token: String, session: URLSession) async throws -> [String] {
        var req = URLRequest(url: origin.appending(path: "api/auth/session"))
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await fetch(req, session: session)
        guard status == 200, let body = try? JSONDecoder().decode(T3Json.self, from: data), body["authenticated"] == .bool(true) else {
            throw T3DeviceError.malformed("a session")
        }
        let list = body["permissions"] ?? body["scopes"]
        guard case .array(let values)? = list else { return [] }
        return values.compactMap(\.string)
    }

    func verifyHost() async throws {
        let d = try await Self.descriptor(origin: credential.origin, session: session)
        guard d.environmentId == credential.environmentId else { throw T3DeviceError.wrongHost }
    }

    func permissions() async throws -> [String] {
        do { return try await Self.sessionPermissions(origin: credential.origin, token: credential.accessToken, session: session) }
        catch T3DeviceError.malformed { throw T3DeviceError.signedOut }
    }

    func shell() async throws -> T3Shell {
        let json = try await get("api/orchestration/shell")
        guard case .array(let projects)? = json["projects"], case .array(let threads)? = json["threads"] else {
            throw T3DeviceError.malformed("a thread list")
        }
        let p = projects.compactMap { j -> T3ShellProject? in
            guard let id = j["id"]?.string, let title = j["title"]?.string else { return nil }
            return T3ShellProject(id: id, title: title)
        }
        let t = threads.compactMap { j -> T3ShellThread? in
            guard let id = j["id"]?.string, let projectId = j["projectId"]?.string, let title = j["title"]?.string else { return nil }
            if let archived = j["archivedAt"], archived != .null { return nil }
            let pending = j["pendingRuntimeRequest"].map { $0 != .null } ?? false
            let status = j["status"]?.string ?? "idle"
            return T3ShellThread(id: id, projectId: projectId, title: title, updatedAt: j["updatedAt"]?.string ?? "",
                                 status: status, waiting: pending || status == "waiting")
        }
        return T3Shell(projects: p, threads: t.sorted { $0.updatedAt > $1.updatedAt })
    }

    func content(threadId: String) async throws -> T3ThreadContent {
        guard let url = T3ThreadPath.transcript(origin: credential.origin, threadId: threadId) else { throw T3DeviceError.notFound }
        let json: T3Json
        do { json = try await send(authorized(url)) }
        catch T3DeviceError.tooLarge { return try await windowed(threadId: threadId) }
        return try await assemble(json, threadId: threadId, history: T3ThreadContent.History())
    }

    func older(_ content: T3ThreadContent) async throws -> T3ThreadContent {
        guard let cursor = content.olderCursor else {
            let batch = Array(content.uncheckedTools.suffix(T3ThreadContent.maxToolItems))
            guard !batch.isEmpty else { return content }
            var out = content.merged(toolImages: try await (toolImageReader ?? socketToolImages)(batch))
            out.uncheckedTools = Array(content.uncheckedTools.dropLast(batch.count))
            return out
        }
        let run = try await history(threadId: content.threadId, from: cursor)
        let json = T3ThreadContent.transcript(threadId: content.threadId, title: content.title, updatedAt: content.updatedAt, rows: run.rows)
        return content.prepending(try await assemble(json, threadId: content.threadId, history: run))
    }

    private func windowed(threadId: String) async throws -> T3ThreadContent {
        guard let url = T3ThreadPath.bounded(origin: credential.origin, threadId: threadId) else { throw T3DeviceError.notFound }
        let window = try T3ThreadContent.window(try await send(authorized(url)), threadId: threadId)
        var run = T3ThreadContent.History(unreachable: window.next.more && window.next.cursor == nil)
        if let start = window.next.cursor { run = try await history(threadId: threadId, from: start) }
        let json = T3ThreadContent.transcript(threadId: threadId, title: window.title, updatedAt: window.updatedAt, rows: run.rows + window.rows)
        return try await assemble(json, threadId: threadId, history: run)
    }

    private func history(threadId: String, from start: String) async throws -> T3ThreadContent.History {
        var run = T3ThreadContent.History(cursor: start)
        var seen = Set<String>()
        while run.pages < T3ThreadContent.maxHistoryPages, let current = run.cursor {
            guard seen.insert(current).inserted else {
                run.cursor = nil
                run.unreachable = true
                return run
            }
            try Task.checkCancellation()
            guard let url = T3ThreadPath.history(origin: credential.origin, threadId: threadId, cursor: current) else {
                throw T3DeviceError.malformed("a history cursor")
            }
            let page: (rows: [T3Json], next: T3ThreadContent.Next)
            do { page = try T3ThreadContent.historyPage(try await send(authorized(url))) }
            catch let error as T3DeviceError where !error.endsPairing {
                try Task.checkCancellation()
                return run
            }
            run.pages += 1
            run.rows = page.rows + run.rows
            run.cursor = page.next.cursor
            run.unreachable = page.next.more && page.next.cursor == nil
        }
        return run
    }

    private func assemble(_ json: T3Json, threadId: String, history: T3ThreadContent.History) async throws -> T3ThreadContent {
        var transcript = try T3ThreadContent.extract(json, threadId: threadId)
        transcript.olderCursor = history.cursor
        transcript.olderUnreachable = history.unreachable
        transcript.historyPages = history.pages
        let all = T3ThreadContent.toolItems(json, threadId: threadId)
        let tools = Array(all.suffix(T3ThreadContent.maxToolItems))
        transcript.uncheckedTools = Array(all.dropLast(tools.count))
        guard !tools.isEmpty else { return transcript }
        let images = try await (toolImageReader ?? socketToolImages)(tools)
        return transcript.merged(toolImages: images)
    }

    private func socketToolImages(_ tools: [T3ThreadContent.ToolItem]) async throws -> [T3ContentItem] {
        let rpc = T3AssetSocket(client: self)
        defer { rpc.close() }
        var images = tools.map { tool in toolCache?.count(tool).map { T3ThreadContent.toolImages(count: $0, tool: tool) } }
        let missing = images.indices.filter { images[$0] == nil }
        let payloads = missing.map { T3Json.object(["threadId": .string(tools[$0].threadId), "itemId": .string(tools[$0].itemId)]) }
        try await rpc.each("orchestration.getTurnItem", payloads: payloads, window: toolWindow, stall: toolStall) { index, detail in
            let tool = tools[missing[index]]
            let found = T3ThreadContent.toolImages(detail: detail, tool: tool)
            images[missing[index]] = found
            toolCache?.store(found.count, for: tool, detail: detail)
        }
        return images.compactMap { $0 }.flatMap { $0 }
    }

    func bytes(_ item: T3ContentItem) async throws -> Data {
        switch item.source {
        case .attachment(let ref):
            return try await asset(.object([
                "_tag": .string("attachment"), "attachmentId": .string(ref.id), "fileName": .string(ref.name), "mimeType": .string(ref.mimeType),
            ]))
        case .toolImage(let threadId, let itemId, let index):
            return try await asset(.object([
                "_tag": .string("tool-output-image"), "threadId": .string(threadId), "itemId": .string(itemId), "index": .number(Double(index)),
            ]))
        case .inline(let text):
            return Data(text.utf8)
        case .hostFile(let threadId, let path):
            guard credential.readsLinkedFiles else { throw T3DeviceError.insufficientScope(T3DeviceScope.filesystemRead) }
            return try await asset(.object(["_tag": .string("media-file"), "threadId": .string(threadId), "path": .string(path)]))
        }
    }

    func linkedFile(threadId: String, path: String) async throws -> Data {
        guard credential.readsLinkedFiles else { throw T3DeviceError.insufficientScope(T3DeviceScope.filesystemRead) }
        return try await asset(.object([
            "_tag": .string("media-file"), "threadId": .string(threadId), "path": .string(path), "disposition": .string("attachment"),
        ]))
    }

    private func asset(_ resource: T3Json) async throws -> Data {
        let rpc = T3AssetSocket(client: self)
        defer { rpc.close() }
        let url = try await rpc.assetUrl(resource)
        let (data, status) = try await Self.fetch(URLRequest(url: url), session: session)
        guard status == 200 else { throw status == 404 ? T3DeviceError.notFound : T3DeviceError.http(status) }
        return data
    }

    func authorized(_ path: String, method: String = "GET") -> URLRequest {
        authorized(credential.origin.appending(path: path), method: method)
    }

    func authorized(_ url: URL, method: String = "GET") -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(String(Self.protocolVersion), forHTTPHeaderField: Self.protocolHeader)
        return req
    }

    func send(_ req: URLRequest) async throws -> T3Json {
        let (data, status) = try await Self.fetch(req, session: session)
        let body = try? JSONDecoder().decode(T3Json.self, from: data)
        if status == 200, let body { return body }
        throw Self.failure(status: status, body: body)
    }

    private func get(_ path: String) async throws -> T3Json { try await send(authorized(path)) }


    static func failure(status: Int, body: T3Json?) -> T3DeviceError {
        switch status {
        case 200: return .malformed("an answer")
        case 401:
            switch body?["credentialFailureReason"]?.string {
            case "session_revoked": return .revoked
            case "session_expired": return .expired
            default: return .signedOut
            }
        case 403:
            if body?["code"]?.string == "insufficient_scope" {
                return .insufficientScope(body?["requiredPermission"]?.string ?? body?["requiredScope"]?.string ?? "more access")
            }
            return .http(403)
        case 404: return .notFound
        case 426: return .protocolIncompatible(body?["orchestrationProtocolVersion"].map { "\($0)" } ?? "unknown")
        case 400 where body?["reason"]?.string == "thread_transcript_too_large": return .tooLarge
        default: return .http(status)
        }
    }

    static func fetch(_ req: URLRequest, session: URLSession) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: req)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw T3DeviceError.transport("Redline could not reach T3 Code.")
        }
    }
}

final class T3AssetSocket: @unchecked Sendable {
    static let window = 8
    static let maxMessageBytes = 16 * 1024 * 1024
    static let maxSilentStalls = 3
    private static let closed = T3DeviceError.transport("The T3 Code socket closed.")

    private enum Unattributed: Error { case stalled, tooLarge, defect }

    private let client: T3DeviceClient
    private var task: URLSessionWebSocketTask?
    private var nextId = 1

    init(client: T3DeviceClient) {
        self.client = client
    }

    func assetUrl(_ resource: T3Json) async throws -> URL {
        let value = try await call("assets.createUrl", payload: .object(["resource": resource]))
        guard let relative = value["relativeUrl"]?.string, relative.hasPrefix("/api/assets/"), !relative.contains(".."),
              let url = URL(string: relative, relativeTo: client.credential.origin)?.absoluteURL,
              T3Pairing.sameOrigin(url, client.credential.origin) else {
            throw T3DeviceError.malformed("an attachment address")
        }
        return url
    }

    func call(_ tag: String, payload: T3Json) async throws -> T3Json {
        try Self.value(try await exit(tag, payload: payload, timeout: .seconds(20)))
    }

    func exit(_ tag: String, payload: T3Json, timeout: Duration) async throws -> T3Json? {
        let socket = try await open()
        let id = takeId()
        try await socket.send(.string(try Self.request(id, tag: tag, payload: payload)))
        return try await withThrowingTaskGroup(of: T3Json?.self) { group in
            group.addTask { try await self.exit(socket, id: id) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw T3DeviceError.transport("T3 Code did not answer in time.")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw T3DeviceError.malformed("an attachment reply") }
            return first
        }
    }

    func each(_ tag: String, payloads: [T3Json], window: Int, stall: Duration, answered: (Int, T3Json) -> Void) async throws {
        var queue = ArraySlice(payloads.indices)
        var suspects: Set<Int> = []
        var silentStalls = 0
        while !queue.isEmpty {
            try Task.checkCancellation()
            let socket: URLSessionWebSocketTask
            do { socket = try await open() }
            catch let error as T3DeviceError where !error.endsPairing { return }
            var waiting: [String: Int] = [:]
            var deadline = ContinuousClock.now + stall
            do {
                while !queue.isEmpty || !waiting.isEmpty {
                    while waiting.count < max(window, 1), let index = queue.first,
                          waiting.isEmpty || !(suspects.contains(index) || waiting.values.contains(where: suspects.contains)) {
                        queue.removeFirst()
                        if waiting.isEmpty { deadline = .now + stall }
                        let id = takeId()
                        waiting[id] = index
                        let request = try Self.request(id, tag: tag, payload: payloads[index])
                        Self.post(request, to: socket)
                    }
                    for m in Self.messages(try await receive(socket, until: deadline)) {
                        switch m["_tag"]?.string {
                        case "Ping": Self.post(#"{"_tag":"Pong"}"#, to: socket)
                        case "Defect", "ClientProtocolError": throw Unattributed.defect
                        case "Exit":
                            guard let id = Self.requestId(m["requestId"]), let index = waiting.removeValue(forKey: id) else { continue }
                            silentStalls = 0
                            deadline = .now + stall
                            if let value = try? Self.value(m["exit"]) { answered(index, value) }
                        default: continue
                        }
                    }
                }
            } catch let failure as Unattributed {
                close()
                if failure == .stalled {
                    silentStalls += 1
                    if silentStalls >= Self.maxSilentStalls { return }
                }
                if waiting.count > 1 {
                    suspects.formUnion(waiting.values)
                    queue = ArraySlice(waiting.values.sorted()) + queue
                }
            }
        }
    }

    // Why: awaiting URLSessionWebSocketTask.send on a dropped socket can never return; receive() reports the failure.
    private static func post(_ text: String, to socket: URLSessionWebSocketTask) {
        socket.send(.string(text)) { _ in }
    }

    private func receive(_ socket: URLSessionWebSocketTask, until deadline: ContinuousClock.Instant) async throws -> Data {
        let watchdog = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            socket.cancel()
        }
        defer { watchdog.cancel() }
        do {
            // Why: cancelling the Swift task does not end URLSessionWebSocketTask.receive(), only closing the socket does.
            let frame = try await withTaskCancellationHandler { try await socket.receive() } onCancel: { socket.cancel() }
            return Self.data(frame)
        } catch {
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline { throw Unattributed.stalled }
            // Why: URLSession reports a message over maximumMessageSize only as POSIX EMSGSIZE.
            let cause = error as NSError
            if cause.domain == NSPOSIXErrorDomain, cause.code == Int(EMSGSIZE) { throw Unattributed.tooLarge }
            throw Self.closed
        }
    }

    private func takeId() -> String {
        defer { nextId += 1 }
        return String(nextId)
    }

    private static func request(_ id: String, tag: String, payload: T3Json) throws -> String {
        let request: T3Json = .object([
            "_tag": .string("Request"), "id": .string(id), "tag": .string(tag), "headers": .array([]), "payload": payload,
        ])
        return String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    }

    private static func requestId(_ value: T3Json?) -> String? {
        if case .number(let n)? = value { return Int(exactly: n).map(String.init) }
        return value?.string
    }

    private static func data(_ frame: URLSessionWebSocketTask.Message) -> Data {
        switch frame {
        case .string(let s): Data(s.utf8)
        case .data(let d): d
        @unknown default: Data()
        }
    }

    func close() {
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
    }

    private func open() async throws -> URLSessionWebSocketTask {
        if let task { return task }
        let ticket = try await client.send(client.authorized("api/auth/websocket-ticket/rpc", method: "POST"))
        guard let value = ticket["ticket"]?.string else { throw T3DeviceError.malformed("a socket ticket") }
        var c = URLComponents(url: client.credential.origin.appending(path: "ws"), resolvingAgainstBaseURL: false)
        c?.scheme = client.credential.origin.scheme == "https" ? "wss" : "ws"
        c?.queryItems = [.init(name: "wsTicket", value: value), .init(name: "orchestrationProtocol", value: String(T3DeviceClient.protocolVersion))]
        guard let url = c?.url else { throw T3DeviceError.malformed("a socket address") }
        let t = URLSession.shared.webSocketTask(with: url)
        t.maximumMessageSize = Self.maxMessageBytes
        t.resume()
        task = t
        return t
    }

    private func exit(_ socket: URLSessionWebSocketTask, id: String) async throws -> T3Json? {
        for _ in 0..<64 {
            let frame: URLSessionWebSocketTask.Message
            do { frame = try await socket.receive() }
            catch { throw Self.closed }
            let messages = Self.messages(Self.data(frame))
            for m in messages {
                switch m["_tag"]?.string {
                case "Ping": try? await socket.send(.string(#"{"_tag":"Pong"}"#))
                case "Defect", "ClientProtocolError": throw T3DeviceError.malformed("an attachment reply")
                case "Exit" where m["requestId"]?.string == id || m["requestId"] == .number(Double(id) ?? -1):
                    return m["exit"]
                default: continue
                }
            }
        }
        throw T3DeviceError.malformed("an attachment reply")
    }

    static func messages(_ data: Data) -> [T3Json] {
        if let json = try? JSONDecoder().decode(T3Json.self, from: data) {
            return if case .array(let list) = json { list } else { [json] }
        }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(T3Json.self, from: Data($0)) }
    }

    static func value(_ exit: T3Json?) throws -> T3Json {
        guard let exit else { throw T3DeviceError.malformed("an attachment reply") }
        if exit["_tag"]?.string == "Success", let value = exit["value"] { return value }
        guard case .array(let causes)? = exit["cause"] else { throw T3DeviceError.malformed("an attachment reply") }
        for cause in causes {
            guard cause["_tag"]?.string == "Fail", let error = cause["error"] else { continue }
            if let scope = error["requiredPermission"]?.string ?? error["requiredScope"]?.string { throw T3DeviceError.insufficientScope(scope) }
            throw T3DeviceError.notFound
        }
        throw T3DeviceError.malformed("an attachment reply")
    }
}

enum T3LinkedFiles {
    static func paths(in text: String) -> [String] {
        let patterns = [#"\]\(([^)\s]+\.(?:md|markdown))\)"#, #"`([^`\s]+\.(?:md|markdown))`"#]
        var seen = Set<String>()
        var out: [String] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                var path = String(text[range])
                if let hash = path.firstIndex(of: "#") { path = String(path[..<hash]) }
                guard usable(path), seen.insert(path).inserted else { continue }
                out.append(path)
            }
        }
        return out
    }

    static func imagePaths(in text: String) -> [String] {
        let patterns = [#"!\[[^\]]*\]\(\s*<([^>\n]+)>\s*\)"#, #"!\[[^\]]*\]\(\s*([^)<\s]+)\s*\)"#]
        var seen = Set<String>()
        var out: [String] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let path = String(text[range]).trimmingCharacters(in: .whitespaces)
                let ext = (path as NSString).pathExtension.lowercased()
                guard imageExtensions.contains(ext), usable(path), seen.insert(path).inserted else { continue }
                out.append(path)
            }
        }
        return out
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic"]

    static func usable(_ path: String) -> Bool {
        guard !path.isEmpty, path.count <= 4096, !path.contains("://"), !path.hasPrefix("~") else { return false }
        return !path.split(separator: "/").contains("..")
    }
}
