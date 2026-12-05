import AVFoundation
import Foundation
import os
import QuartzCore

final class LevelMeter: @unchecked Sendable {
    private struct State {
        var queue: [(playAt: TimeInterval, value: Double)] = []
        var current = 0.0
        var lastPlayAt: TimeInterval = 0
        var ceiling = -25.0
        var ceilingAt: TimeInterval = 0
        var simulating = false
        var minDb = Double.infinity
        var maxDb = -Double.infinity
    }

    private static let floorDb = -55.0
    private static let baseCeiling = -25.0
    private static let window = 1024

    private let state = OSAllocatedUnfairLock(initialState: State())

    func push(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let frames = Int(buffer.frameLength)
        let duration = Double(Self.window) / buffer.format.sampleRate
        let now = CACurrentMediaTime()
        var levels: [Double] = []
        var start = 0
        while start < frames {
            let end = min(frames, start + Self.window)
            var sum: Float = 0
            for i in start..<end { sum += channel[i] * channel[i] }
            let rms = Double((sum / Float(end - start)).squareRoot())
            levels.append(20 * log10(max(rms, 1e-7)))
            start = end
        }
        let windows = levels
        state.withLock { state in
            for db in windows {
                state.minDb = min(state.minDb, db)
                state.maxDb = max(state.maxDb, db)
                let elapsed = max(0, now - state.ceilingAt)
                state.ceiling = max(Self.baseCeiling, state.ceiling - 2 * elapsed)
                state.ceilingAt = now
                if db > state.ceiling { state.ceiling = db }
                var value = min(1, max(0, (db - Self.floorDb) / (state.ceiling - Self.floorDb)))
                if value < 0.06 { value = 0 }
                let playAt = max(state.lastPlayAt, now) + duration
                state.lastPlayAt = playAt
                state.queue.append((playAt, value))
            }
        }
    }

    func raw(at time: TimeInterval) -> Double {
        state.withLock { state in
            if state.simulating { return Self.simulated(at: time) }
            var drop = 0
            for entry in state.queue {
                guard entry.playAt <= time else { break }
                state.current = entry.value
                drop += 1
            }
            if drop > 0 { state.queue.removeFirst(drop) }
            if state.queue.isEmpty, time - state.lastPlayAt > 0.2 { state.current = 0 }
            return state.current
        }
    }

    func reset() {
        let range = state.withLock { state -> (Double, Double)? in
            let range = state.minDb.isFinite ? (state.minDb, state.maxDb) : nil
            state = State()
            return range
        }
        #if DEBUG
        if let range {
            Logger(subsystem: "dev.tevci.redline", category: "voice")
                .debug("level db min \(range.0, format: .fixed(precision: 1)) max \(range.1, format: .fixed(precision: 1))")
        }
        #endif
    }

    #if DEBUG
    func simulate(_ on: Bool) {
        state.withLock { $0.simulating = on }
    }
    #endif

    private static func simulated(at t: TimeInterval) -> Double {
        if sin(2 * .pi * 0.25 * t) < -0.3 { return 0 }
        let v = 0.55 + 0.35 * sin(2 * .pi * 1.3 * t) + 0.25 * sin(2 * .pi * 3.7 * t + 1)
        return min(1, max(0, v))
    }
}
