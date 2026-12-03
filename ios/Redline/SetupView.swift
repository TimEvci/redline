import SwiftUI

struct SetupView: View {
    let initialURL: String
    var onCancel: (() -> Void)?
    let onSave: (String) -> Void

    @State private var url = ""
    @State private var test = TestState.idle
    @State private var testedURL = ""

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
            Form {
                Section {
                    TextField("https://mac.example.ts.net/redline", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .onSubmit { Task { await runTest() } }
                } header: {
                    Text("Server URL")
                } footer: {
                    Text("The address of your Redline server. It can include a path prefix.")
                }

                Section {
                    Button {
                        Task { await runTest() }
                    } label: {
                        HStack {
                            Text("Test connection")
                            Spacer()
                            if test == .testing { ProgressView() }
                        }
                    }
                    .disabled(trimmed.isEmpty || test == .testing)
                    result
                }
            }
            .navigationTitle("Connect to Redline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onCancel {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") { onSave(trimmed) }
                        .disabled(!canContinue)
                }
            }
            .onChange(of: url) { test = .idle }
        }
        .onAppear { url = initialURL }
    }

    @ViewBuilder
    private var result: some View {
        switch test {
        case .success(let text):
            Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure(let text):
            Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .idle, .testing:
            EmptyView()
        }
    }

    private func runTest() async {
        let candidate = trimmed
        guard !candidate.isEmpty else { return }
        test = .testing
        do {
            let health = try await Api(base: candidate).health()
            testedURL = candidate
            test = .success("Connected to \(health.name) \(health.version)")
        } catch {
            test = .failure("Could not connect. \(error.localizedDescription)")
        }
    }
}
