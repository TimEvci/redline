import AVFoundation
import Foundation
import Observation
import os
import Speech
import UIKit

struct SpokenSegment: Hashable, Sendable {
    let text: String
    let start: Date
    let end: Date

    var wire: SpeechSegment {
        SpeechSegment(text: text, start: IsoDate.string(start), end: IsoDate.string(end))
    }
}

enum VoicePhase: Equatable {
    case unavailable
    case idle
    case preparing
    case listening
}

enum VoiceAlert: Identifiable {
    case permission
    case failure(String)

    var id: String {
        switch self {
        case .permission: "permission"
        case .failure(let message): "failure-\(message)"
        }
    }

    var title: String {
        switch self {
        case .permission: "Microphone is off"
        case .failure: "Voice notes did not start"
        }
    }

    var message: String {
        switch self {
        case .permission: "Turn on the microphone for Redline in Settings. Audio stays on this device."
        case .failure(let message): message
        }
    }
}

@MainActor
protocol VoiceSession: AnyObject {
    func stop(grace: Duration) async
    func cancel()
    func detach()
}

@MainActor
@Observable
final class VoiceNotes {
    private(set) var phase: VoicePhase
    private(set) var spoken: [SpokenSegment] = []
    private(set) var settledText = ""
    private(set) var volatileText = ""
    private(set) var level: Double = 0
    var alert: VoiceAlert?

    @ObservationIgnored private var session: (any VoiceSession)?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<Void, Never>?

    init() {
        phase = Self.isSupported ? .idle : .unavailable
    }

    static var isSupported: Bool {
        if #available(iOS 26, *) { return SpeechTranscriber.isAvailable }
        return false
    }

    static func prepareLanguage() async {
        if #available(iOS 26, *) { await SpeechSession.installAssetsIfNeeded() }
    }

    var speech: [SpeechSegment]? {
        let wire = spoken.sorted { $0.start < $1.start }.map(\.wire)
        return wire.isEmpty ? nil : wire
    }

    var transcriptTail: (settled: String, volatile: String) {
        let limit = 60
        let volatile = String(volatileText.suffix(limit))
        let room = limit - volatile.count
        let joiner = settledText.isEmpty || volatile.isEmpty ? "" : " "
        let settled = room > 0 ? String(settledText.suffix(max(0, room - joiner.count))) : ""
        return (settled.isEmpty ? settled : settled + joiner, volatile)
    }

    func toggle() {
        switch phase {
        case .idle:
            guard stopTask == nil else { return }
            startTask = Task { await start() }
        case .preparing:
            startTask?.cancel()
            startTask = nil
            phase = .idle
        case .listening:
            Task { await stop() }
        case .unavailable:
            break
        }
    }

    func stop(haptic: Bool = true) async {
        if phase == .preparing {
            startTask?.cancel()
            startTask = nil
            phase = .idle
        }
        if let stopTask {
            await stopTask.value
            return
        }
        guard let session else { return }
        self.session = nil
        phase = .idle
        let task = Task { await session.stop(grace: .milliseconds(1500)) }
        stopTask = task
        await task.value
        session.detach()
        stopTask = nil
        level = 0
        volatileText = ""
        if haptic { Haptics.light() }
    }

    func discard() {
        startTask?.cancel()
        startTask = nil
        stopTask?.cancel()
        stopTask = nil
        session?.detach()
        session?.cancel()
        session = nil
        if phase != .unavailable { phase = .idle }
        spoken = []
        settledText = ""
        volatileText = ""
        level = 0
    }

    #if DEBUG
    func inject(_ segments: [SpokenSegment]) {
        spoken.append(contentsOf: segments)
    }

    func debugShow(_ phase: VoicePhase, settled: String = "", volatile: String = "", level: Double = 0) {
        self.phase = phase
        settledText = settled
        volatileText = volatile
        self.level = level
    }
    #endif

