import Foundation

enum T3ReviewCopy {
    static let threadOrigin = "From this thread"
    static let fallbackHint = "Circle what to change, then say why."

    static func isGeneric(_ label: String) -> Bool {
        label.range(of: #"^Preview( \d+)?$"#, options: .regularExpression) != nil
    }

    static func title(for label: String) -> String {
        isGeneric(label) ? "Image review" : label
    }

    static func sendsHint(label: String?) -> String? {
        guard let label else { return "Sends your marks on this image and your words." }
        return isGeneric(label) ? nil : "Sends your marks on \(label) and your words."
    }

    static func marksLine(label: String) -> String? {
        isGeneric(label) ? nil : "Your marks on \(label)"
    }

    static func compareCaption(label: String, side: String, project: String?, thread: String?) -> (title: String, detail: String?) {
        if isGeneric(label) { return thread.map { ($0, project) } ?? (side, project) }
        let destination = [project, thread].compactMap { $0 }.joined(separator: " \u{203A} ")
        return (label, destination.isEmpty ? nil : destination)
    }

    static func idleHint(note: String, fromThread: Bool) -> String {
        if fromThread { return "Talk as you mark, then send it back." }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallbackHint : trimmed
    }
}
