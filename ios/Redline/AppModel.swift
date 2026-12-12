import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    private static let onboardingKey = "completedOnboarding"
    private static let retiredKeys = ["serverURL", "filterProject", "filterAgent", "openedItemIDs", "pushCardDismissed"]

    let t3 = T3Connection()
    private(set) var toast: Toast?
    private(set) var onboarding: Bool

    @ObservationIgnored private var toastTask: Task<Void, Never>?

    #if DEBUG
    let debugAutoSend = UserDefaults.standard.bool(forKey: "RedlineDebugAutoSend")
    let debugDrawOnly = UserDefaults.standard.bool(forKey: "RedlineDebugDrawOnly")
    let debugAutoSendDelay = UserDefaults.standard.double(forKey: "RedlineDebugAutoSendDelay")
    let debugSettings = UserDefaults.standard.bool(forKey: "RedlineDebugSettings")
    let debugSample = UserDefaults.standard.bool(forKey: "RedlineDebugSample")
    let debugWaves = UserDefaults.standard.bool(forKey: "RedlineDebugWaves")
    let debugPencilTap = UserDefaults.standard.bool(forKey: "RedlineDebugPencilTap")
    let debugPencilSqueeze = UserDefaults.standard.bool(forKey: "RedlineDebugPencilSqueeze")
    let debugHighlight = UserDefaults.standard.integer(forKey: "RedlineDebugHighlight")
    let debugVoice = UserDefaults.standard.string(forKey: "RedlineDebugVoice")
    let debugVoiceOnly = UserDefaults.standard.bool(forKey: "RedlineDebugVoiceOnly")
    let debugTools = UserDefaults.standard.bool(forKey: "RedlineDebugTools")
    let debugScrollBottom = UserDefaults.standard.bool(forKey: "RedlineDebugScrollBottom")
    let debugStrokes = UserDefaults.standard.integer(forKey: "RedlineDebugStrokes")
    let debugScrollMode = UserDefaults.standard.bool(forKey: "RedlineDebugScrollMode")
    #endif

    init() {
        let defaults = UserDefaults.standard
        if let paired = defaults.string(forKey: "serverURL"), !paired.isEmpty {
            defaults.set(true, forKey: Self.onboardingKey)
        }
        for key in Self.retiredKeys { defaults.removeObject(forKey: key) }
        UserDefaults(suiteName: "group.dev.tevci.redline")?.removeObject(forKey: "serverURL")
        onboarding = !defaults.bool(forKey: Self.onboardingKey)
        #if DEBUG
        if defaults.bool(forKey: "RedlineDebugSample") { onboarding = true }
        #endif
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
        onboarding = false
    }

    func show(
        _ message: String,
        actionTitle: String? = nil,
        duration: Duration = .seconds(2.5),
        action: (@MainActor () -> Void)? = nil
    ) {
        toastTask?.cancel()
        toast = Toast(message: message, actionTitle: actionTitle, action: action)
        AccessibilityNotification.Announcement(message).post()
        toastTask = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }
}
