import AVFoundation
import SwiftUI

private enum OnboardingStep: Int, CaseIterable {
    case welcome
    case connect
    case permissions
    case tryIt
}

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step = OnboardingStep.welcome
    @State private var connect = ConnectModel()
    @State private var showSample = false
    @State private var advancing = false

    var body: some View {
        ZStack {
            if step == .tryIt {
                SampleFlow(connected: true, guided: true) { _ in model.finishOnboarding() }
                    .transition(.opacity)
            } else {
                pages
            }
        }
        .animation(.easeOut(duration: 0.2), value: step == .tryIt)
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

    private var pages: some View {
        VStack(spacing: 0) {
            OnboardingChrome(step: step) { go(to: OnboardingStep(rawValue: step.rawValue - 1) ?? .welcome) }
            Group {
                switch step {
                case .welcome:
                    WelcomePage(connectMac: { go(to: .connect) }, trySample: { showSample = true })
                case .connect:
                    ConnectPage(connect: connect, advancing: advancing)
                case .permissions, .tryIt:
                    PermissionsPage { go(to: .tryIt) }
                }
            }
            .id(step)
            .transition(.opacity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .overlay {
            GeometryReader { geo in
                MarginLines(x: OnboardingChrome.marginX(geo.size), double: geo.size.width >= 500)
                    .ignoresSafeArea()
            }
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
        step = PermissionKind.available(model).isEmpty ? .tryIt : .permissions
    }
}

private struct OnboardingChrome: View {
    let step: OnboardingStep
    let back: () -> Void

    static func marginX(_ size: CGSize) -> CGFloat {
        size.width < 500 ? 16 : (size.width > size.height ? 44 : 28)
    }


    var body: some View {
        GeometryReader { geo in
            ZStack {
                HStack(spacing: Space.s8) {
                    ForEach(OnboardingStep.allCases, id: \.self) { item in
                        Capsule()
                            .fill(item.rawValue <= step.rawValue ? Theme.text : Theme.separator)
                            .frame(width: 24, height: 4)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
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
                .opacity(step == .welcome ? 0 : 1)
                .disabled(step == .welcome)
                .accessibilityHidden(step == .welcome)
                .padding(.leading, Self.marginX(geo.size) + (geo.size.width < 500 ? Space.s12 : Space.s20) - geo.safeAreaInsets.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 44)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let install = "git clone https://github.com/TimEvci/redline.git && cd redline && ./scripts/install.sh"
    private static let prompt = "Set up Redline on this Mac: clone github.com/TimEvci/redline, run ./scripts/install.sh --yes --json, then send me the pairing link it prints."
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
                setupCard
            }
        } footer: {
            if Self.camera {
                Button { connect.showScanner = true } label: {
                    Label {
                        Text("Scan pairing code")
                    } icon: {
                        Image.icon("qrcode.viewfinder")
                            .symbolEffect(.pulse, options: .repeating, isActive: connect.showScanner && !reduceMotion)
                    }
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
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Not set up yet?")
                    .padFont(.button)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Run this in Terminal on your Mac. It installs Redline, keeps it running, and shows a pairing code.")
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Space.s16)
            Text(Self.install)
                .font(.mono(.footnote))
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s12)
                .background(Theme.bg, in: RoundedRectangle.smooth(Radius.field))
                .padding(.horizontal, Space.s16)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s8) { copyButtons }
                VStack(alignment: .leading, spacing: Space.s8) { copyButtons }
            }
            .padding(Space.s16)
            if let guide = Self.guide {
                Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
                Link(destination: guide) {
                    HStack(spacing: Space.s4) {
                        Text("Full setup guide")
                        Image.icon("arrow.up.right")
                    }
                    .padFont(.cardTitle)
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, Space.s16)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }
        }
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
    }

    @ViewBuilder
    private var copyButtons: some View {
        CopyButton(title: "Copy", value: Self.install, label: "Copy the install command")
        CopyButton(title: "Copy prompt for your agent", value: Self.prompt, label: "Copy a setup prompt for your agent")
    }
}

private struct CopyButton: View {
    let title: String
    let value: String
    let label: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = value
            Haptics.selection()
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        } label: {
            Label {
                Text(copied ? "Copied" : title)
            } icon: {
                Image.icon(copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
            }
            .padFont(.label)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .padding(.horizontal, Space.s12)
            .frame(minHeight: 36)
            .background(Theme.bg, in: Capsule())
            .hairlineBorder(Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : label)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var granted = 0

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s12)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s12))
        layout {
            HStack(alignment: .top, spacing: Space.s12) {
                Image.icon(kind.symbol)
                    .padFont(.title)
                    .foregroundStyle(Theme.textSecondary)
                    .symbolEffect(.bounce, value: granted)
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
        .onChange(of: status) { _, now in
            if now == .on, !reduceMotion { granted += 1 }
        }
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
            HStack(spacing: Space.s4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.success)
                    .symbolEffect(.bounce, value: granted)
                Text("On")
                    .padFont(.note)
                    .foregroundStyle(Theme.text)
            }
            .accessibilityElement(children: .combine)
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
