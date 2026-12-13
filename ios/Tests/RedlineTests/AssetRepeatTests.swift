import Testing
@testable import RedlineT3

@Suite struct AssetRepeatMarks {
    func tool(_ id: String, _ position: Int) -> T3ContentItem {
        T3ContentItem(id: id, kind: .image, title: "Preview", fromAgent: true, position: position,
                      source: .toolImage(threadId: "t", itemId: id, index: 0))
    }

    @Test func repeatedLabelsCountFromTheOldestAndMarkTheNewest() {
        let items = [tool("a", 1), tool("b", 5), tool("c", 9)]
        let marks = T3AssetRepeat.marks(items)
        #expect(marks["a"]?.text == "1 of 3")
        #expect(marks["b"]?.text == "2 of 3")
        #expect(marks["c"]?.text == "3 of 3, newest")
    }

    @Test func uniqueLabelsAndNotesStayPlain() {
        let note = T3ContentItem(id: "n", kind: .markdown, title: "Preview", fromAgent: true, position: 3, source: .inline("x"))
        let other = T3ContentItem(id: "o", kind: .image, title: "Screenshot", fromAgent: true, position: 4,
                                  source: .toolImage(threadId: "t", itemId: "o", index: 0))
        let marks = T3AssetRepeat.marks([tool("a", 1), note, other])
        #expect(marks.isEmpty)
    }
}

@Suite struct AssetRepeatPartial {
    @Test func aPartialThreadShowsNoTotalThatLoadOlderWouldChange() {
        let items = (1...3).map {
            T3ContentItem(id: "\($0)", kind: .image, title: "Preview", fromAgent: true, position: $0,
                          source: .toolImage(threadId: "t", itemId: "\($0)", index: 0))
        }
        let marks = T3AssetRepeat.marks(items, partial: true)
        #expect(marks["1"]?.text == "earlier")
        #expect(marks["3"]?.text == "newest")
    }
}