    private func start() async {
        guard #available(iOS 26, *) else { return }
        phase = .preparing
        guard await Self.requestMicrophone() else {
            if !Task.isCancelled { phase = .idle; alert = .permission }
            return
        }
        guard !Task.isCancelled else { return }
        var prepared: SpeechSession?
        do {
            let created = try await SpeechSession.prepare()
            prepared = created
            guard !Task.isCancelled else { created.cancel(); return }
            created.onVolatile = { [weak self] text in self?.volatileText = text }
            created.onFinal = { [weak self] segment in self?.settle(segment) }
            created.onLevel = { [weak self] value in self?.level = value }
            created.onInterrupted = { [weak self] in Task { await self?.stop() } }
            try await created.begin()
            guard !Task.isCancelled else { created.detach(); created.cancel(); return }
            session = created
            phase = .listening
            Haptics.light()
        } catch is CancellationError {
            prepared?.cancel()
        } catch let error as VoiceError {
            prepared?.cancel()
            guard !Task.isCancelled else { return }
            phase = error == .unsupportedLocale ? .unavailable : .idle
            alert = .failure(error.message)
        } catch {
            prepared?.cancel()
            guard !Task.isCancelled else { return }
            phase = .idle
            alert = .failure(Plain.message(error))
        }
    }

    private func settle(_ segment: SpokenSegment) {
        spoken.append(segment)
        settledText = settledText.isEmpty ? segment.text : settledText + " " + segment.text
        volatileText = ""
    }

    static func requestMicrophone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .denied: false
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        @unknown default: false
        }
    }
}

enum VoiceError: Error, Equatable {
    case unsupportedLocale
    case noAudioFormat

    var message: String {
        switch self {
        case .unsupportedLocale: "This device cannot turn speech into text for your language."
        case .noAudioFormat: "The microphone format is not supported."
        }
    }
}

@available(iOS 26, *)
@MainActor
final class SpeechSession: VoiceSession {
    var onVolatile: ((String) -> Void)?
    var onFinal: ((SpokenSegment) -> Void)?
    var onLevel: ((Double) -> Void)?
    var onInterrupted: (() -> Void)?

    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let locale: Locale
    private let engine = AVAudioEngine()
    private var pipe: AudioPipe?
    private var resultsTask: Task<Void, Never>?
    private var watchers: [Task<Void, Never>] = []
    private var reservedLocale: Locale?
    private var running = false

    private init(transcriber: SpeechTranscriber, locale: Locale) {
        self.transcriber = transcriber
        self.locale = locale
        analyzer = SpeechAnalyzer(modules: [transcriber])
    }

