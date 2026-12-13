import Foundation
import PencilKit

enum Handwriting {
    static let maxLength = 500

    static func fill(_ plan: SendPlan, drawing: PKDrawing) async -> SendPlan {
        // Why: PKStrokeRecognizer ships only in the iOS 27 SDK (Swift 6.4); CI builds with Xcode 26.
        #if compiler(>=6.4)
        guard #available(iOS 27, *), plan.strokeIDs.count == drawing.strokes.count else { return plan }
        let recognizer = PKStrokeRecognizer(preferredLanguages: nil)
        await recognizer.updateDrawing(drawing)
        let index = Dictionary(uniqueKeysWithValues: plan.strokeIDs.enumerated().map { ($1.uuidString, $0) })
        var steps: [StepBody] = []
        for step in plan.steps {
            var body = step
            let ids = Set(step.strokeIds.compactMap { index[$0].map { drawing.strokes[$0].id } })
            if !ids.isEmpty,
               let text = await recognizer.recognizedText(strokeIDs: ids)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                body.text = String(text.prefix(maxLength))
            }
            steps.append(body)
        }
        return SendPlan(strokeIDs: plan.strokeIDs, steps: steps)
        #else
        return plan
        #endif
    }
}
