import Foundation
import Testing
@testable import RedlineT3

private struct BrowserFailed: Error {}

private func oauthHost(_ call: Call, _ host: String) -> Reply? {
    switch call.path {
    case "/mcp" where call.method == "ping":
        return .status(401, ["WWW-Authenticate": "Bearer resource_metadata=\"https://\(host)/.well-known/oauth-protected-resource/mcp\""])
    case "/.well-known/oauth-protected-resource/mcp":
        return .json(200, .object(["authorization_servers": .array([.string("https://\(host)")])]))
    case "/.well-known/oauth-authorization-server":
        return .json(200, .object([
            "issuer": .string("https://\(host)"), "authorization_endpoint": .string("https://\(host)/oauth/authorize"),
            "token_endpoint": .string("https://\(host)/oauth/token"), "registration_endpoint": .string("https://\(host)/oauth/register"),
            "code_challenge_methods_supported": .array([.string("S256")]),
        ]))
    case "/oauth/register":
        return .json(201, .object(["client_id": .string("client-1")]))
    case "/oauth/token":
        return .json(200, .object([
            "access_token": .string("token-1"), "token_type": .string("Bearer"), "expires_in": .number(3600),
            "scope": .string("orchestration:read orchestration:operate"),
        ]))
    default:
        return nil
    }
}

private func signInHost() -> (Script, T3OAuth) {
    let box = HostBox()
    let script = Script { call, _ in oauthHost(call, box.host) }
    let (session, endpoint) = ScriptedProtocol.session(script)
    box.host = endpoint.host ?? ""
    return (script, T3OAuth(endpoint: endpoint, session: session))
}

private final class HostBox: @unchecked Sendable {
    var host = ""
}

