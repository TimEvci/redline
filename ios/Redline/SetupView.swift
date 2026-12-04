import SwiftUI

struct SetupView: View {
    let initialURL: String
    var fromLink = false
    let onCancel: () -> Void
    let onSave: (String) -> Void

    @State private var connect = ConnectModel()
    @State private var showSample = false
    @State private var changing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                Button { changing.toggle() } label: {
                    Text(changing ? "Cancel" : "Change server")
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChromePressStyle())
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
                Label { Text("Scan pairing code") } icon: {
                    Image.icon("qrcode.viewfinder")
                        .symbolEffect(.pulse, options: .repeating, isActive: connect.showScanner && !reduceMotion)
                }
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

private struct SettingsCard<Trailing: View>: View {
    let title: String
    let status: StatusLabel
    let symbol: String
    let detail: String
    var bounce = false
    @ViewBuilder let trailing: Trailing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(title)
                .padFont(.label)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.s12) {
                    status
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    trailing
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .buttonStyle(ChromePressStyle())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 52)
                Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
                HStack(spacing: Space.s12) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 22)
                        .symbolEffect(.bounce, value: reduceMotion ? false : bounce)
                        .accessibilityHidden(true)
                    Text(detail)
                        .padFont(.note)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s12)
                .frame(minHeight: 52)
            }
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
            .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        }
    }
}

private struct NotificationsRow: View {
    @Environment(AppModel.self) private var model

    private var status: StatusLabel {
        if !model.pushAvailable { return StatusLabel(text: "Not available on this server", color: Theme.textTertiary) }
        if model.pushEnabled { return StatusLabel(text: "On", color: Theme.success) }
        return StatusLabel(text: "Off", color: Theme.textTertiary)
    }

    var body: some View {
        SettingsCard(
            title: "Notifications",
            status: status,
            symbol: "bell",
            detail: "Get told when an agent asks for a review.",
            bounce: model.pushEnabled
        ) {
            if model.pushAvailable, model.authorization == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else if model.pushAvailable, model.authorization == .notDetermined {
                Button("Turn on") { Task { await model.enablePush() } }
            }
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

    var detail: String {
        switch self {
        case .record: "Double-tap your Pencil to start and stop voice notes."
        case .system: "Double-tap does what you chose in iPad Settings."
        }
    }

    var other: PencilTapAction { self == .record ? .system : .record }
}

private struct PencilTapRow: View {
    @AppStorage(PencilTapAction.key) private var action = PencilTapAction.record

    var body: some View {
        SettingsCard(
            title: "Apple Pencil double-tap",
            status: StatusLabel(text: action.title, color: action == .record ? Theme.accent : Theme.textTertiary),
            symbol: "applepencil.doubletap",
            detail: action.detail
        ) {
            Button(action.other.title) {
                Haptics.selection()
                action = action.other
            }
            .accessibilityHint("Changes what double-tap does")
        }
        .animation(.easeOut(duration: 0.18), value: action)
    }
}
