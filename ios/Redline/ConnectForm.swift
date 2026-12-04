import Observation
import SwiftUI

@MainActor
@Observable
final class ConnectModel {
    enum TestState: Equatable {
        case idle
        case testing
        case success(String)
        case failure(String)
    }

    private static let timeout: Duration = .seconds(8)
    private static let hold: Duration = .milliseconds(600)

    var url = "" {
        didSet { if url != oldValue { test = .idle } }
    }
    var showScanner = false
    var scanned: String?
    private(set) var test = TestState.idle
    private(set) var connecting = false
    @ObservationIgnored var onConnected: ((String) async -> Void)?
    #if DEBUG
    @ObservationIgnored var debugHold: Double = 0
    #endif

    var trimmed: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isConnected: Bool {
        if case .success = test { return true }
        return false
    }

    func load(_ initial: String) async {
        url = initial
        guard !trimmed.isEmpty else { return }
        _ = await check(trimmed, quiet: true)
    }

    func applyScan() {
        guard let target = scanned else { return }
        scanned = nil
        connect(to: target, fromLink: true)
    }

    func connect(to target: String? = nil, fromLink: Bool = false) {
        if let target { url = target }
        Task { await submit(fromLink: fromLink) }
    }

    func submit(fromLink: Bool = false) async {
        let candidate = trimmed
        guard !candidate.isEmpty, !connecting else { return }
        connecting = true
        defer { connecting = false }
        guard await check(candidate, quiet: false, fromLink: fromLink) else { return }
        var hold = Self.hold
        #if DEBUG
        if debugHold > 0 { hold = .seconds(debugHold) }
        #endif
        try? await Task.sleep(for: hold)
        guard candidate == trimmed, isConnected else { return }
        await onConnected?(candidate)
    }

    private func check(_ candidate: String, quiet: Bool, fromLink: Bool = false) async -> Bool {
        test = .testing
        do {
            let health = try await Self.health(candidate)
            guard candidate == trimmed else { return false }
            test = .success("Connected \u{00B7} \(health.name) \(health.version)")
            if !quiet { Haptics.success() }
            return true
        } catch {
            guard candidate == trimmed else { return false }
            let host = URL(string: candidate)?.host() ?? candidate
            let message = fromLink
                ? "Couldn\u{2019}t reach \(host). Check that Redline is running on your Mac, then try again."
                : Plain.message(error)
            test = .failure(message)
            if !quiet { Haptics.error() }
            return false
        }
    }

    private static func health(_ base: String) async throws -> Health {
        try await withThrowingTaskGroup(of: Health.self) { group in
            group.addTask { try await Api(base: base).health() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw URLError(.timedOut) }
            return first
        }
    }
}

struct ConnectForm: View {
    @Bindable var model: ConnectModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s12) {
                if !model.trimmed.isEmpty {
                    ServerAddress(text: model.trimmed)
                }
                status
                    .animation(.easeOut(duration: 0.2), value: model.test)
            }
        }
        .sheet(isPresented: $model.showScanner, onDismiss: model.applyScan) {
            ScannerSheet { model.scanned = $0 }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.test {
        case .idle:
            EmptyView()
        case .testing:
            line("Connecting\u{2026}", Theme.textTertiary)
        case .success(let text):
            line(text, Theme.success)
        case .failure(let text):
            line(text, Theme.danger)
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .padFont(.note)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }
}

struct ServerAddress: View {
    let text: String
    var font: Font = .callout.monospaced()
    var color: Color = Theme.textSecondary
    var expands = false

    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Haptics.selection()
            revealed.toggle()
        } label: {
            HStack(spacing: Space.s8) {
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .blur(radius: revealed ? 0 : 6)
                if expands { Spacer(minLength: 0) }
                Image.icon(revealed ? "eye.slash" : "eye")
                    .symbolReplace(reduceMotion: reduceMotion)
                    .font(font)
                    .foregroundStyle(color)
            }
            .animation(.easeOut(duration: 0.18), value: revealed)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Server address")
        .accessibilityValue(revealed ? text : "Hidden")
        .accessibilityHint(revealed ? "Hides the address" : "Shows the address")
    }
}
