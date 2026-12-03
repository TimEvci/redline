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

    var url = "" {
        didSet {
            test = .idle
            if autoTest == url {
                autoTest = nil
                Task { await runTest() }
            }
        }
    }
    var showScanner = false
    var scanned: String?
    private(set) var test = TestState.idle
    @ObservationIgnored private var testedURL = ""
    @ObservationIgnored private var autoTest: String?

    var trimmed: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canContinue: Bool {
        if case .success = test { return testedURL == trimmed }
        return false
    }

    func load(_ initial: String) async {
        url = initial
        if !initial.isEmpty { await runTest() }
    }

    func applyScan() {
        guard let target = scanned else { return }
        scanned = nil
        if target == url {
            Task { await runTest() }
        } else {
            autoTest = target
            url = target
        }
    }

    func runTest() async {
        let candidate = trimmed
        guard !candidate.isEmpty else { return }
        test = .testing
        do {
            let health = try await Api(base: candidate).health()
            guard candidate == trimmed else { return }
            testedURL = candidate
            test = .success("Connected \u{00B7} \(health.name) \(health.version)")
        } catch {
            guard candidate == trimmed else { return }
            test = .failure(Plain.message(error))
        }
    }
}

struct ConnectForm: View {
    @Bindable var model: ConnectModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s24) {
            if ScannerSupport.showButton {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Button { model.showScanner = true } label: {
                        Label("Scan pairing code", systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    field
                }
            } else {
                field
            }
            VStack(alignment: .leading, spacing: Space.s12) {
                Button { Task { await model.runTest() } } label: { Text("Test connection") }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    .disabled(model.trimmed.isEmpty || model.test == .testing)
                result
            }
        }
        .sheet(isPresented: $model.showScanner, onDismiss: model.applyScan) {
            ScannerSheet { model.scanned = $0 }
        }
    }

    private var field: some View {
        LabeledField(label: "Server address", placeholder: "https://mac.example.ts.net/redline", text: $model.url)
    }

    @ViewBuilder
    private var result: some View {
        switch model.test {
        case .idle:
            EmptyView()
        case .testing:
            line("Testing\u{2026}", Theme.textTertiary)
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
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
