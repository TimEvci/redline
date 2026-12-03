import SwiftUI
import VisionKit

struct SetupView: View {
    let initialURL: String
    var onCancel: (() -> Void)?
    let onSave: (String) -> Void

    @State private var url = ""
    @State private var test = TestState.idle
    @State private var testedURL = ""
    @State private var showScanner = false
    @State private var scanned: String?
    @State private var autoTest: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum TestState: Equatable {
        case idle
        case testing
        case success(String)
        case failure(String)
    }

    private var trimmed: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canContinue: Bool {
        if case .success = test { return testedURL == trimmed }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s24) {
                    header
                    if ScannerSupport.showButton {
                        scanSection
                    } else {
                        addressField
                    }
                    if onCancel != nil { NotificationsRow() }
                    VStack(alignment: .leading, spacing: Space.s12) {
                        Button { Task { await runTest() } } label: { Text("Test connection") }
                            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                            .disabled(trimmed.isEmpty || test == .testing)
                        result
                    }
                    Text("On your Mac, run `redline pair`, then scan the code.\nNot running yet? Start it with `redline serve`.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textTertiary)
                    if onCancel == nil, typeSize.isAccessibilitySize { continueButton }
                }
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s32)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                if onCancel == nil, !typeSize.isAccessibilitySize {
                    continueButton
                        .frame(maxWidth: 520)
                        .padding(.horizontal, Space.screen)
                        .padding(.vertical, Space.s12)
                        .frame(maxWidth: .infinity)
                        .background(Theme.bg.ignoresSafeArea())
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onCancel {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { onSave(trimmed) }
                            .fontWeight(.semibold)
                            .disabled(!canContinue)
                    }
                }
            }
            .onChange(of: url) {
                test = .idle
                if autoTest == url {
                    autoTest = nil
                    Task { await runTest() }
                }
            }
            .sheet(isPresented: $showScanner, onDismiss: applyScan) {
                ScannerSheet { scanned = $0 }
            }
        }
        .task {
            url = initialURL
            if !initialURL.isEmpty { await runTest() }
        }
    }

    private var addressField: some View {
        LabeledField(label: "Server address", placeholder: "https://mac.example.ts.net/redline", text: $url)
    }

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Button { showScanner = true } label: {
                Label("Scan pairing code", systemImage: "qrcode.viewfinder")
            }
            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            addressField
        }
    }

    private func applyScan() {
        guard let target = scanned else { return }
        scanned = nil
        if target == url {
            Task { await runTest() }
        } else {
            autoTest = target
            url = target
        }
    }

    private var continueButton: some View {
        Button { onSave(trimmed) } label: { Text("Continue") }
            .buttonStyle(PrimaryButtonStyle(fullWidth: true))
            .disabled(!canContinue)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            StrokeMark(width: 64)
            Text("Connect to your Mac")
                .font(.display(.largeTitle))
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("Redline talks to the small server that runs next to your agents.")
                .font(.body)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder
    private var result: some View {
        switch test {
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

    private func runTest() async {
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

private struct NotificationsRow: View {
    @Environment(AppModel.self) private var model

    private var status: (text: String, color: Color) {
        if !model.pushAvailable { return ("Not available on this server", Theme.textTertiary) }
        if model.pushEnabled { return ("On", Theme.success) }
        return ("Off", Theme.textTertiary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Notifications")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: Space.s12) {
                StatusLabel(text: status.text, color: status.color)
                    .font(.body)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                if model.pushAvailable, model.authorization == .denied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(.subheadline.weight(.semibold))
                } else if model.pushAvailable, model.authorization == .notDetermined {
                    Button("Turn on") { Task { await model.enablePush() } }
                        .font(.subheadline.weight(.semibold))
                }
            }
            .padding(Space.s12)
            .frame(minHeight: 48)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.field))
            .overlay(RoundedRectangle.smooth(Radius.field).stroke(Theme.separator, lineWidth: 1))
        }
    }
}
