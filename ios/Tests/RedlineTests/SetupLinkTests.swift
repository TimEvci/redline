import Foundation
import Testing
@testable import RedlineT3

@Suite struct SetupLinkTests {
    @Test func directHostPreservesPort() {
        #expect(T3SetupLink.manualEndpoint(" https://host.example.com:9443/mcp ")?.absoluteString == "https://host.example.com:9443/mcp")
        #expect(T3SetupLink.manualEndpoint("http://127.0.0.1:3773/mcp") != nil)
    }

    @Test(arguments: ["/mcp", "http://host.example.com/mcp", "https://host.example.com/pair#token=QRDEMO123456",
        "https://host.example.com/mcp?token=QRDEMO123456", "https://user@example.com/mcp", "https://host.example.com/mcp#token=QRDEMO123456"])
    func rejectsUnsafeManualAddresses(_ address: String) { #expect(T3SetupLink.manualEndpoint(address) == nil) }

    @Test func pairingSecretNeverEntersEndpointOrAppLink() throws {
        let target = try #require(T3SetupLink.target("https://host.example.com:9001/pair#token=QRDEMO123456"))
        #expect(target.origin.appending(path: "mcp").absoluteString == "https://host.example.com:9001/mcp")
        #expect(target.code == "QRDEMO123456")
    }

    @Test(arguments: ["http://host.example.com/pair#token=QRDEMO123456", "https://host.example.com/pair?token=QRDEMO123456",
        "https://host.example.com/pair#token=READ-Q8RZ3NWD5KTC", "https://host.example.com/pair#token=one",
        "https://host.example.com/pair?host=elsewhere#token=QRDEMO123456", "https://host.example.com/pair#token=QRDEMO123456&token=another",
        "https://user@example.com/pair#token=QRDEMO123456", "https://host.example.com/wrong#token=QRDEMO123456"])
    func rejectsInvalidSetup(_ link: String) { #expect(T3SetupLink.target(link) == nil) }

    @Test(arguments: ["t3code://pair?pairingUrl=https%3A%2F%2Fhost.example.com%3A9001%2Fpair%23token%3DQRDEMO123456",
        "redline://pair?pairingUrl=https%3A%2F%2Fhost.example.com%3A9001%2Fpair%23token%3DQRDEMO123456"])
    func acceptsTheAppLinkThatT3PairPrints(_ link: String) throws {
        let target = try #require(T3SetupLink.target(link))
        #expect(target.origin.absoluteString.hasPrefix("https://host.example.com:9001"))
        #expect(target.code == "QRDEMO123456")
    }

    @Test(arguments: ["t3code://settings?pairingUrl=https%3A%2F%2Fhost.example.com%2Fpair%23token%3DQRDEMO123456",
        "redline://pair?pairingUrl=http%3A%2F%2Fhost.example.com%2Fpair%23token%3DQRDEMO123456",
        "other://pair?pairingUrl=https%3A%2F%2Fhost.example.com%2Fpair%23token%3DQRDEMO123456",
        "t3code://pair?pairingUrl=t3code%3A%2F%2Fpair%3FpairingUrl%3Dhttps%253A%252F%252Fhost.example.com%252Fpair%2523token%253DQRDEMO123456"])
    func rejectsAppLinksThatAreNotPairing(_ link: String) { #expect(T3SetupLink.target(link) == nil) }
}
