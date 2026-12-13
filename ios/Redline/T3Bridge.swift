import AuthenticationServices
import Foundation
import Security
import UIKit

extension T3Capture {
    var pageElements: [PageElement] {
        elements.map { PageElement(selector: $0.selector, role: $0.role, text: $0.text, rect: Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h)) }
    }

    func target(mark: UUID, matched: PageElement) -> T3Target? {
        guard let e = elements.first(where: { $0.selector == matched.selector && $0.text == matched.text }) else { return nil }
        return T3Target(markId: mark.uuidString, elementId: e.id, captureId: captureId, revision: revision, label: matched.label)
    }
}

@MainActor
final class T3BrowserSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var task: Task<T3Credential, Error>?

    func signIn(endpoint: URL, supervised: Bool) async throws -> T3Credential {
        let task = Task { try await T3OAuth(endpoint: endpoint).signIn(supervised: supervised) { url in await self.open(url) } }
        self.task = task
        defer { cancel() }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func open(_ url: URL) {
        // Why: T3 accepts only https or loopback redirects, so the loopback listener completes the sign-in and this scheme never fires.
        let s = ASWebAuthenticationSession(url: url, callback: .customScheme("redline")) { [weak self] _, error in
            guard error != nil else { return }
            Task { @MainActor in self?.task?.cancel() }
        }
        s.presentationContextProvider = self
        s.prefersEphemeralWebBrowserSession = false
        session = s
        s.start()
    }

    func cancel() {
        task = nil
        session?.cancel()
        session = nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

enum T3CredentialStore {
    private static let account = "t3-mcp"

    static func load() -> T3Credential? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let credential = try? JSONDecoder().decode(T3Credential.self, from: data), !credential.expired else { return nil }
        return credential
    }

    static func save(_ credential: T3Credential) {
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
