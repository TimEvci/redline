import SwiftUI

struct SetupView: View {
    let initialURL: String
    var fromLink = false
    let onCancel: () -> Void
    let onSave: (String) -> Void

    @State private var connect = ConnectModel()
    @State private var showSample = false
    @State private var changing = false

    private var connected: Bool {
        guard !initialURL.isEmpty, !fromLink else { return false }
        if case .failure = connect.test { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if connected { connectedContent } else { pairingContent }
                }
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.screen)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(connected ? "Settings" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if connected {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: onCancel) }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                }
            }
        }
        .fullScreenCover(isPresented: $showSample) {
            SampleFlow(connected: true) { _ in showSample = false }
        }
        .task {
            connect.onConnected = { onSave($0) }
            if fromLink {
                connect.connect(to: initialURL, fromLink: true)
            } else {
                await connect.load(initialURL)
            }
        }
    }

    private var pairingContent: some View {
        VStack(alignment: .leading, spacing: Space.s24) {
            header
            scanButton
            ConnectForm(model: connect)
            NotificationsRow()
            if UIDevice.current.userInterfaceIdiom == .pad { PencilTapRow() }
            sampleButton
            pairHint
        }
        .padding(.vertical, Space.s32)
    }

    private var connectedContent: some View {
        VStack(alignment: .leading, spacing: Space.s24) {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Server")
                    .padFont(.label)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                serverCard
            }
            NotificationsRow()
            if UIDevice.current.userInterfaceIdiom == .pad { PencilTapRow() }
            Text(Self.version)
                .padFont(.meta)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, Space.s24)
        .padding(.bottom, Space.s32)
        .sheet(isPresented: $connect.showScanner, onDismiss: connect.applyScan) {
            ScannerSheet { connect.scanned = $0 }
        }
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s12) {
                StatusLabel(text: statusText, color: statusColor)
                    .padFont(.body)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !changing {
                    Button { changing = true } label: {
                        Text("Change server")
                            .padFont(.meta, weight: 500)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.s16)
            .frame(minHeight: 52)
            Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
            ServerAddress(text: connect.trimmed, expands: true)
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 52)
            if changing {
                Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
                VStack(alignment: .leading, spacing: Space.s12) {
                    scanButton
                    pairHint
                    sampleButton
                }
                .padding(Space.s16)
                .transition(.opacity)
            }
        }
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        .animation(.easeOut(duration: 0.2), value: changing)
    }

    private var statusText: String {
        if case .success(let text) = connect.test { return text }
        return "Connecting\u{2026}"
    }

    private var statusColor: Color {
        if case .success = connect.test { return Theme.success }
        return Theme.textTertiary
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Redline \(short) (\(build))"
    }

    @ViewBuilder
    private var scanButton: some View {
        if ScannerSupport.showButton {
            Button { connect.showScanner = true } label: {
                Label { Text("Scan pairing code") } icon: { Image.icon("qrcode.viewfinder") }
            }
            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
        }
    }

    private var pairHint: some View {
        Text("On your Mac, run `redline pair`, then scan the code. Or ask your agent to send you the pairing link.")
            .padFont(.meta)
            .foregroundStyle(Theme.textTertiary)
    }

    private var sampleButton: some View {
        Button { showSample = true } label: {
            Text("Try the sample review")
        }
        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            StrokeMark(width: 64)
            Text("Connect to your Mac")
                .padFont(.display)
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("Redline talks to the small server that runs next to your agents.")
                .padFont(.body)
                .foregroundStyle(Theme.textSecondary)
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
                .padFont(.label)
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: Space.s12) {
                StatusLabel(text: status.text, color: status.color)
                    .padFont(.body)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                if model.pushAvailable, model.authorization == .denied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .padFont(.cardTitle)
                } else if model.pushAvailable, model.authorization == .notDetermined {
                    Button("Turn on") { Task { await model.enablePush() } }
                        .padFont(.cardTitle)
                }
            }
            .padding(.horizontal, Space.s16)
            .frame(minHeight: 52)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
            .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        }
    }
}

enum PencilTapAction: String {
    case record
    case system

    static let key = "pencilDoubleTap"

    var title: String {
        switch self {
        case .record: "Record voice"
        case .system: "Use system setting"
        }
    }
}

private struct PencilTapRow: View {
    @AppStorage(PencilTapAction.key) private var action = PencilTapAction.record

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Apple Pencil double-tap")
                .padFont(.label)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                choice(.record)
                Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
                choice(.system)
            }
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
            .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        }
    }

    private func choice(_ option: PencilTapAction) -> some View {
        Button {
            Haptics.selection()
            action = option
        } label: {
            HStack(spacing: Space.s12) {
                Text(option.title)
                    .padFont(.body)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                if action == option {
                    Image.icon("checkmark")
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                }
            }
            .padding(.horizontal, Space.s16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(action == option ? .isSelected : [])
    }
}
