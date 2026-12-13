import UIKit

enum PencilRouting {
    enum Action {
        case voice
        case system
        case ignore
    }

    static func action(setting: PencilTapAction, voiceAvailable: Bool, toolsVisible: Bool) -> Action {
        if setting == .record && voiceAvailable { return .voice }
        return toolsVisible ? .ignore : .system
    }

    @MainActor
    static func foreignInteractions(in root: UIView, ours: UIPencilInteraction?) -> [UIPencilInteraction] {
        var found: [UIPencilInteraction] = []
        var queue = [root]
        while let view = queue.popLast() {
            found += view.interactions.compactMap { $0 as? UIPencilInteraction }.filter { $0 !== ours }
            queue += view.subviews
        }
        return found
    }

    @MainActor
    static func foreignInteractions(ours: UIPencilInteraction?) -> [UIPencilInteraction] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .flatMap { foreignInteractions(in: $0, ours: ours) }
    }

    #if DEBUG
    @MainActor
    static func verify() {
        for setting in [PencilTapAction.record, .system] {
            for available in [true, false] {
                for visible in [true, false] {
                    let expected: Action = setting == .record && available ? .voice : visible ? .ignore : .system
                    assert(action(setting: setting, voiceAvailable: available, toolsVisible: visible) == expected, "Routing \(setting) \(available) \(visible)")
                }
            }
        }
        assert(action(setting: .record, voiceAvailable: true, toolsVisible: true) == .voice, "Voice owns the tap with the palette open")

        let root = UIView()
        let child = UIView()
        let leaf = UIView()
        root.addSubview(child)
        child.addSubview(leaf)
        let ours = UIPencilInteraction()
        let foreign = UIPencilInteraction()
        root.addInteraction(ours)
        leaf.addInteraction(foreign)
        let found = foreignInteractions(in: root, ours: ours)
        assert(found.count == 1 && found[0] === foreign, "Finder returns only the foreign interaction")
    }
    #endif
}
