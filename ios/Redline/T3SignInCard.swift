import SwiftUI

struct T3SignInCard: View {
    @Bindable var connection: T3Connection
    @State private var manual = true
    @State private var help = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch connection.state {
            case .signedIn, .paired:
                HStack(spacing: Space.s12) {
                    StatusLabel(text: connection.nativeCredential == nil ? "Signed in" : "Paired", color: Theme.success)
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button("Sign out") { connection.signOut() }
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(ChromePressStyle())
                }
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 52)
                divider
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary)
                        .padFont(.note)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let host = connection.host {
                        ServerAddress(text: host, font: .mono(.footnote), color: Theme.textTertiary, expands: true)
                    }
                    if let native = connection.nativeCredential {
                        Text("Paired with \(native.environmentLabel). \(T3PairAccess.describe(native.permissions)). Revoke \u{201C}\(T3DeviceClient.clientLabel)\u{201D} in T3 Code to end it there too.")
                            .padFont(.note)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if connection.needsSupervisedAccess {
                        Text("This sign-in can read threads but cannot send. Reconnect with Supervised access to enable Send.")
                            .padFont(.note)
                            .foregroundStyle(Theme.textSecondary)
                        Button("Reconnect with Supervised") { connection.reconnectWithSupervisedAccess() }
                            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    }
                    if let message = connection.message {
                        Text(message).padFont(.note).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s12)
            case .signingIn:
                HStack(spacing: Space.s12) {
                    ProgressView()
                    Text("Approve in T3 Code\u{2026}")
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button("Cancel") { connection.cancelSignIn() }
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 44)
                        .buttonStyle(ChromePressStyle())
                }
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 56)
            case .signedOut:
                VStack(alignment: .leading, spacing: Space.s12) {
                    DisclosureGroup("Enter MCP URL manually", isExpanded: $manual) {
                        TextField("Connection address from T3 Code", text: $connection.endpointText)
                            .font(.mono(.callout))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit { connection.signIn() }
                            .padding(.horizontal, Space.s12)
                            .frame(minHeight: 48)
                            .background(Theme.surfaceSunken, in: RoundedRectangle.smooth(Radius.field))
                            .accessibilityLabel("T3 Code connection address")
                        if let problem = connection.endpointProblem ?? connection.message {
                            Text(problem)
                                .padFont(.note)
                                .foregroundStyle(connection.endpointProblem == nil && connection.message == "Sign-in cancelled." ? Theme.textSecondary : Theme.danger)
                        }
                        Button("Sign in with T3 Code") { connection.signIn() }
                            .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                            .disabled(T3Connection.endpoint(from: connection.endpointText) == nil)
                        DisclosureGroup(isExpanded: $help) {
                            Text("In T3 Code, open Settings \u{203A} Sharing & access and copy the MCP URL. Sign-in opens in the browser. Redline never sends until you tap Send.")
                                .padFont(.note)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, Space.s8)
                        } label: {
                            Text("Where to find the address")
                                .padFont(.meta, weight: 500)
                                .foregroundStyle(Theme.text)
                                .frame(minHeight: 44)
                        }
                        .tint(Theme.textSecondary)
                    }
                    .tint(WaveInk.secondary)
                    .font(WaveInk.font(16, .bold))
                    .padding(.vertical, Space.s8)
                    if !manual, let message = connection.message {
                        Text(message).padFont(.note).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(Space.s16)
            }
        }
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        .animation(.easeOut(duration: 0.2), value: connection.state)
    }

    private var summary: String {
        if connection.loading { return "Loading your projects\u{2026}" }
        if let error = connection.loadError { return error }
        let count = connection.threads.values.reduce(0) { $0 + $1.count }
        let threads = count == 1 ? "1 thread" : "\(count) threads"
        return "\(threads) ready. Open one in Threads to review its images."
    }

    private var divider: some View {
        Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
    }
}