    static func prepare() async throws -> SpeechSession {
        guard let locale = await resolveLocale() else { throw VoiceError.unsupportedLocale }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: [.audioTimeRange]
        )
        let session = SpeechSession(transcriber: transcriber, locale: locale)
        do {
            if try await AssetInventory.reserve(locale: locale) { session.reservedLocale = locale }
        } catch {
            session.reservedLocale = nil
        }
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .unsupported:
            session.cancel()
            throw VoiceError.unsupportedLocale
        case .installed:
            break
        default:
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
        }
        return session
    }

    static func installAssetsIfNeeded() async {
        guard let locale = await resolveLocale() else { return }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: []
        )
        guard await AssetInventory.status(forModules: [transcriber]) != .installed else { return }
        if let request = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try? await request.downloadAndInstall()
        }
    }

    private static func resolveLocale() async -> Locale? {
        if let current = await SpeechTranscriber.supportedLocale(equivalentTo: .current) { return current }
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US"))
    }

    func begin() async throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true)

        let input = engine.inputNode.outputFormat(forBus: 0)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: input) else {
            throw VoiceError.noAudioFormat
        }
        try await analyzer.prepareToAnalyze(in: format)

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let levels: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in self?.onLevel?(value) }
        }
        guard let pipe = AudioPipe(input: input, output: format, continuation: continuation, onLevel: levels) else {
            throw VoiceError.noAudioFormat
        }
        self.pipe = pipe
        pipe.install(on: engine.inputNode)

        resultsTask = Task { [weak self, transcriber] in
            do {
                for try await result in transcriber.results { self?.handle(result) }
            } catch {}
        }
        running = true
        try await analyzer.start(inputSequence: stream)
        engine.prepare()
        try engine.start()
        watchInterruptions()
    }

    func stop(grace: Duration) async {
        guard running else { return }
        halt()
        let analyzer = analyzer
        let results = resultsTask
        let timer = Task {
            try await Task.sleep(for: grace)
            await analyzer.cancelAndFinishNow()
        }
        let finishing = Task {
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            await results?.value
        }
        await finishing.value
        timer.cancel()
        await release()
    }

    func cancel() {
        let wasRunning = running
        halt()
        resultsTask?.cancel()
        let analyzer = analyzer
        Task {
            if wasRunning { await analyzer.cancelAndFinishNow() }
            await release()
        }
    }

    func detach() {
        onVolatile = nil
        onFinal = nil
        onLevel = nil
        onInterrupted = nil
    }

    private func halt() {
        guard running || pipe != nil else { return }
        running = false
        watchers.forEach { $0.cancel() }
        watchers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        pipe?.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func release() async {
        guard let locale = reservedLocale else { return }
        reservedLocale = nil
        await AssetInventory.release(reservedLocale: locale)
    }

    private func watchInterruptions() {
        let names: [Notification.Name] = [AVAudioSession.interruptionNotification, .AVAudioEngineConfigurationChange]
        watchers = names.map { name in
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) {
                    self?.onInterrupted?()
                }
            }
        }
    }

    private func handle(_ result: SpeechTranscriber.Result) {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.isFinal else {
            onVolatile?(text)
            return
        }
        guard !text.isEmpty else { return }
        var lower: Double?
        var upper: Double?
        for (range, _) in result.text.runs[\.audioTimeRange] {
            guard let range else { continue }
            lower = min(lower ?? range.start.seconds, range.start.seconds)
            upper = max(upper ?? range.end.seconds, range.end.seconds)
        }
        let start = lower ?? result.range.start.seconds
        let end = upper ?? result.range.end.seconds
        let origin = pipe?.origin ?? Date()
        onFinal?(SpokenSegment(text: text, start: origin.addingTimeInterval(start), end: origin.addingTimeInterval(end)))
    }
}

// The tap runs on the audio thread, so the closure must be created outside any actor.
@available(iOS 26, *)
final class AudioPipe: @unchecked Sendable {
    private let inputFormat: AVAudioFormat
    private let outputFormat: AVAudioFormat
    private let converter: AVAudioConverter?
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @Sendable (Double) -> Void
    private let firstBuffer = OSAllocatedUnfairLock<Date?>(initialState: nil)

    init?(
        input: AVAudioFormat,
        output: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        onLevel: @escaping @Sendable (Double) -> Void
    ) {
        inputFormat = input
        outputFormat = output
        self.continuation = continuation
        self.onLevel = onLevel
        if input == output {
            converter = nil
        } else {
            guard let made = AVAudioConverter(from: input, to: output) else { return nil }
            converter = made
        }
    }

    var origin: Date? { firstBuffer.withLock { $0 } }

    func install(on node: AVAudioInputNode) {
        node.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [self] buffer, time in
            handle(buffer, time)
        }
    }

    func finish() { continuation.finish() }

    private func handle(_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) {
        firstBuffer.withLock { date in
            guard date == nil else { return }
            let age = time.isHostTimeValid
                ? AVAudioTime.seconds(forHostTime: mach_absolute_time() &- time.hostTime)
                : 0
            date = Date().addingTimeInterval(-max(0, age))
        }
        onLevel(Self.level(of: buffer))
        guard let converted = convert(buffer) else { return }
        continuation.yield(AnalyzerInput(buffer: converted))
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return buffer }
        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, out.frameLength > 0 else { return nil }
        return out
    }

    private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += channel[i] * channel[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        guard rms > 0 else { return 0 }
        let db = 20 * log10(Double(rms))
        return min(1, max(0, (db + 50) / 50))
    }
}
