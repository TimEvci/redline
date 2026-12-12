import CryptoKit
import Foundation
import Testing
@testable import RedlineT3

@Suite struct JsonValues {
    @Test func decodesAndEncodesEveryKind() throws {
        let text = #"{"a":null,"b":true,"c":2.5,"d":"x","e":[1,"y"],"f":{"g":false}}"#
        let value = try JSONDecoder().decode(T3Json.self, from: Data(text.utf8))
        #expect(value == .object([
            "a": .null, "b": .bool(true), "c": .number(2.5), "d": .string("x"),
            "e": .array([.number(1), .string("y")]), "f": .object(["g": .bool(false)]),
        ]))
        #expect(try JSONDecoder().decode(T3Json.self, from: JSONEncoder().encode(value)) == value)
        #expect(value["d"]?.string == "x")
        #expect(value["missing"] == nil)
        #expect(T3Json.string("x")["d"] == nil)
    }

    @Test func aMissingFieldIsAProtocolViolation() {
        #expect(throws: T3Error.self) { try T3Json.object([:]).field("projects") }
        #expect(throws: Never.self) { try T3Json.object(["projects": .array([])]).field("projects") }
    }

    @Test func toolPayloadsDecodeIntoModels() throws {
        let sent = try T3Json.object([
            "threadId": .string("t1"), "messageId": .string("m1"), "runId": .string("r1"), "status": .string("running"),
        ]).decode(T3Sent.self)
        #expect(sent == T3Sent(threadId: "t1", messageId: "m1", runId: "r1", status: "running"))
        let upload = try T3Json.object([
            "attachmentId": .string("a1"), "relativeUrl": .string("/uploads/a1"), "expiresAt": .number(1), "uploadUrl": .null,
        ]).decode(T3Upload.self)
        #expect(upload.uploadUrl == nil && upload.relativeUrl == "/uploads/a1")
    }
}

@Suite struct Transport {
    @Test func sseKeepsEveryDataEventAndJoinsMultiLineData() {
        let body = "event: message\r\ndata: {\"id\":1,\r\ndata: \"result\":{}}\r\n\r\n: keep-alive\n\ndata:{\"id\":2}\ndata: not json\n\ndata: {\"id\":3}"
        #expect(T3McpClient.sseMessages(Data(body.utf8)) == [
            .object(["id": .number(1), "result": .object([:])]), .object(["id": .number(3)]),
        ])
    }

    @Test func resourceMetadataIsReadFromTheChallenge() {
        let header = #"Bearer error="invalid_token", resource_metadata="https://host.example.com/.well-known/oauth-protected-resource/mcp""#
        #expect(T3McpClient.resourceMetadata(header)?.absoluteString == "https://host.example.com/.well-known/oauth-protected-resource/mcp")
        #expect(T3McpClient.resourceMetadata("Bearer") == nil)
        #expect(T3McpClient.resourceMetadata(#"Bearer resource_metadata="unterminated"#) == nil)
        #expect(T3McpClient.resourceMetadata(nil) == nil)
    }

    @Test func aThreadThatWaitsOnAQuestionIsBlocked() throws {
        func thread(_ status: String, _ waiting: Bool?) throws -> T3Thread {
            var fields: [String: T3Json] = [
                "threadId": .string("t"), "projectId": .string("p"), "title": .string("T"), "status": .string(status), "model": .string("m"),
            ]
            if let waiting { fields["waitingForInput"] = .bool(waiting) }
            return try T3Json.object(fields).decode(T3Thread.self)
        }
        #expect(try thread("idle", true).blocked)
        #expect(try thread("waiting", nil).blocked)
        #expect(try !thread("idle", false).blocked)
        #expect(try !thread("running", nil).blocked)
    }

    @Test func onlyToolAndSignInErrorsAreDefinite() {
        #expect(T3Reviewer.definite(T3Error.tool(code: "error", message: "no")))
        #expect(T3Reviewer.definite(T3Error.unauthorized(resourceMetadata: nil)))
        #expect(!T3Reviewer.definite(T3Error.sessionLost))
        #expect(!T3Reviewer.definite(T3Error.http(502, "")))
        #expect(!T3Reviewer.definite(URLError(.timedOut)))
        #expect(!T3Reviewer.definite(T3Error.protocolViolation("x")))
    }
}

@Suite struct OAuth {
    let server = T3OAuthServer(issuer: "https://host.example.com", authorization_endpoint: "https://host.example.com/oauth/authorize",
                               token_endpoint: "https://host.example.com/oauth/token", registration_endpoint: "https://host.example.com/oauth/register",
                               code_challenge_methods_supported: ["S256"])
    let pkce = T3Pkce(verifier: "verifier", challenge: "challenge", state: "state-1")

    @Test func pkceUsesAnUnpaddedUrlSafeS256Challenge() throws {
        let made = T3Pkce.make()
        #expect(made.verifier.count == 43)
        #expect(made.state.count == 22)
        #expect(made.challenge == T3Pkce.base64url(Data(SHA256.hash(data: Data(made.verifier.utf8)))))
        for value in [made.verifier, made.challenge, made.state] {
            #expect(!value.contains("+") && !value.contains("/") && !value.contains("="))
        }
        #expect(T3Pkce.base64url(Data([0xFB, 0xFF, 0xFE])) == "-__-")
        #expect(T3Pkce.make().verifier != made.verifier)
    }

    @Test func theAuthorizeUrlCarriesPkceStateAndResource() throws {
        let endpoint = try #require(URL(string: "https://host.example.com/mcp"))
        let url = try #require(T3OAuth(endpoint: endpoint).authorizeUrl(server, clientId: "c1", redirectUri: T3OAuth.redirectUri(port: 5173), pkce: pkce))
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items == [
            "response_type": "code", "client_id": "c1", "redirect_uri": "http://127.0.0.1:5173/redline/callback",
            "code_challenge": "challenge", "code_challenge_method": "S256", "state": "state-1", "resource": "https://host.example.com/mcp",
        ])
    }

    @Test func theCallbackGivesTheCodeOnlyForTheMatchingStateAndIssuer() throws {
        func code(_ query: String) throws -> String {
            try T3OAuth.code(from: URL(string: "http://127.0.0.1:5173/redline/callback?\(query)")!, server: server, pkce: pkce)
        }
        #expect(try code("code=abc&state=state-1") == "abc")
        #expect(try code("code=abc&state=state-1&iss=https://host.example.com") == "abc")
        #expect(throws: T3OAuthError.callback("state mismatch")) { try code("code=abc&state=other") }
        #expect(throws: T3OAuthError.callback("issuer mismatch")) { try code("code=abc&state=state-1&iss=https://evil.example.com") }
        #expect(throws: T3OAuthError.callback("no code")) { try code("state=state-1") }
        #expect(throws: T3OAuthError.callback("The user said no")) { try code("error=access_denied&error_description=The%20user%20said%20no") }
        #expect(throws: T3OAuthError.callback("access_denied")) { try code("error=access_denied") }
    }

    @Test func aCredentialExpiresAtItsDeadline() throws {
        let endpoint = try #require(URL(string: "https://host.example.com/mcp"))
        func credential(_ offset: TimeInterval) -> T3Credential {
            T3Credential(endpoint: endpoint, clientId: "c", accessToken: "t", expiresAt: Date().addingTimeInterval(offset), scope: "orchestration:read")
        }
        #expect(credential(-1).expired)
        #expect(!credential(3600).expired)
    }
}
