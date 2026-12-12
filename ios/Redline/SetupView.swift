import SwiftUI

struct SetupView: View {
    let onDone: () -> Void

    @State private var showSample = false
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Space.screen)
            }
            .background(WaveInk.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showSample) {
            SampleFlow { showSample = false }
        }
        .task { if model.t3.signedIn { await model.t3.loadProjects() } }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s24) {
            VStack(alignment: .leading, spacing: Space.s12) {
                if !model.t3.signedIn {
                    WaveBrand().frame(width: 160, height: 38)
                    Text("Connect T3 Code")
                        .font(WaveInk.font(34, .bold))
                        .tracking(-1.2)
                        .foregroundStyle(WaveInk.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Send a marked image to a T3 Code thread. Open image and Share work without signing in.")
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Text("T3 Code")
                        .padFont(.label)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                }
                T3ConnectCard(connection: model.t3)
            }
            if UIDevice.current.userInterfaceIdiom == .pad { PencilTapRow() }
            Button { showSample = true } label: {
                Text("Try the sample review")
            }
            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            Text(Self.version)
                .padFont(.meta)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, Space.s24)
        .padding(.bottom, Space.s32)
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Redline \(short) (\(build))"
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
