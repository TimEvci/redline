import Foundation
import Observation
import UIKit

enum T3DeviceStore {
    private static let account = "t3-device"

    static func load() -> T3DeviceCredential? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let credential = try? JSONDecoder().decode(T3DeviceCredential.self, from: data), !credential.expired else { return nil }
        return credential
    }

    static func save(_ credential: T3DeviceCredential) {
        guard let data = try? JSONEncoder().encode(credential) else { return }
        clear()
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                   kSecValueData as String: data]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account] as CFDictionary)
    }
}

enum T3Asset: Equatable, Sendable {
    case loading
    case image(UIImage)
    case markdown(String)
    case failed(String)
}

@MainActor
@Observable
final class T3DeviceLink {
    private(set) var credential: T3DeviceCredential? = T3DeviceStore.load()
    private(set) var pairing = false
    private(set) var problem: String?
    private(set) var contents: [String: T3ThreadContent] = [:]
    private(set) var contentErrors: [String: T3ContentProblem] = [:]
    private(set) var olderLoading: Set<String> = []
    private(set) var olderErrors: [String: String] = [:]
    private(set) var assets: [String: T3Asset] = [:]

    @ObservationIgnored private var pairTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var toolCache = T3ToolImageCache()
    @ObservationIgnored var onForget: (String?) -> Void = { _ in }

    var paired: Bool { credential != nil }

    var native: Bool { credential?.native == true }

    func adopt(_ credential: T3DeviceCredential) {
        pairTask?.cancel()
        T3DeviceStore.save(credential)
        reset()
        problem = nil
        self.credential = credential
    }

    func pair(_ target: T3PairingTarget, linkedFiles: Bool) {
        guard !pairing, !native else { return }
        pairing = true
        problem = nil
        pairTask = Task {
            defer { pairing = false; pairTask = nil }
            do {
                let credential = try await T3DeviceClient.pair(target, linkedFiles: linkedFiles)
                T3DeviceStore.save(credential)
                reset()
                self.credential = credential
                Haptics.success()
            } catch let error as T3DeviceError {
                problem = error.message
            } catch {
                problem = error is CancellationError ? "Pairing cancelled." : "Pairing failed."
            }
        }
    }

    func cancelPairing() { pairTask?.cancel() }

    func forget(message: String? = nil, notify: Bool = true) {
        let wasNative = native
        T3DeviceStore.clear()
        reset()
        credential = nil
        problem = message
        if notify, wasNative { onForget(message) }
    }

    private func reset() {
        generation += 1
        toolCache = T3ToolImageCache()
        contents = [:]
        contentErrors = [:]
        olderLoading = []
        olderErrors = [:]
        assets = [:]
    }

    #if DEBUG
    func debugStore(_ content: T3ThreadContent, image: UIImage, for item: T3ContentItem) {
        contents[content.threadId] = content
        assets[Self.assetKey(threadId: content.threadId, itemId: item.id)] = .image(image)
    }
    #endif

    nonisolated static func assetKey(threadId: String, itemId: String) -> String { "\(threadId)\u{1F}\(itemId)" }

    func asset(_ item: T3ContentItem, threadId: String) -> T3Asset? { assets[Self.assetKey(threadId: threadId, itemId: item.id)] }

    func load(threadId: String, mcpEnvironmentId: String?) async {
        guard credential != nil else { return }
        _ = try? await read(threadId: threadId, mcpEnvironmentId: mcpEnvironmentId)
    }

    func read(threadId: String, mcpEnvironmentId: String?) async throws -> T3ThreadContent {
        guard let credential else { throw T3DeviceError.signedOut }
        if let mismatch = T3DeviceMatch.problem(device: credential, mcpEnvironmentId: mcpEnvironmentId) {
            contentErrors[threadId] = T3ContentProblem(.otherHost(mismatch))
            throw T3DeviceError.otherHost(mismatch)
        }
        let client = T3DeviceClient(credential: credential, toolCache: toolCache)
        let started = generation
        do {
            try await client.verifyHost()
            let content = try await client.content(threadId: threadId)
            guard started == generation else { throw CancellationError() }
            let keep = Set(content.items.map { Self.assetKey(threadId: threadId, itemId: $0.id) })
            let prefix = Self.assetKey(threadId: threadId, itemId: "")
            for key in assets.keys where key.hasPrefix(prefix) {
                if !keep.contains(key) || isFailed(key) { assets[key] = nil }
            }
            contents[threadId] = content
            contentErrors[threadId] = nil
            olderErrors[threadId] = nil
            T3Log.library.info("device transcript items=\(content.items.count, privacy: .public) skipped=\(content.skipped, privacy: .public) partial=\(content.partial, privacy: .public) pages=\(content.historyPages, privacy: .public) uncheckedTools=\(content.uncheckedTools.count, privacy: .public) toolImages=\(content.items.filter(\.isToolImage).count, privacy: .public) withRun=\(content.items.filter { $0.runId != nil }.count, privacy: .public)")
            return content
        } catch let error as T3DeviceError {
            guard started == generation else { throw CancellationError() }
            contentErrors[threadId] = T3ContentProblem(error)
            if error.endsPairing { forget(message: error.message) }
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard started == generation else { throw CancellationError() }
            contentErrors[threadId] = T3ContentProblem(message: "Couldn\u{2019}t load images.", fix: .retry)
            throw error
        }
    }

