import AVFoundation
import SwiftUI

private enum OnboardingStep: Int, CaseIterable {
    case welcome
    case connect
    case permissions
}

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step = OnboardingStep.welcome
    @State private var connect = ConnectModel()
    @State private var showSample = false
    @State private var advancing = false

    var body: some View {
        VStack(spacing: 0) {
            OnboardingChrome(step: step) { go(to: OnboardingStep(rawValue: step.rawValue - 1) ?? .welcome) }
            Group {
                switch step {
                case .welcome:
                    WelcomePage(connectMac: { go(to: .connect) }, trySample: { showSample = true })
                case .connect:
                    ConnectPage(connect: connect, advancing: advancing)
                case .permissions:
                    PermissionsPage { model.finishOnboarding() }
                }
            }
            .id(step)
            .transition(.opacity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .overlay {
            GeometryReader { geo in
                MarginLines(
                    x: geo.size.width < 500 ? 16 : (geo.size.width > geo.size.height ? 44 : 28),
                    double: geo.size.width >= 500
                )
                .ignoresSafeArea()
            }
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .fullScreenCover(isPresented: $showSample) {
            SampleFlow { exit in
                showSample = false
                if exit == .connect { go(to: .connect) }
            }
        }
        .onChange(of: model.pairingURL, initial: true) { _, link in
            guard let link else { return }
            wire()
            go(to: .connect)
            connect.connect(to: link, fromLink: true)
        }
        .task {
            wire()
            #if DEBUG
            connect.debugHold = model.debugConnectHold
            if let debug = OnboardingStep(rawValue: model.debugOnboardingPage - 1) { step = debug }
            if let url = model.debugSetupURL, !url.isEmpty { model.pairingURL = url }
            if model.debugSample { showSample = true }
            #endif
        }
    }

    private func go(to next: OnboardingStep) {
        step = next
    }

    private func wire() {
        connect.onConnected = { _ in await advance() }
    }

    private func advance() async {
        advancing = true
        defer { advancing = false }
        let address = connect.trimmed
        if model.serverURL != address { model.serverURL = address }
        model.pairingURL = nil
        await model.syncPush()
        if PermissionKind.available(model).isEmpty {
            model.finishOnboarding()
        } else {
            step = .permissions
        }
    }
}

private struct OnboardingChrome: View {
    let step: OnboardingStep
    let back: () -> Void

    private var backButton: some View {
        Button(action: back) {
            HStack(spacing: Space.s4) {
                Image(systemName: "chevron.backward").fontWeight(.semibold)
                Text("Back")
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
    }

    var body: some View {
        HStack {
            backButton
                .opacity(step == .welcome ? 0 : 1)
                .disabled(step == .welcome)
                .accessibilityHidden(step == .welcome)
            Spacer(minLength: Space.s8)
            HStack(spacing: Space.s8) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Theme.text : Theme.separator)
                        .frame(width: 24, height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
            Spacer(minLength: Space.s8)
            backButton.hidden().accessibilityHidden(true)
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, Space.screen)
        .frame(maxWidth: .infinity)
    }
}

private struct PageLayout<Content: View, Footer: View>: View {
    var centered = false
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: centered ? geo.size.height : nil)
                    .padding(.horizontal, Space.screen)
                    .padding(.vertical, centered ? 0 : Space.s24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            footer
                .frame(maxWidth: 560)
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s12)
                .frame(maxWidth: .infinity)
                .background(Theme.bg.ignoresSafeArea())
        }
    }
}

private struct WelcomePage: View {
    let connectMac: () -> Void
    let trySample: () -> Void
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PageLayout(centered: true) {
            VStack(spacing: Space.s16) {
                StrokeMark(width: 200, progress: progress)
                    .padding(.bottom, Space.s16)
                Text("Redline")
                    .padFont(.display)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Your agents send you their work. You mark it up with Apple Pencil. They get your marks back.")
                    .padFont(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
        } footer: {
            VStack(spacing: Space.s12) {
                Button(action: connectMac) { Text("Connect your Mac") }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                Button(action: trySample) { Text("Try a sample review") }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
        }
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(.easeInOut(duration: 1.2)) { progress = 1 }
            }
        }
    }
}

private struct ConnectPage: View {
    let connect: ConnectModel
    let advancing: Bool
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    // TODO: update the install command when the final distribution channel is decided.
    private static let commands: [(label: String, command: String)] = [
        ("Install", "bun add -g github:TimEvci/redline"),
        ("Run it in the background", "redline service install"),
        ("Show the pairing code", "redline pair"),
    ]

    private static let guide = URL(string: "https://github.com/TimEvci/redline#readme")

    private static var camera: Bool { ScannerSupport.showButton }

    var body: some View {
        PageLayout {
            VStack(alignment: .leading, spacing: Space.s24) {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("Connect your Mac")
                        .padFont(.display)
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Redline talks to the small server that runs next to your agents.")
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                ConnectForm(model: connect)
                setupGuide
            }
        } footer: {
            if Self.camera {
                Button { connect.showScanner = true } label: {
                    Label { Text("Scan pairing code") } icon: { Image.icon("qrcode.viewfinder") }
                }
                .buttonStyle(PrimaryButtonStyle(isLoading: advancing, fullWidth: true))
                .disabled(advancing)
            } else {
                Text("No camera here. Ask your agent to run `redline pair`, then tap the link it sends.")
                    .padFont(.meta)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
        }
        .onAppear {
            #if DEBUG
            expanded = model.debugDisclosure
            #endif
        }
    }

    private var setupGuide: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: Space.s16) {
                ForEach(Self.commands, id: \.command) { item in
                    CommandRow(label: item.label, command: item.command)
                }
                if let guide = Self.guide {
                    Link(destination: guide) {
                        HStack(spacing: Space.s4) {
                            Text("Full setup guide")
                            Image.icon("arrow.up.right")
                        }
                            .padFont(.cardTitle)
                            .foregroundStyle(Theme.text)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
            .padding(.top, Space.s12)
        } label: {
            Text("Not set up yet?")
                .padFont(.button)
                .foregroundStyle(Theme.text)
        }
        .tint(Theme.textSecondary)
    }
}

private struct CommandRow: View {
    let label: String
    let command: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(label)
                .padFont(.label)
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .center, spacing: Space.s12) {
                Text(command)
                    .font(.mono(.callout))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    UIPasteboard.general.string = command
                    Haptics.selection()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                } label: {
                    Label {
                        Text(copied ? "Copied" : "Copy")
                    } icon: {
                        Image.icon(copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                    }
                        .padFont(.label)
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, Space.s12)
                        .frame(minHeight: 36)
                        .background(Theme.bg, in: Capsule())
                        .hairlineBorder(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Copied" : "Copy \(command)")
            }
            .padding(Space.s12)
            .background(Theme.surface, in: RoundedRectangle.smooth(Radius.field))
            .hairlineBorder(RoundedRectangle.smooth(Radius.field))
        }
    }
}

