import Testing
@testable import RedlineT3

@Suite struct ReviewCopyTitles {
    @Test func genericPreviewArtworkGetsAHumanHeader() {
        #expect(T3ReviewCopy.title(for: "Preview") == "Image review")
        #expect(T3ReviewCopy.title(for: "Preview 3") == "Image review")
    }

    @Test func realTitlesStay() {
        #expect(T3ReviewCopy.title(for: "Screenshot") == "Screenshot")
        #expect(T3ReviewCopy.title(for: "Trail map preview") == "Trail map preview")
        #expect(T3ReviewCopy.title(for: "Revision") == "Revision")
        #expect(T3ReviewCopy.title(for: T3AssetLabel.tool("hero_preview.png", index: 1)) == "Image review")
    }
}

@Suite struct ReviewCopyIdle {
    @Test func threadReviewsDropTheRepeatedThreadHint() {
        let hint = T3ReviewCopy.idleHint(note: "Mark it and talk. Then send it back to this thread.", fromThread: true)
        #expect(hint == "Talk as you mark, then send it back.")
        #expect(!hint.lowercased().contains("thread"))
    }

    @Test func otherReviewsKeepTheirNote() {
        #expect(T3ReviewCopy.idleHint(note: "Mark the image, then share a copy.", fromThread: false) == "Mark the image, then share a copy.")
        #expect(T3ReviewCopy.idleHint(note: "  ", fromThread: false) == "Circle what to change, then say why.")
    }
}

@Suite struct ReviewCopyGenericLines {
    @Test func genericLabelsDropTheMarksLines() {
        for label in ["Preview", "Preview 3"] {
            #expect(T3ReviewCopy.sendsHint(label: label) == nil)
            #expect(T3ReviewCopy.marksLine(label: label) == nil)
        }
    }

    @Test func realLabelsKeepTheMarksLines() {
        #expect(T3ReviewCopy.sendsHint(label: "Trail map preview") == "Sends your marks on Trail map preview and your words.")
        #expect(T3ReviewCopy.sendsHint(label: nil) == "Sends your marks on this image and your words.")
        #expect(T3ReviewCopy.marksLine(label: "Screenshot") == "Your marks on Screenshot")
    }

    @Test func comparisonCaptionUsesTheThreadForAGenericLabel() {
        let generic = T3ReviewCopy.compareCaption(label: "Preview", side: "Revision", project: "Sample project", thread: "Trail page")
        #expect(generic.title == "Trail page")
        #expect(generic.detail == "Sample project")
        let alone = T3ReviewCopy.compareCaption(label: "Preview 2", side: "Original", project: nil, thread: nil)
        #expect(alone.title == "Original")
        #expect(alone.detail == nil)
    }

    @Test func comparisonCaptionKeepsARealName() {
        let caption = T3ReviewCopy.compareCaption(label: "Screenshot", side: "Revision", project: "Sample project", thread: "Trail page")
        #expect(caption.title == "Screenshot")
        #expect(caption.detail == "Sample project \u{203A} Trail page")
    }
}
