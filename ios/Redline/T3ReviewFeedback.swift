enum T3SendFeedback {
    enum Cue: Equatable { case delivered, problem }

    static func cue(from old: T3SendPhase?, to new: T3SendPhase?) -> Cue? {
        guard let new, old != new else { return nil }
        switch new {
        case .waiting:
            if case .waiting? = old { return nil }
            return .delivered
        case .failed, .uncertain:
            return .problem
        default:
            return nil
        }
    }
}