    func loadOlder(threadId: String) async {
        guard let credential, let content = contents[threadId], content.canLoadOlder, !olderLoading.contains(threadId) else { return }
        let started = generation
        olderLoading.insert(threadId)
        olderErrors[threadId] = nil
        defer { if started == generation { olderLoading.remove(threadId) } }
        do {
            let more = try await T3DeviceClient(credential: credential, toolCache: toolCache).older(content)
            guard started == generation, contents[threadId] == content else { return }
            contents[threadId] = more
            T3Log.library.info("device older items=\(more.items.count, privacy: .public) partial=\(more.partial, privacy: .public) pages=\(more.historyPages, privacy: .public) uncheckedTools=\(more.uncheckedTools.count, privacy: .public) toolImages=\(more.items.filter(\.isToolImage).count, privacy: .public)")
        } catch let error as T3DeviceError {
            guard started == generation else { return }
            olderErrors[threadId] = error.message
            if error.endsPairing { forget(message: error.message) }
        } catch {
            guard started == generation else { return }
            if !(error is CancellationError) { olderErrors[threadId] = "Couldn\u{2019}t load older images." }
        }
    }

    func load(_ item: T3ContentItem, threadId: String) async {
        let key = Self.assetKey(threadId: threadId, itemId: item.id)
        guard let credential, contents[threadId]?.items.contains(item) == true, assets[key] == nil || isFailed(key) else { return }
        if case .inline(let text) = item.source {
            assets[key] = .markdown(text)
            return
        }
        let started = generation
        assets[key] = .loading
        let result = await fetch(item.kind) { try await T3DeviceClient(credential: credential).bytes(item) }
        if started == generation { assets[key] = result }
    }

    func loadLinked(threadId: String, path: String) async {
        let key = Self.linkedKey(threadId: threadId, path: path)
        guard let credential, assets[key] == nil || isFailed(key) else { return }
        let started = generation
        assets[key] = .loading
        let result = await fetch(.markdown) { try await T3DeviceClient(credential: credential).linkedFile(threadId: threadId, path: path) }
        if started == generation { assets[key] = result }
    }

    nonisolated static func linkedKey(threadId: String, path: String) -> String { assetKey(threadId: threadId, itemId: "file:\(path)") }

    private func isFailed(_ key: String) -> Bool { if case .failed = assets[key] { true } else { false } }

    private func fetch(_ kind: T3ContentItem.Kind, _ body: () async throws -> Data) async -> T3Asset {
        do {
            let data = try await body()
            switch kind {
            case .image:
                let checked = try T3DeviceBytes.image(data)
                let image = await Task.detached(priority: .userInitiated) { Composer.decode(checked, maxDimension: 4096) }.value
                guard let image else { return .failed("This image could not be opened.") }
                T3Log.library.info("device image loaded bytes=\(checked.count, privacy: .public)")
                return .image(image)
            case .markdown:
                let text = try T3DeviceBytes.markdown(data)
                T3Log.library.info("device markdown loaded chars=\(text.count, privacy: .public)")
                return .markdown(text)
            }
        } catch let error as T3DeviceError {
            if error.endsPairing { forget(message: error.message) }
            return .failed(error.message)
        } catch {
            return .failed("Couldn\u{2019}t load this file.")
        }
    }
}