@MainActor
enum PermissionKind: CaseIterable {
    case notifications
    case microphone
    case camera

    var symbol: String {
        switch self {
        case .notifications: "bell"
        case .microphone: "mic"
        case .camera: "camera"
        }
    }

    var name: String {
        switch self {
        case .notifications: "Notifications"
        case .microphone: "Microphone"
        case .camera: "Camera"
        }
    }

    var reason: String {
        switch self {
        case .notifications: "Get told when an agent asks for a review."
        case .microphone: "Talk while you draw. Voice notes are transcribed on this \(Self.deviceName)."
        case .camera: "Scan the pairing code from your Mac."
        }
    }

    private static var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    static func available(_ model: AppModel) -> [PermissionKind] {
        #if DEBUG
        if model.debugAllPermissions { return allCases }
        #endif
        return allCases.filter { kind in
            switch kind {
            case .notifications: model.pushAvailable
            case .microphone: VoiceNotes.isSupported
            case .camera: ScannerSupport.showButton
            }
        }
    }
}

private enum PermissionStatus {
    case notDetermined
    case on
    case off
}

private struct PermissionsPage: View {
    let finish: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var microphone = PermissionStatus.notDetermined
    @State private var camera = PermissionStatus.notDetermined
    @State private var requesting: Set<PermissionKind> = []

    private func status(_ kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .notifications:
            if model.pushEnabled { return .on }
            return model.authorization == .denied ? .off : .notDetermined
        case .microphone: return microphone
        case .camera: return camera
        }
    }

    var body: some View {
        PageLayout {
            VStack(alignment: .leading, spacing: Space.s24) {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("A few permissions")
                        .padFont(.display)
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Each one is optional. Redline works without them.")
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                VStack(spacing: 0) {
                    let kinds = PermissionKind.available(model)
                    ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                        if index > 0 { Divider().overlay(Theme.separator) }
                        PermissionRow(kind: kind, status: status(kind), loading: requesting.contains(kind)) {
                            Task { await allow(kind) }
                        }
                    }
                }
                .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
                .hairlineBorder(RoundedRectangle.smooth(Radius.card))
            }
        } footer: {
            Button(action: finish) { Text("Continue") }
                .buttonStyle(PrimaryButtonStyle(fullWidth: true))
        }
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    private func refresh() async {
        await model.syncPush()
        switch AVAudioApplication.shared.recordPermission {
        case .granted: microphone = .on
        case .denied: microphone = .off
        default: microphone = .notDetermined
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: camera = .on
        case .denied, .restricted: camera = .off
        default: camera = .notDetermined
        }
    }

    private func allow(_ kind: PermissionKind) async {
        requesting.insert(kind)
        defer { requesting.remove(kind) }
        switch kind {
        case .notifications:
            await model.enablePush()
        case .microphone:
            if await VoiceNotes.requestMicrophone() { Task { await VoiceNotes.prepareLanguage() } }
        case .camera:
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        await refresh()
    }
}

private struct PermissionRow: View {
    let kind: PermissionKind
    let status: PermissionStatus
    let loading: Bool
    let allow: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s12)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s12))
        layout {
            HStack(alignment: .top, spacing: Space.s12) {
                Image.icon(kind.symbol)
                    .padFont(.title)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(kind.name)
                        .padFont(.button)
                        .foregroundStyle(Theme.text)
                    Text(kind.reason)
                        .padFont(.note)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            trailing
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var trailing: some View {
        switch status {
        case .notDetermined:
            Button(action: allow) { Text("Allow") }
                .buttonStyle(SecondaryButtonStyle(isLoading: loading))
                .disabled(loading)
                .accessibilityLabel("Allow \(kind.name)")
        case .on:
            StatusLabel(text: "On", color: Theme.success)
                .padFont(.note)
                .foregroundStyle(Theme.text)
        case .off:
            VStack(alignment: .trailing, spacing: Space.s4) {
                StatusLabel(text: "Off", color: Theme.textTertiary)
                    .padFont(.note)
                    .foregroundStyle(Theme.text)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .padFont(.label)
                .foregroundStyle(Theme.text)
                .frame(minHeight: 44)
            }
        }
    }
}
