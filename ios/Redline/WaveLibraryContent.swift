import SwiftUI

struct WaveCardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct WaveContinueCard: View {
    let item: Item
    let api: Api
    let draft: Date?
    let wide: Bool
    let zoom: Namespace.ID

    private var height: CGFloat { wide ? 221 : 198 }

    private var meta: String {
        [item.project ?? item.agent, "Draft"].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        GeometryReader { geo in
            Thumbnail(item: item, api: api, radius: 0, draft: draft)
                .frame(width: geo.size.width, height: geo.size.width * 10 / 16)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .frame(height: height)
        .overlay {
            LinearGradient(
                colors: [WaveInk.background.opacity(0.1), WaveInk.background.opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .padFont(.wordmark, weight: 510, points: wide ? 44 : 33)
                    .tracking(-1.2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(meta)
                    .font(WaveInk.font(wide ? 18 : 17))
                    .lineLimit(1)
            }
            .foregroundStyle(WaveInk.text)
            .padding(.leading, wide ? 31 : 21)
            .padding(.trailing, 100)
            .padding(.bottom, wide ? 33 : 26)
        }
        .overlay(alignment: .bottomTrailing) {
            WaveRoundLabel(symbol: "arrow.up.right", style: .light)
                .padding(.trailing, wide ? 32 : 18)
                .padding(.bottom, wide ? 36 : 18)
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle.smooth(wide ? 23 : 24))
        .matchedTransitionSource(id: item.id, in: zoom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Continue draft", item.title, item.project, item.agent].compactMap { $0 }.joined(separator: ", "))
    }
}

struct WaveLibraryRow: View {
    let item: Item
    let api: Api
    let isNew: Bool
    let draft: Date?
    let wide: Bool
    let zoom: Namespace.ID
    @Environment(\.dynamicTypeSize) private var typeSize

    private var time: String { item.displayDate?.relativeLabel ?? "" }

    private var fresh: Bool { isNew && !item.isDone && draft == nil }

    private var pagesLabel: String? {
        guard item.isDocument, let pages = item.pages else { return nil }
        return pages == 1 ? "1 page" : "\(pages) pages"
    }

    private var showsTime: Bool { wide && !typeSize.isAccessibilitySize }

    private var meta: String {
        [item.project, item.agent, pagesLabel, draft == nil ? nil : "Draft", showsTime || time.isEmpty ? nil : time]
            .compactMap { $0 }
            .joined(separator: " \u{00B7} ")
    }

    var body: some View {
        let width: CGFloat = wide ? 128 : 69
        let height: CGFloat = wide ? 88 : 62
        HStack(alignment: .center, spacing: wide ? 24 : 16) {
            Thumbnail(item: item, api: api, radius: 0, draft: draft)
                .frame(width: height * 1.6, height: height)
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle.smooth(wide ? 15 : 11))
                .matchedTransitionSource(id: item.id, in: zoom)
            VStack(alignment: .leading, spacing: wide ? 8 : 10) {
                HStack(spacing: Space.s8) {
                    if fresh {
                        Circle().fill(WaveInk.accent).frame(width: 8, height: 8)
                    }
                    Text(item.title)
                        .font(WaveInk.font(wide ? 24 : 21, .bold))
                        .tracking(-0.6)
                        .foregroundStyle(WaveInk.text)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                        .multilineTextAlignment(.leading)
                }
                if !meta.isEmpty {
                    Text(meta)
                        .font(WaveInk.font(17, .medium))
                        .foregroundStyle(WaveInk.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if showsTime {
                Text(time)
                    .font(WaveInk.font(17, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(WaveInk.secondary)
                .padding(.trailing, wide ? 12 : 4)
        }
        .padding(.vertical, 17)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([item.isDone ? "Reviewed" : "To review", draft == nil ? nil : "Draft", fresh ? "New" : nil, item.title, item.project, item.agent, pagesLabel, time].compactMap { $0 }.filter { !$0.isEmpty })
                .joined(separator: ", ")
        )
    }
}

struct WaveLibraryEmpty: View {
    let host: String?
    let t3Host: String?
    let openImage: () -> Void
    let sample: () -> Void
    let connectT3: () -> Void
    @State private var copied = false
    @State private var copyTask: Task<Void, Never>?

    private static let command = "redline request page.png"

    var body: some View {
        VStack(spacing: 0) {
            WaveLibraryIllustration()
                .padding(.bottom, 44)
            Text("Ready for your first review")
                .font(WaveInk.font(34, .bold))
                .tracking(-1.15)
                .foregroundStyle(WaveInk.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(host == nil ? "Mark up a screenshot, then send it to a T3 Code thread or share it." : "When an agent asks for a review, it lands here.")
                .font(WaveInk.font(20, .medium))
                .foregroundStyle(WaveInk.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Group {
                if host == nil {
                    VStack(spacing: Space.s12) {
                        WaveAction("Open image", icon: "photo", primary: true, action: openImage)
                        if t3Host == nil {
                            WaveAction("Connect T3 Code", icon: "link", action: connectT3)
                                .accessibilityHint("Sign in to send reviews to a T3 Code thread. Not needed to share.")
                        }
                    }
                } else {
                    WaveAction(copied ? "Copied" : "Copy command", icon: copied ? "checkmark" : "doc.on.doc", primary: true, action: copy)
                        .accessibilityHint(Self.command)
                }
            }
            .frame(maxWidth: 310)
            .padding(.top, 48)
            Button(action: sample) {
                Text("Try the sample")
                    .font(WaveInk.font(19, .bold))
                    .foregroundStyle(WaveInk.text)
                    .frame(minWidth: 160, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressStyle())
            .padding(.top, 20)
            if let t3Host {
                HStack(spacing: Space.s8) {
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                    Text("T3 Code")
                        .font(.mono(.footnote))
                        .foregroundStyle(WaveInk.secondary)
                    ServerAddress(text: t3Host, font: .mono(.footnote), color: WaveInk.secondary)
                }
                .padding(.top, Space.s16)
            }
            if let host {
                HStack(spacing: Space.s8) {
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                    Text("Connected to")
                        .font(.mono(.footnote))
                        .foregroundStyle(WaveInk.secondary)
                    ServerAddress(text: host, font: .mono(.footnote), color: WaveInk.secondary)
                }
                .padding(.top, Space.s16)
            }
        }
        .padding(.top, Space.s32)
    }

    private func copy() {
        UIPasteboard.general.string = Self.command
        Haptics.selection()
        copied = true
        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

private struct WaveLibraryIllustration: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Image(decorative: "JuniperRidge")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 200, height: 119)
                    .clipShape(RoundedRectangle.smooth(17))
                ZStack {
                    HStack(spacing: 16) {
                        Capsule().fill(Theme.voiceOutline).frame(width: 70, height: 6)
                        Capsule().fill(Theme.voiceOutline.opacity(0.4)).frame(width: 60, height: 6)
                    }
                    Ellipse()
                        .stroke(WaveInk.accent, lineWidth: 4)
                        .frame(width: 138, height: 34)
                }
                .frame(width: 200, height: 43)
            }
            .background(Theme.paper, in: RoundedRectangle.smooth(21))
            .rotationEffect(.degrees(-9))
            Image(decorative: "WavePencil")
                .resizable()
                .interpolation(.high)
                .frame(width: 224, height: 104)
                .rotationEffect(.degrees(-38), anchor: .leading)
                .shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 2)
                .shadow(color: .black.opacity(0.32), radius: 6, x: 3, y: 9)
                .offset(x: 100, y: 109)
        }
        .frame(width: 280, height: 190, alignment: .topLeading)
        .offset(x: 10)
        .accessibilityHidden(true)
    }
}

struct WaveLibraryMessage: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: Space.s12) {
            Text(title)
                .font(WaveInk.font(34, .bold))
                .tracking(-1.15)
                .foregroundStyle(WaveInk.text)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(WaveInk.font(20, .medium))
                .foregroundStyle(WaveInk.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
    }
}

struct WaveFilteredEmpty: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        VStack(spacing: Space.s24) {
            WaveLibraryMessage(title: "Nothing waiting for \(label)", detail: "Other reviews are hidden by this filter.")
            WaveAction("Clear filter", icon: "xmark", action: clear)
                .frame(maxWidth: 310)
        }
    }
}

struct WaveUnreachableState: View {
    let message: String
    let url: String
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: Space.s12) {
            WaveLibraryMessage(title: "Can\u{2019}t reach your Mac", detail: message)
            ServerAddress(text: url, font: .mono(.footnote), color: WaveInk.secondary)
            VStack(spacing: Space.s12) {
                WaveAction("Try again", icon: "arrow.clockwise", primary: true, action: retry)
                WaveAction("Server settings", icon: "gearshape", action: openSettings)
            }
            .frame(maxWidth: 310)
            .padding(.top, Space.s12)
        }
    }
}

struct WaveLibrarySkeleton: View {
    var body: some View {
        VStack(spacing: 34) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 24) {
                    SkeletonBlock(radius: 15, fill: Theme.surfaceSunken)
                        .frame(width: 128, height: 88)
                    VStack(alignment: .leading, spacing: 12) {
                        SkeletonBlock(radius: Radius.block, fill: Theme.surfaceSunken).frame(maxWidth: 220, maxHeight: 16)
                        SkeletonBlock(radius: Radius.block, fill: Theme.surfaceSunken).frame(maxWidth: 140, maxHeight: 12)
                    }
                    .frame(height: 44)
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

struct WavePushCard: View {
    let turnOn: () -> Void
    let notNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Know when a review waits")
                    .font(WaveInk.font(19, .bold))
                    .foregroundStyle(WaveInk.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Get a notification when an agent asks for your review.")
                    .font(WaveInk.font(16, .medium))
                    .foregroundStyle(WaveInk.secondary)
            }
            HStack(spacing: Space.s12) {
                Button("Turn on", action: turnOn).buttonStyle(PrimaryButtonStyle())
                Button("Not now", action: notNow).buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s16)
        .background(Theme.surface, in: RoundedRectangle.smooth(23))
        .hairlineBorder(RoundedRectangle.smooth(23))
    }
}
