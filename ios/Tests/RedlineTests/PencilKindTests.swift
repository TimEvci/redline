import CoreGraphics
import Testing
@testable import RedlineT3

@Suite struct PencilKindDetection {
    @Test func staysUnknownUntilEnoughFlatSamples() {
        var probe = PencilProbe()
        for _ in 1..<PencilProbe.samplesBeforeOther { #expect(probe.observe(roll: 0) == .unknown) }
        #expect(probe.observe(roll: 0) == .other)
    }

    @Test func anyRollMeansPencilPro() {
        var probe = PencilProbe()
        _ = probe.observe(roll: 0)
        #expect(probe.observe(roll: 0.12) == .pro)
        #expect(probe.observe(roll: 0) == .pro)
    }

    @Test func rollAfterAnEarlyGuessUpgradesToPro() {
        var probe = PencilProbe(kind: .other)
        #expect(probe.observe(roll: -0.4) == .pro)
    }

    @Test func squeezeMeansPencilPro() {
        var probe = PencilProbe(kind: .other)
        #expect(probe.squeezed() == .pro)
    }
}
