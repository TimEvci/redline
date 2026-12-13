#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing
@testable import RedlineT3

@MainActor @Observable private final class Screen {
    enum Phrase { case lines, move, none }
    var phrase = Phrase.lines
    var side = true
    var owner = WaveRouteMemory.Owner(mark: UUID(), caption: "Voice", lines: ["Make it wider"])
    var linked: Int? = 0
    var transcript = "Make"
    var anchors: [WaveAnchor] = []
}

private struct Underline: View {
    let owner: WaveRouteMemory.Owner

    var body: some View {
        Rectangle().frame(height: 3).waveAnchor(owner)
    }
}

@MainActor @Observable private final class Gate {
    var open = false
    @ObservationIgnored var seen: CGRect?
}

private struct LateReader: View {
    let gate: Gate
    let owner: WaveRouteMemory.Owner
    @State private var memory = WaveRouteMemory()

    var body: some View {
        GeometryReader { _ in
            Underline(owner: owner).frame(width: 100)
            probe()
        }
        .coordinateSpace(.named(WaveSpace.name))
        .onWaveAnchors { [memory] in memory.anchors = $0 }
    }

    private func probe() -> some View {
        if gate.open { gate.seen = memory.anchors.rect(for: owner) }
        return Color.clear
    }
}

private struct Harness: View {
    let screen: Screen

    var body: some View {
        Group {
            if screen.side {
                HStack { Spacer().frame(width: 200); inspector }
            } else {
                VStack { Spacer().frame(height: 200); inspector }
            }
        }
        .frame(width: 400, height: 400, alignment: .topLeading)
        .coordinateSpace(.named(WaveSpace.name))
        .onWaveAnchors { [screen] in screen.anchors = $0 }
    }

    @ViewBuilder
    private var inspector: some View {
        switch screen.phrase {
        case .lines:
            Button {} label: {
                Text(screen.transcript).frame(width: 100, alignment: .leading)
                    .background(alignment: .bottomLeading) { Underline(owner: screen.owner) }
            }
            .buttonStyle(.plain)
        case .move:
            VStack(spacing: 40) {
                ForEach(0..<2, id: \.self) { index in
                    Color.clear.frame(width: 100, height: 20)
                        .background(alignment: .bottomLeading) {
                            if screen.linked == index { Underline(owner: screen.owner) }
                        }
                }
            }
        case .none:
            Text("No underline")
        }
    }
}

@MainActor @Suite(.serialized) struct ConnectorAnchor {
    private func host(_ screen: Screen) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(screen: screen))
        settle(window)
        return window
    }

    private func settle(_ window: NSWindow) {
        for _ in 0..<5 {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
    }

    private func anotherOwner() -> WaveRouteMemory.Owner {
        .init(mark: UUID(), caption: "Voice", lines: ["Make it wider"])
    }

    @Test func clearsWhenTheUnderlineLeavesAndReturnsWithIt() {
        let screen = Screen()
        let window = host(screen)
        defer { window.close() }
        #expect(screen.anchors.rect(for: screen.owner) != nil)
        screen.phrase = .none
        settle(window)
        #expect(screen.anchors.isEmpty)
        screen.phrase = .lines
        settle(window)
        #expect(screen.anchors.count == 1)
    }

    @Test func anotherMarkInTheSameFrameTakesOverTheAnchor() {
        let screen = Screen()
        let window = host(screen)
        defer { window.close() }
        let old = screen.owner
        let frame = screen.anchors.rect(for: old)
        screen.owner = anotherOwner()
        settle(window)
        #expect(screen.anchors.rect(for: old) == nil)
        #expect(screen.anchors.rect(for: screen.owner) == frame)
    }

    @Test func liveWordsKeepTheSameAnchorOwner() {
        let screen = Screen()
        let window = host(screen)
        defer { window.close() }
        screen.transcript = "Make it much wider"
        settle(window)
        #expect(screen.anchors.count == 1)
        #expect(screen.anchors.rect(for: screen.owner) != nil)
    }

    @Test func moveUnderlineFollowsTheLinkedNameAndClearsForAThirdMark() {
        let screen = Screen()
        screen.phrase = .move
        let window = host(screen)
        defer { window.close() }
        let source = screen.anchors.rect(for: screen.owner)
        screen.linked = 1
        screen.owner = anotherOwner()
        settle(window)
        let destination = screen.anchors.rect(for: screen.owner)
        #expect(screen.anchors.count == 1)
        #expect(source != nil && destination != nil && source != destination)
        screen.linked = nil
        screen.owner = anotherOwner()
        settle(window)
        #expect(screen.anchors.isEmpty)
    }

    @Test func aPassThatFirstReadsAnchorsLateSeesThem() {
        let gate = Gate()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LateReader(gate: gate, owner: Screen().owner))
        defer { window.close() }
        settle(window)
        gate.open = true
        settle(window)
        #expect(gate.seen != nil)
    }

    @Test func aLayoutChangeLeavesOnlyTheNewAnchor() {
        let screen = Screen()
        let window = host(screen)
        defer { window.close() }
        let side = screen.anchors.rect(for: screen.owner)
        screen.side = false
        settle(window)
        #expect(screen.anchors.count == 1)
        #expect(screen.anchors.rect(for: screen.owner) != side)
    }
}
#endif
