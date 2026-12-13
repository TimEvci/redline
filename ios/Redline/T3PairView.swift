import SwiftUI

struct T3PairSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let close: () -> Void
    @State private var link = ""
    @State private var host = ""
    @State private var code = ""
    @State private var showManual = true
    @State private var manual = false
    @State private var linkedFiles = false
    @State private var local: String?
    @State private var help = false

    var body: some View {
        let device = model.device
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text("Image access")
                        .font(WaveInk.font(30, .bold))
                        .tracking(-1)
                        .foregroundStyle(WaveInk.text)
                        .accessibilityAddTraits(.isHeader)
                    if let credential = device.credential {
                        paired(credential)
                    } else {
                        DisclosureGroup("Manual pairing and linked files", isExpanded: $showManual) {
                            intro
                            form
                        }
                        .font(WaveInk.font(17, .bold))
                        .tint(WaveInk.secondary)
                        if !showManual {
                            if device.pairing { ProgressView("Pairing…") }
                            else if let problem = device.problem { Text(problem).foregroundStyle(WaveInk.coral) }
                        }
                    }
                }
                .padding(.horizontal, sizeClass == .compact ? 20 : 28)
                .padding(.vertical, 28)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(WaveInk.surface)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        device.cancelPairing()
                        close()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Signing in shows thread text. To see images and attached notes, pair this iPad once. Pairing is read-only.")
                .font(WaveInk.font(18, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(isExpanded: $help) {
                VStack(alignment: .leading, spacing: Space.s8) {
                    step(1, "In T3 Code, open Settings \u{203A} Sharing & access.")
                    step(2, "Tap Create pairing link.")
                    step(3, "Under Permissions, turn on only \u{201C}View environment\u{201D}. Add \u{201C}Read files\u{201D} only if you turn on linked notes below.")
                    step(4, "Copy the link and paste it here.")
                }
                .padding(.top, Space.s8)
            } label: {
                Text("How to get a pairing link")
                    .font(WaveInk.font(17, .bold))
                    .foregroundStyle(WaveInk.text)
                    .frame(minHeight: 44)
            }
            .tint(WaveInk.secondary)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s12) {
            Text("\(n)")
                .font(.mono(.callout))
                .foregroundStyle(WaveInk.accent)
                .frame(width: 18, alignment: .leading)
            Text(text)
                .font(WaveInk.font(16, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var form: some View {
        let device = model.device
        return VStack(alignment: .leading, spacing: Space.s16) {
            if manual {
                field("Host, like https://studio.example.com", text: $host)
                field("Pairing code", text: $code)
            } else {
                field("Pairing link", text: $link)
            }
            Button(manual ? "Paste a link instead" : "Enter host and code instead") { manual.toggle(); local = nil }
                .font(WaveInk.font(16, .bold))
                .foregroundStyle(WaveInk.text)
                .frame(minHeight: 44)

            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: $linkedFiles) {
                    Text("Also open linked notes")
                        .font(WaveInk.font(17, .bold))
                        .foregroundStyle(WaveInk.text)
                }
                .frame(minHeight: 44)
                .accessibilityHint("Asks T3 Code for permission to read files")
                Text(linkedFiles
                     ? "This lets the iPad read any file in your projects, not only linked notes. The pairing link needs \u{201C}Read files\u{201D} too."
                     : "Off. Turn on only if you want to open .md files a thread links to. It allows reading any project file.")
                    .font(WaveInk.font(15, .medium))
                    .foregroundStyle(linkedFiles ? WaveInk.coral : WaveInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Space.s8)
            .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: Line.hairline) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: Line.hairline) }

            if let message = local ?? device.problem {
                Text(message)
                    .font(WaveInk.font(16, .medium))
                    .foregroundStyle(WaveInk.coral)
                    .accessibilityIdentifier("pairProblem")
            }
            WaveAction(device.pairing ? "Pairing\u{2026}" : "Pair this iPad", icon: "ipad.and.arrow.forward", primary: true) { pair() }
                .disabled(device.pairing)
                .frame(maxWidth: 340)
            Text("\(T3PairAccess.describe(T3DeviceScope.requested(linkedFiles: linkedFiles))) only. Redline refuses wider access. You can revoke \u{201C}\(T3DeviceClient.clientLabel)\u{201D} in T3 Code at any time.")
                .font(WaveInk.font(14, .medium))
                .foregroundStyle(WaveInk.secondary)
        }
    }

    private func paired(_ credential: T3DeviceCredential) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s8) {
                Circle().fill(Theme.success).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(credential.native ? "Connected to T3 Code" : credential.readsLinkedFiles ? "Images and linked notes are on" : "Images are on")
                    .font(WaveInk.font(20, .bold))
                    .foregroundStyle(WaveInk.text)
            }
            Text("Paired with \(credential.environmentLabel). \(T3PairAccess.describe(credential.permissions)).")
                .font(WaveInk.font(16, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(credential.native ? "Forget disconnects Redline on this iPad. To end it in T3 Code too, revoke \u{201C}\(T3DeviceClient.clientLabel)\u{201D} in Settings \u{203A} Sharing & access." : "Forget removes the pairing from this iPad. To end it in T3 Code too, revoke \u{201C}\(T3DeviceClient.clientLabel)\u{201D} in Settings \u{203A} Sharing & access.")
                .font(WaveInk.font(15, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            WaveAction(credential.native ? "Disconnect" : "Forget pairing", icon: "xmark.circle") {
                if credential.native { model.t3.signOut() } else { model.device.forget() }
            }
                .frame(maxWidth: 300)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(WaveInk.font(17, .medium))
            .foregroundStyle(WaveInk.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(WaveInk.background, in: RoundedRectangle.smooth(14))
            .accessibilityLabel(title)
    }

    private func pair() {
        let result = manual ? T3Pairing.parse(host: host, code: code) : T3Pairing.parse(link: link)
        switch result {
        case .failure(let problem):
            local = problem.message
        case .success(let target):
            local = nil
            model.device.pair(target, linkedFiles: linkedFiles)
        }
    }
}

enum T3PairAccess {
    static func describe(_ permissions: [String]) -> String {
        let names = permissions.map { scope in
            switch scope {
            case T3DeviceScope.read: "view threads"
            case T3DeviceScope.operate: "send messages and start or stop tasks"
            case T3DeviceScope.filesystemRead: "read files"
            default: scope
            }
        }
        guard let first = names.first else { return "No access" }
        let list = names.count == 1 ? first : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return "Can " + list
    }
}
