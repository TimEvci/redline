import SwiftUI
import UIKit

@MainActor
@Observable
final class WelcomeConnection {
    var address = ""
    var manual = false
    var pairing = false
}

struct T3QuickSetup: View {
    @Environment(AppModel.self) private var app
    @Bindable var setup: WelcomeConnection
    let leaveDemo: () -> Void
    @FocusState private var focused: Bool
    @State private var scanning = false

    private var target: T3PairingTarget? { T3SetupLink.target(setup.address) }
    private var endpoint: URL? { T3SetupLink.manualEndpoint(setup.address) }

    var body: some View {
        VStack(spacing: 8) {
            if setup.pairing || app.t3.state == .signingIn {
                HStack {
                    ProgressView()
                    Text(setup.pairing ? "Connecting…" : "Approve in T3 Code…")
                    Button("Cancel") { app.t3.cancelSignIn() }
                }.frame(minHeight: 60)
            } else if setup.manual {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Paste a pairing link from T3 Code: Settings › Access › Create link, or t3 pair.")
                        .multilineTextAlignment(.leading)
                        .font(WaveInk.font(17))
                    SecureField("Pairing link", text: $setup.address)
                        .focused($focused)
                        .onAppear { focused = true }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.done)
                        .onSubmit { focused = false }
                        .multilineTextAlignment(.leading)
                        .padding(16)
                        .background(WaveInk.surface, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityLabel("Pairing link")
                    if let target {
                        Text("On \(target.origin.absoluteString), Redline can read threads, images and files on that Mac, send messages and start or stop tasks.")
                    } else if let endpoint {
                        Text("Sign in to \(endpoint.host() ?? "T3 Code"). Image access needs separate pairing.")
                    } else if !setup.address.isEmpty {
                        Text("Use a direct HTTPS pairing link or an address ending in /mcp.").foregroundStyle(WaveInk.coral)
                    }
                }
                .font(WaveInk.font(16, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
                WaveAction(target == nil ? "Continue" : "Pair this iPad", icon: "arrow.right", primary: true, action: connect)
                    .disabled(target == nil && endpoint == nil)
                    .opacity(target == nil && endpoint == nil ? 0.45 : 1)
                Button("Back") { setup.address = ""; setup.manual = false }
                    .frame(minHeight: 44)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WaveAction("Scan QR code", icon: "qrcode.viewfinder", primary: true) { scanning = true }
                        .frame(width: 260)
                    Button("Paste a link instead", action: connectFromClipboard)
                        .font(WaveInk.font(16, .semibold))
                        .foregroundStyle(WaveInk.secondary)
                        .frame(minHeight: 44)
                        .padding(.leading, 20)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let message = app.t3.message {
                Text(message).font(WaveInk.font(16)).foregroundStyle(WaveInk.coral)
            }
        }
        .font(WaveInk.font(17))
        .buttonStyle(ChromePressStyle())
        .fullScreenCover(isPresented: $scanning) {
            PairingScannerSheet { value in
                scanning = false
                setup.address = value
                connect()
            } cancel: {
                scanning = false
            }
        }
    }

    private func connectFromClipboard() {
        if UIPasteboard.general.hasStrings, let text = UIPasteboard.general.string, T3SetupLink.target(text) != nil {
            setup.address = text
            connect()
        } else {
            setup.manual = true
        }
    }

    private func connect() {
        guard !setup.pairing, app.t3.state == .signedOut else { return }
        focused = false
        if let target {
            leaveDemo()
            setup.address = ""
            setup.pairing = true
            Task {
                await app.t3.connectDevice(target, device: app.device)
                setup.pairing = false
            }
        } else if let endpoint {
            leaveDemo()
            app.t3.endpointText = endpoint.absoluteString
            app.t3.signIn(supervised: true)
        }
    }
}
