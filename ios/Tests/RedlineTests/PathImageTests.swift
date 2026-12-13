import Foundation
import Testing
@testable import RedlineT3

@Suite struct PathImages {
    private let thread = "thread-1"

    private func message(_ text: String, type: String = "assistant_message", at position: Int = 1) -> T3Json {
        .object(["position": .number(Double(position)), "item": .object([
            "type": .string(type), "id": .string("item-\(position)"), "runId": .string("run-1"), "text": .string(text),
        ])])
    }

    private func extract(_ rows: [T3Json]) throws -> T3ThreadContent {
        try T3ThreadContent.extract(.object(["threadId": .string(thread), "items": .array(rows)]), threadId: thread)
    }

    @Test func findsOnlyImagesThatPointToFilesOnTheHost() {
        let text = """
        ![shot](/srv/app/app/shot.png) ![spaced](</srv/app/My Shots/after.JPG>) ![web](https://x.dev/a.png)
        ![pasted](t3-context://v1/image/abc) ![up](../secret.png) ![home](~/a.png) ![doc](/srv/app/notes.md) ![rel](design/b.webp)
        """
        #expect(T3LinkedFiles.imagePaths(in: text) == ["/srv/app/My Shots/after.JPG", "/srv/app/app/shot.png", "design/b.webp"])
    }

    @Test func anAgentImageByPathBecomesAThreadImage() throws {
        let content = try extract([message("Here it is.\n\n![](/srv/app/app/after.png)")])
        let item = try #require(content.items.first)
        #expect(content.items.count == 1)
        #expect(item.kind == .image)
        #expect(item.fromAgent)
        #expect(item.source == .hostFile(threadId: thread, path: "/srv/app/app/after.png"))
        #expect(item.label == "After")
    }

    @Test func theSamePathInTwoMessagesStaysTwoImages() throws {
        let content = try extract([message("![](/a/shot.png)", at: 1), message("![](/a/shot.png) ![](/a/shot.png)", at: 4)])
        #expect(content.items.map(\.position) == [1, 4])
    }

    @Test func aMessageWithOnlyAPathImageSurvivesTheLongThreadWindow() throws {
        let row = message("![](/a/shot.png)")
        let slim = try #require(T3ThreadContent.slim(row))
        #expect(slim["item"]?["text"]?.string == "![](/a/shot.png)")
        #expect(T3ThreadContent.slim(message("no images here")) == nil)
    }
}
