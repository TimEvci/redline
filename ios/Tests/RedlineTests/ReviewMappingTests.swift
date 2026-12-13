import Foundation
import Testing
@testable import RedlineT3

@Suite struct CaptureParsing {
    @Test func parsesEveryFencedCaptureAndSkipsInvalidOnes() {
        let duplicate = Fixture.capture("9", [Fixture.element("a", "A", y: 0), Fixture.element("a", "B", y: 10)])
        let empty = Fixture.capture("9", width: 0, [])
        let text = "Here.\n\n\(Fixture.fenced(Fixture.v12))\n\(Fixture.fenced(duplicate))\n\(Fixture.fenced(empty))\n```redline-capture\nnot json\n```"
        #expect(T3Capture.parse(text) == [Fixture.v12])
    }

    @Test func latestTakesTheNewestCaptureAndCanFilterById() {
        let other = Fixture.capture("1", id: "trail-2", [])
        let texts = ["First.\n\n\(Fixture.fenced(Fixture.v12))", "Then.\n\n\(Fixture.fenced(Fixture.v13Moved))\n\(Fixture.fenced(other))"]
        #expect(T3Capture.latest(in: texts) == other)
        #expect(T3Capture.latest(in: texts, captureId: "trail") == Fixture.v13Moved)
        #expect(T3Capture.latest(in: ["No capture here."]) == nil)
    }
}

@Suite struct Mapping {
    @Test func theSameCaptureIsMapped() {
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: Fixture.v12) == .mapped(Fixture.v12))
    }

    @Test func aStaleMappingKeepsTheUnchangedTargetAndAsksToReplaceTheSplitOne() {
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: Fixture.v13Split)
            == .stale(kept: ["m1"], replace: ["m2"], latest: Fixture.v13Split))
    }

    @Test func aTargetWhoseTextOrSelectorChangedMustBeReplaced() {
        let renamed = Fixture.capture("13", [Fixture.element("notes", "Trail notes, updated", y: 20), Fixture.element("map", "Trail map", y: 160)])
        let moved = T3CaptureElement(id: "map", selector: "#map", role: "region", text: "Trail map", x: 40, y: 160, w: 520, h: 120)
        let reselected = Fixture.capture("13", [Fixture.element("notes", "Trail notes", y: 20), moved])
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: renamed) == .stale(kept: ["m1"], replace: ["m2"], latest: renamed))
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: reselected) == .stale(kept: ["m2"], replace: ["m1"], latest: reselected))
    }

    @Test func aNewerCaptureUnderAnotherIdMakesEveryTargetStale() {
        let replaced = Fixture.capture("13", id: "trail-2", Fixture.v13Moved.elements)
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: replaced) == .stale(kept: [], replace: ["m1", "m2"], latest: replaced))
    }

    @Test func theSameRevisionWithANewScaleOrSizeIsStaleForEveryTarget() {
        let rescaled = Fixture.capture("12", scale: 2, Fixture.v12.elements)
        let resized = Fixture.capture("12", width: 601, Fixture.v12.elements)
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: rescaled) == .stale(kept: [], replace: ["m1", "m2"], latest: rescaled))
        #expect(T3Mapping.check(Fixture.mapped("n"), latest: resized) == .stale(kept: [], replace: ["m1", "m2"], latest: resized))
    }

    @Test func imageOnlyReasons() {
        let bigger = Fixture.capture("12", width: 1200, height: 800, scale: 2, Fixture.v12.elements)
        let foreign = T3Target(markId: "m9", elementId: "map", captureId: "other", revision: "12", label: "Trail map")
        let cases: [(T3ReviewDraft, T3Capture?, String)] = [
            (Fixture.draft("n"), Fixture.v12, "No element map came with this image."),
            (Fixture.draft("n", capture: bigger, targets: [Fixture.mapTarget]), bigger, "The element map does not match the image size."),
            (Fixture.draft("n", capture: Fixture.v12), Fixture.v12, "No mark matched an element."),
            (Fixture.draft("n", capture: Fixture.v12, targets: [foreign]), Fixture.v12, "A target belongs to another capture."),
            (Fixture.mapped("n"), nil, "The agent no longer lists this capture."),
        ]
        for (draft, latest, reason) in cases {
            #expect(T3Mapping.check(draft, latest: latest) == .imageOnly(reason: reason))
        }
    }

    @Test func aMappedDraftWantsMappingUntilTheReviewerChoosesImageOnly() {
        let draft = Fixture.mapped("n")
        #expect(draft.wantsMapping)
        let chosen = draft.imageOnly()
        #expect(!chosen.wantsMapping)
        #expect(chosen.nonce == draft.nonce && chosen.image == draft.image && chosen.transcript == draft.transcript)
        #expect(!Fixture.draft("n").wantsMapping)
    }
}

@Suite struct Message {
    @Test func aMappedMessageNamesEachTargetAndTheMove() throws {
        let message = try #require(T3ReviewMessage.compose(Fixture.mapped("nonce-mapped"), mapping: .mapped(Fixture.v12)))
        #expect(message.hasPrefix("Redline review nonce-mapped\n"))
        #expect(message.contains("- Move this above that."))
        #expect(message.contains("Element map: capture trail, revision 12, 600x400 at scale 1.0."))
        #expect(message.contains(#"- mark m1: "Trail map" id=map selector=[data-section="map"]"#))
        #expect(message.contains(#"- mark m2: "Trail notes" id=notes selector=[data-section="notes"]"#))
        #expect(message.contains(#"Request: Move "Trail map" above "Trail notes"."#))
    }

    @Test func anImageOnlyMessageMakesNoSelectorOrMoveClaim() throws {
        let draft = Fixture.mapped("nonce-image")
        let message = try #require(T3ReviewMessage.compose(draft, mapping: .imageOnly(reason: "No element map came with this image.")))
        #expect(message.contains("Image only. No element map came with this image. Read the marks from the image. No element was verified."))
        #expect(!message.contains("selector="))
        #expect(!message.contains("Request: Move"))
    }

    @Test func aStaleMappingComposesNoMessage() {
        #expect(T3ReviewMessage.compose(Fixture.mapped("n"), mapping: .stale(kept: [], replace: ["m1"], latest: Fixture.v13Moved)) == nil)
    }
}
