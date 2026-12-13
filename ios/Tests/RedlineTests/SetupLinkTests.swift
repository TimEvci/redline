import Foundation
import Testing
@testable import RedlineT3

@Suite struct SetupLinkTests {
    @Test func setupOpensEnvironmentsWithoutCreatingAThread() {
        #expect(T3SetupLink.environments.absoluteString == "t3code://settings/environments")
    }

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
        #expect(T3SetupLink.environments.host == "settings")
        #expect(!T3SetupLink.environments.absoluteString.contains(target.code))
    }

    @Test(arguments: ["http://host.example.com/pair#token=QRDEMO123456", "https://host.example.com/pair?token=QRDEMO123456",
        "https://host.example.com/pair#token=READ-Q8RZ3NWD5KTC", "https://host.example.com/pair#token=one",
        "https://host.example.com/pair?host=elsewhere#token=QRDEMO123456", "https://host.example.com/pair#token=QRDEMO123456&token=another",
        "https://user@example.com/pair#token=QRDEMO123456", "https://host.example.com/wrong#token=QRDEMO123456"])
    func rejectsInvalidSetup(_ link: String) { #expect(T3SetupLink.target(link) == nil) }
}