private func form(_ body: Data) -> [String: String] {
    var c = URLComponents()
    c.percentEncodedQuery = String(decoding: body, as: UTF8.self)
    return Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

@Suite struct SignIn {
    @Test func signInDiscoversRegistersReceivesTheLoopbackRedirectAndExchangesTheCode() async throws {
        let (script, oauth) = signInHost()
        let credential = try await oauth.signIn { url in
            let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            let redirect = try #require(items["redirect_uri"].flatMap(URL.init(string:)))
            let state = try #require(items["state"])
            var back = try #require(URLComponents(url: redirect, resolvingAgainstBaseURL: false))
            back.queryItems = [.init(name: "code", value: "code-1"), .init(name: "state", value: state)]
            let (data, response) = try await URLSession(configuration: .ephemeral).data(from: try #require(back.url))
            #expect((response as? HTTPURLResponse)?.statusCode == 200)
            #expect(String(decoding: data, as: UTF8.self) == "Redline is signed in. Return to the app.")
            #expect(redirect.path == "/redline/callback" && redirect.host == "127.0.0.1")
        }
        #expect(credential.accessToken == "token-1")
        #expect(credential.clientId == "client-1")
        #expect(credential.scope == "orchestration:read orchestration:operate")
        #expect(!credential.expired)

        let token = form(try #require(script.paths("/oauth/token").first).body)
        #expect(token["grant_type"] == "authorization_code")
        #expect(token["code"] == "code-1")
        #expect(token["client_id"] == "client-1")
        #expect(token["code_verifier"]?.count == 43)
        #expect(token["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)
        let registration = try JSONDecoder().decode(T3Json.self, from: try #require(script.paths("/oauth/register").first).body)
        #expect(registration["token_endpoint_auth_method"] == .string("none"))
    }

    @Test func signInEndsWithTheErrorWhenTheBrowserFails() async {
        let (_, oauth) = signInHost()
        await #expect(throws: BrowserFailed.self) { try await oauth.signIn { _ in throw BrowserFailed() } }
    }

    @Test func signInEndsWhenTheReviewerCancels() async throws {
        let (_, oauth) = signInHost()
        let (opened, mark) = AsyncStream<Void>.makeStream()
        let pending = Task { try await oauth.signIn { _ in mark.yield() } }
        for await _ in opened { break }
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
    }

    @Test func discoveryRefusesAServerWithoutS256() async {
        let box = HostBox()
        let script = Script { call, _ in
            if call.path == "/.well-known/oauth-authorization-server" {
                return .json(200, .object([
                    "issuer": .string("https://\(box.host)"), "authorization_endpoint": .string("a"), "token_endpoint": .string("t"),
                    "registration_endpoint": .string("r"), "code_challenge_methods_supported": .array([.string("plain")]),
                ]))
            }
            return oauthHost(call, box.host)
        }
        let (session, endpoint) = ScriptedProtocol.session(script)
        box.host = endpoint.host ?? ""
        await #expect(throws: T3OAuthError.discovery("authorization server does not offer S256 for https://\(box.host)")) {
            try await T3OAuth(endpoint: endpoint, session: session).discover()
        }
    }
}

@Suite struct Paging {
    @Test func aCaptureSplitAcrossTruncatedTextAndOlderPagesIsStillFound() async throws {
        let fenced = "Moved.\n\n\(Fixture.fenced(Fixture.v13Moved))"
        let cut = fenced.index(fenced.startIndex, offsetBy: 40)
        @Sendable func truncated(_ text: String, next: Int?) -> T3Json {
            guard case .object(var fields) = T3Reply.item(9, "assistant_message", text, run: "run-2") else { return .null }
            fields["textTruncated"] = .bool(next != nil)
            fields["nextTextOffset"] = next.map { .number(Double($0)) } ?? .null
            return .object(fields)
        }
        let (script, api) = Script.api { call, _ in
            guard call.tool == "t3_thread_read" else { return nil }
            if call.arguments["itemId"] == .string("item-9") {
                return .result(T3Reply.read([truncated(String(fenced[cut...]), next: nil)]))
            }
            if call.arguments["beforePosition"] == .number(5) {
                return .result(T3Reply.read([T3Reply.item(1, "assistant_message", Fixture.fenced(Fixture.v12), run: "run-0")]))
            }
            return .result(.object([
                "items": .array([truncated(String(fenced[..<cut]), next: 40)]), "nextPosition": .null, "hasMore": .bool(false),
                "earlierPosition": .number(5),
            ]))
        }
        #expect(try await T3Reviewer(api: api).latestCapture(threadId: "t1") == Fixture.v13Moved)
        #expect(script.tools("t3_thread_read").contains { $0.arguments["textOffset"] == .number(40) })
        #expect(try await T3Capture.latest(in: [api.fullText(threadId: "t1", item: T3Item(
            position: 9, itemId: "item-9", runId: "run-2", messageId: "msg-9", type: "assistant_message", status: "completed",
            text: String(fenced[..<cut]), textTruncated: true, nextTextOffset: 40))]) == Fixture.v13Moved)
    }
}

@MainActor
@Suite struct DeliveryRecovery {
    @Test func anUncertainSendThatCheckAgainFindsFollowsTheRunWithoutASecondSend() async {
        let (script, api) = Script.api { call, index in
            switch call.tool {
            case "t3_attachment_prepare_upload": return .result(T3Reply.upload())
            case "t3_thread_send_attachments": return .status(502, [:])
            case "t3_thread_wait": return .result(T3Reply.wait("completed"))
            case "t3_thread_read":
                let user = T3Reply.item(2, "user_message", "Redline review nonce-found")
                let reply = T3Reply.item(3, "assistant_message", "Done.")
                return .result(T3Reply.read(index == 0 ? [] : [user, reply]))
            default: return nil
            }
        }
        let reviewer = T3Reviewer(api: api)
        let delivery = T3Delivery(nonce: "nonce-found")
        delivery.send(Fixture.draft("nonce-found"), threadId: "t1", reviewer: reviewer)
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .uncertain = delivery.phase else { Issue.record("expected uncertain, got \(delivery.phase)"); return }
        delivery.checkAgain(reviewer: reviewer)
        for _ in 0..<400 where delivery.busy { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .replied(let sent, let outcome) = delivery.phase else { Issue.record("expected replied, got \(delivery.phase)"); return }
        #expect(sent.status == "unknown" && outcome.reply == "Done.")
        #expect(script.tools("t3_thread_send_attachments").count == 1)
    }
}
