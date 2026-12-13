import Testing
@testable import RedlineT3

@Suite struct MarkdownInlineStyles {
    @Test func strongEmphasisAndCodeKeepTheirStyle() {
        let runs = T3MarkdownInline.styles("**Moved** the map, *kept* `Overview` and ***both***")
        #expect(runs.map(\.style) == [.strong, .plain, .emphasis, .plain, .code, .plain, .strongEmphasis])
        #expect(runs.first?.text == "Moved")
    }

    @Test func plainTextStaysOneRun() {
        #expect(T3MarkdownInline.styles("Just words").map(\.style) == [.plain])
    }

    @Test func strongStepsUpFromTheBaseWeight() {
        #expect(T3MarkdownInline.strongWeight(base: .medium) == .bold)
        #expect(T3MarkdownInline.strongWeight(base: .bold) == .heavy)
    }
}