extension T3LinkedFiles {
    #if DEBUG
    static func verify() {
        let text = "See [plan](docs/plan.md), `README.md`, [web](https://x.dev/a.md), `../up.md` and [again](docs/plan.md#top)."
        assert(paths(in: text) == ["docs/plan.md", "README.md"], "linked .md detection")
        let id = "mcp:launch:61f9"
        let url = T3ThreadPath.transcript(origin: URL(string: "http://127.0.0.1:3773")!, threadId: id)?.absoluteString
        assert(url == "http://127.0.0.1:3773/api/orchestration/threads/mcp:launch:61f9/transcript", "thread id must not be double-encoded")
        assert(T3ThreadPath.transcript(origin: URL(string: "http://127.0.0.1:3773")!, threadId: "a/b")?.absoluteString.contains("a%2Fb") == true)
        assert(T3DeviceScope.requested(linkedFiles: false) == ["orchestration:read"], "default pairing asks for read only")
        assert(T3DeviceMatch.problem(device: nil, mcpEnvironmentId: nil) == nil, "pairing stays optional")
        assert(T3Pairing.isMcpCode("READ-Q8RZ3NWD5KTC"), "MCP approval codes are refused")
        assert(T3Pairing.parse(host: "t3.example.com", code: "READ-Q8RZ3NWD5KTC") == .failure(.mcpCode), "MCP code never pairs")
        assert(T3Pairing.parse(link: "https://t3.example.com/#token=PAIRCODE2345") == .success(T3PairingTarget(
            origin: URL(string: "https://t3.example.com")!, code: "PAIRCODE2345", hosted: false)), "fragment token")
        assert(T3Pairing.parse(link: "http://studio.example.com:3773/#token=PAIRCODE2345") == .failure(.insecure), "LAN http refused")
        assert(T3Pairing.parse(link: "https://t3.example.com/") == .failure(.noCode), "link without code")
        assert(T3DeviceClient.failure(status: 401, body: .object(["credentialFailureReason": .string("session_revoked")])) == .revoked)
        assert(T3DeviceClient.failure(status: 403, body: .object(["code": .string("insufficient_scope"),
                                                                    "requiredPermission": .string("filesystem:read")])) == .insufficientScope("filesystem:read"))
        let transcript = T3Json.object(["threadId": .string("t1"), "items": .array([
            .object(["position": .number(4), "item": .object(["type": .string("dynamic_tool"), "id": .string("i1"), "threadId": .string("t1"),
                     "toolName": .string("preview_screenshot"), "outputOmitted": .bool(true)])]),
            .object(["position": .number(6), "item": .object(["type": .string("dynamic_tool"), "id": .string("i3"), "viewedImagePath": .string("a.png")])]),
            .object(["position": .number(7), "item": .object(["type": .string("assistant_message"), "id": .string("m1")])]),
        ])])
        let toolItems = T3ThreadContent.toolItems(transcript, threadId: "t1")
        assert(toolItems == [.init(threadId: "t1", itemId: "i1", toolName: "preview_screenshot", position: 4)], "viewed workspace images stay out")
        let detail = T3Json.object(["item": .object(["type": .string("dynamic_tool"), "id": .string("i1"), "output": .array([
            .object(["type": .string("text"), "text": .string("ok")]),
            .object(["type": .string("image"), "mimeType": .string("image/png")]),
            .object(["type": .string("image"), "mimeType": .string("image/svg+xml")]),
            .object(["type": .string("image"), "source": .object(["type": .string("base64"), "media_type": .string("image/jpeg")])]),
        ])])])
        let tools = T3ThreadContent.toolImages(detail: detail, tool: toolItems[0])
        assert(tools.map(\.source) == [.toolImage(threadId: "t1", itemId: "i1", index: 0), .toolImage(threadId: "t1", itemId: "i1", index: 1)],
               "indexes count only image blocks T3 can serve")
        assert(T3ThreadContent.toolImages(detail: detail, tool: .init(threadId: "t1", itemId: "other", toolName: "", position: 0)).isEmpty,
               "a reply for another item is ignored")
        let base = T3ThreadContent(threadId: "t1", title: "", updatedAt: "", items: [], skipped: 0)
        assert(base.merged(toolImages: tools + tools).items.count == 2, "tool images merge once")
        assert(T3AssetSocket.messages(Data("{\"_tag\":\"Ping\"}\n{\"_tag\":\"Exit\",\"requestId\":\"1\"}\n".utf8)).count == 2, "ndjson frames")
        assert(T3DeviceLink.assetKey(threadId: "a", itemId: "x") != T3DeviceLink.assetKey(threadId: "b", itemId: "x"), "assets stay per thread")
    }
    #endif
}
