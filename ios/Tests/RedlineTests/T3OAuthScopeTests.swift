import Foundation
import Testing
@testable import RedlineT3

@Suite struct T3OAuthScopeTests {
    @Test func identifiesKnownReadOnlyScopesWithoutTreatingUnknownScopesAsReadOnly() {
        let endpoint = URL(string: "https://t3.example/mcp")!
        func credential(_ scope: String) -> T3Credential {
            T3Credential(endpoint: endpoint, clientId: "client", accessToken: "token",
                         expiresAt: Date().addingTimeInterval(3600), scope: scope)
        }

        #expect(credential("orchestration:read").readOnly)
        #expect(credential("other:scope orchestration:read").readOnly)
        #expect(!credential("orchestration:read orchestration:operate").readOnly)
        #expect(!credential("").readOnly)
        #expect(!credential("unknown").readOnly)
    }

    @Test func supervisedAuthorizationRequestsTheKnownT3OperationScope() throws {
        let oauth = T3OAuth(endpoint: URL(string: "https://t3.example/mcp")!)
        let server = T3OAuthServer(issuer: "https://t3.example", authorization_endpoint: "https://t3.example/oauth/authorize",
                                   token_endpoint: "https://t3.example/oauth/token", registration_endpoint: "https://t3.example/oauth/register",
                                   code_challenge_methods_supported: ["S256"])
        let pkce = T3Pkce.make()
        let url = try #require(oauth.authorizeUrl(server, clientId: "client", redirectUri: "http://127.0.0.1:1234/redline/callback",
                                                   pkce: pkce, supervised: true))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "scope" }?.value == "orchestration:read orchestration:operate")
    }
}
