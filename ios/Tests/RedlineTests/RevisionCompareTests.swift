import CoreGraphics
import Foundation
import Testing
@testable import RedlineT3

@Suite struct RevisionCompareGesture {
    let rect = CGRect(x: 100, y: 40, width: 800, height: 600)

    @Test func comparesOnlyImagesWithTheSameShape() {
        #expect(T3CompareMath.aligned(CGSize(width: 1200, height: 900), CGSize(width: 2400, height: 1800)))
        #expect(T3CompareMath.aligned(CGSize(width: 1200, height: 900), CGSize(width: 1210, height: 900)))
        #expect(!T3CompareMath.aligned(CGSize(width: 1200, height: 900), CGSize(width: 900, height: 1200)))
        #expect(!T3CompareMath.aligned(CGSize(width: 1200, height: 900), CGSize(width: 1300, height: 900)))
        #expect(!T3CompareMath.aligned(.zero, CGSize(width: 10, height: 10)))
    }

    @Test func fitKeepsTheAspectAndCentres() {
        let fit = T3CompareMath.fit(CGSize(width: 2000, height: 1000), in: CGRect(x: 0, y: 0, width: 800, height: 800))
        #expect(fit == CGRect(x: 0, y: 200, width: 800, height: 400))
        let tall = T3CompareMath.fit(CGSize(width: 500, height: 1000), in: CGRect(x: 0, y: 0, width: 800, height: 800))
        #expect(tall == CGRect(x: 200, y: 0, width: 400, height: 800))
        #expect(T3CompareMath.fit(.zero, in: rect) == .zero)
    }

    @Test func dividerTracksTheTouchOneToOne() {
        for x in stride(from: rect.minX, through: rect.maxX, by: 37) {
            let reveal = T3CompareMath.reveal(x: x, in: rect)
            #expect(abs(T3CompareMath.dividerX(reveal: reveal, in: rect) - x) < 0.0001)
        }
    }

    @Test func dividerStaysOnTheArtwork() {
        #expect(T3CompareMath.reveal(x: -50, in: rect) == 0)
        #expect(T3CompareMath.reveal(x: 5000, in: rect) == 1)
        #expect(T3CompareMath.dividerX(reveal: 1.4, in: rect) == rect.maxX)
        #expect(T3CompareMath.reveal(x: 10, in: CGRect(x: 0, y: 0, width: 0, height: 10)) == 0)
    }

    @Test func handleStaysInsideWhileMaskReachesBothEdges() {
        for progress: CGFloat in [-0.1, 0, 0.01, 0.5, 0.99, 1, 1.1] {
            let x = T3CompareMath.handleX(reveal: progress, in: rect)
            #expect(x - 22 >= rect.minX)
            #expect(x + 22 <= rect.maxX)
        }
        #expect(T3CompareMath.handleX(reveal: 0.5, in: rect) == rect.midX)
        #expect(T3CompareMath.dividerX(reveal: 0, in: rect) == rect.minX)
        #expect(T3CompareMath.dividerX(reveal: 1, in: rect) == rect.maxX)
    }

    @Test func slowReleaseSettlesOnTheNearerSide() {
        #expect(T3CompareMath.settle(reveal: 0.62, velocity: 0, width: 800) == .original)
        #expect(T3CompareMath.settle(reveal: 0.38, velocity: 0, width: 800) == .revision)
    }

    @Test func flickCarriesPastTheMiddle() {
        #expect(T3CompareMath.settle(reveal: 0.3, velocity: 1600, width: 800) == .original)
        #expect(T3CompareMath.settle(reveal: 0.7, velocity: -1600, width: 800) == .revision)
    }

    @Test func reversalBeforeReleaseCancelsTheReveal() {
        #expect(T3CompareMath.settle(reveal: 0.55, velocity: -900, width: 800) == .revision)
        #expect(T3CompareMath.settle(reveal: 0.45, velocity: 900, width: 800) == .original)
    }

    @Test func onlyHorizontalDragsStartTheCompare() {
        #expect(T3CompareMath.horizontal(CGSize(width: 12, height: 4)))
        #expect(!T3CompareMath.horizontal(CGSize(width: 4, height: 12)))
    }

    @Test func restingSidesAndVoiceOverValue() {
        #expect(T3CompareSide.original.reveal == 1)
        #expect(T3CompareSide.revision.reveal == 0)
        #expect(T3CompareSide.original.other == .revision)
        #expect(T3CompareMath.percent(0.456) == 46)
    }
}

@Suite struct ReviewFeedbackCues {
    let sent = T3Sent(threadId: "t", messageId: "m", runId: "r", status: "running")

