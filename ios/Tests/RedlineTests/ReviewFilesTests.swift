import Foundation
import Testing
@testable import RedlineT3

@Suite struct ReviewFilesTests {
    let files = ReviewFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let id = UUID()

    func entry(_ state: SavedReview.Status, _ words: String) -> SavedReview {
        SavedReview(id: id, title: "Map", modified: Date(timeIntervalSince1970: 123), destination: "Guide",
                    environment: "host", thread: "test", source: .init(threadId: "test", itemId: "sample", label: "Page", round: 2),
                    nonce: "once", status: state, words: [words], ink: Data([1, 2]), record: Data([3, 4]))
    }

    @Test func correctionsSurviveReopenAndKeepTheOriginal() throws {
        defer { try? files.remove(id) }
        try files.save(entry(.draft, "Map")) { Data([42]) }
        let corrected = entry(.draft, "Move map")
        try files.save(corrected) { throw CocoaError(.fileWriteUnknown) }
        let fresh = ReviewFiles(root: files.root)
        #expect(try fresh.list() == [corrected])
        #expect(try fresh.image(id) == Data([42]))
    }

    @Test func sendingReplacesDraftWithoutDuplicatingIt() throws {
        defer { try? files.remove(id) }
        for status in [SavedReview.Status.draft, .checking, .sent] {
            let e = entry(status, "Move")
            try files.save(e) { Data([1]) }
            #expect(try files.list() == [e])
        }
        try files.remove(id)
        #expect(try files.list().isEmpty)
        #expect(throws: (any Error).self) { try files.image(id) }
    }

    @Test func failedImageWriteCannotPublishBrokenDraft() throws {
        #expect(throws: (any Error).self) { try files.save(entry(.draft, "Edit")) { throw CocoaError(.fileWriteUnknown) } }
        #expect(try files.list().isEmpty)
    }
}

@Test @MainActor func reopenedUnconfirmedDeliveryRequiresCheckBeforeSend() {
    let delivery = T3Delivery(nonce: "existing")
    delivery.restorePending(threadId: "one")
    #expect(delivery.bound)
    #expect(!delivery.canSend)
    #expect(!delivery.beginPreparation(threadId: "one"))
    delivery.restorePending(threadId: "two")
    #expect(delivery.threadId == "one")
    #expect(delivery.nonce == "existing")
}
