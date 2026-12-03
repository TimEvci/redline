import SwiftUI

struct SetupView: View {
    let initialURL: String
    var fromLink = false
    let onCancel: () -> Void
    let onSave: (String) -> Void

    @State private var connect = ConnectModel()
    @State private var showSample = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s24) {
                    header
                    if ScannerSupport.showButton {
                        Button { connect.showScanner = true } label: {
                            Label("Scan pairing code", systemImage: "qrcode.viewfinder")
                        }
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                    }
                    ConnectForm(model: connect)
                    NotificationsRow()
                    if UIDevice.current.userInterfaceIdiom == .pad { PencilTapRow() }
                    sampleButton
                    Text("On your Mac, run `redline pair`, then scan the code. Or ask your agent to send you the pairing link.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s32)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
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

    private var sampleButton: some View {
        Button { showSample = true } label: {
            Label("Try the sample review", systemImage: "pencil.tip")
        }
        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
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
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                choice(.record)
                Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, Space.s12)
                choice(.system)
            }
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.field))
            .overlay(RoundedRectangle.smooth(Radius.field).stroke(Theme.separator, lineWidth: 1))
        }
    }

    private func choice(_ option: PencilTapAction) -> some View {
        Button {
            Haptics.selection()
            action = option
        } label: {
            HStack(spacing: Space.s12) {
                Text(option.title)
                    .font(.body)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                if action == option {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                }
            }
            .padding(.horizontal, Space.s12)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(action == option ? .isSelected : [])
    }
}
