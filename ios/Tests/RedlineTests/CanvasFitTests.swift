import CoreGraphics
import Testing
@testable import RedlineT3

@Suite struct CanvasFitScale {
    let content = CGSize(width: 1100, height: 1675.134409)

    func scale(_ bounds: CGSize, document: Bool = false) -> CGFloat? {
        CanvasFit.scale(bounds: bounds, top: 6, left: 20, bottom: 12, right: 16, content: content, document: document)
    }

    @Test func waitsWhenTheFirstLayoutIsNarrowerThanTheGutters() {
        #expect(scale(CGSize(width: 8.059593, height: 112.748826)) == nil)
        #expect(scale(CGSize(width: 36, height: 729)) == nil)
        #expect(scale(CGSize(width: 744, height: 18)) == nil)
        #expect(scale(CGSize(width: 8, height: 900), document: true) == nil)
    }

    @Test func fitsTheSignedMiniCanvas() throws {
        let fit = try #require(scale(CGSize(width: 744, height: 729)))
        #expect(abs(fit - 711.0 / 1675.134409) < 0.0001)
        #expect(abs(fit * content.width - 467) < 1)
    }

    @Test func documentsFitToWidth() throws {
        let fit = try #require(scale(CGSize(width: 744, height: 729), document: true))
        #expect(abs(fit - 708.0 / 1100) < 0.0001)
    }

    @Test func skipsEmptyContent() {
        #expect(CanvasFit.scale(bounds: CGSize(width: 744, height: 729), top: 0, left: 0, bottom: 0, right: 0, content: .zero, document: false) == nil)
    }
}