    @Test func cuesOnlyMeaningfulChanges() {
        #expect(T3SendFeedback.cue(from: .delivering, to: .waiting(sent)) == .delivered)
        #expect(T3SendFeedback.cue(from: .waiting(sent), to: .waiting(sent)) == nil)
        #expect(T3SendFeedback.cue(from: .uploading, to: .failed("x")) == .problem)
        #expect(T3SendFeedback.cue(from: .delivering, to: .uncertain("x")) == .problem)
        #expect(T3SendFeedback.cue(from: .idle, to: .uploading) == nil)
        #expect(T3SendFeedback.cue(from: nil, to: nil) == nil)
    }
}

@MainActor @Suite struct ConnectorContinuity {
    let route = [CGPoint(x: 10, y: 100), CGPoint(x: 40, y: 100), CGPoint(x: 40, y: 20)]
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 400)
    let owner = WaveRouteMemory.Owner(mark: UUID(), caption: "Voice", lines: ["Make it wider"])
    let start = ContinuousClock.now

    func drawn() -> WaveRouteMemory.Sample {
        .init(route: route, owner: owner, target: route[0], bounds: bounds)
    }

    func gap() -> WaveRouteMemory.Sample {
        .init(owner: owner, target: route[0], anchorMissing: true, bounds: bounds)
    }

    func primed(grace: Duration = .milliseconds(250)) -> WaveRouteMemory {
        let memory = WaveRouteMemory(grace: grace)
        #expect(memory.hold(drawn(), active: true, now: start) == route)
        return memory
    }

    @Test func holdsTheRouteThroughABriefGapWhileRecording() {
        let memory = primed()
        var sample = gap()
        sample.target = CGPoint(x: 11, y: 100)
        #expect(memory.hold(sample, active: true, now: start) == route)
        #expect(memory.hold(sample, active: true, now: start + .milliseconds(100)) == route)
        #expect(memory.hold(drawn(), active: true, now: start + .milliseconds(150)) == route)
    }

    @Test func dropsARouteThatIsRejectedWithTheAnchorPresent() {
        let memory = primed()
        var sample = gap()
        sample.anchorMissing = false
        #expect(memory.hold(sample, active: true, now: start) == nil)
        #expect(memory.hold(gap(), active: true, now: start) == nil)
    }

    @Test(arguments: [CGRect(x: 30, y: 40, width: 60, height: 30), CGRect(x: 46, y: 40, width: 60, height: 30)])
    func neverHoldsARouteAcrossAMovedWave(wave: CGRect) {
        let memory = primed()
        var sample = gap()
        sample.avoid = [wave]
        #expect(memory.hold(sample, active: true, now: start) == nil)
        #expect(memory.hold(gap(), active: true, now: start) == nil)
    }

    @Test func dropsTheRouteWhenTheLayoutChanges() {
        let memory = primed()
        var sample = gap()
        sample.layout = CGRect(x: 0, y: 0, width: 300, height: 400)
        #expect(memory.hold(sample, active: true, now: start) == nil)
    }

    @Test func dropsTheRouteOutsideTheCurrentBounds() {
        let memory = primed()
        var sample = gap()
        sample.bounds = CGRect(x: 0, y: 0, width: 400, height: 80)
        #expect(memory.hold(sample, active: true, now: start) == nil)
    }

    @Test func neverHoldsTheRouteForAnotherMarkOrPhrase() {
        for changed in [
            WaveRouteMemory.Owner(mark: UUID(), caption: owner.caption, lines: owner.lines),
            WaveRouteMemory.Owner(mark: owner.mark, caption: owner.caption, lines: ["Remove it"]),
        ] {
            let memory = primed()
            var sample = gap()
            sample.owner = changed
            #expect(memory.hold(sample, active: true, now: start) == nil)
        }
    }

    @Test func aLongGapExpires() {
        let memory = primed()
        #expect(memory.hold(gap(), active: true, now: start) == route)
        #expect(memory.hold(gap(), active: true, now: start + .milliseconds(300)) == nil)
        #expect(memory.hold(gap(), active: true, now: start + .milliseconds(301)) == nil)
    }

    @Test func expiryAsksForARedrawWithNoOtherChange() async throws {
        let memory = primed(grace: .milliseconds(20))
        #expect(memory.hold(gap(), active: true) == route)
        for _ in 0..<200 where memory.lapsed == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(memory.lapsed == 1)
        #expect(memory.hold(gap(), active: true) == nil)
    }

    @Test func dropsTheRouteWhenTheMarkMovesOrRecordingEnds() {
        let memory = primed()
        var moved = gap()
        moved.target = CGPoint(x: 60, y: 100)
        #expect(memory.hold(moved, active: true, now: start) == nil)
        _ = memory.hold(drawn(), active: true, now: start)
        #expect(memory.hold(gap(), active: false, now: start) == nil)
        #expect(memory.hold(gap(), active: true, now: start) == nil)
    }
}
