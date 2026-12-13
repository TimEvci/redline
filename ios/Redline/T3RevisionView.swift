import SwiftUI

struct T3RevisionView: View {
    let original: UIImage
    let originalLabel: String
    let revision: UIImage
    let label: String
    let destination: String?
    let parts: (project: String?, thread: String)?
    let reply: String?
    let more: (() -> Void)?
    let done: () -> Void
    @State private var side = T3CompareSide.revision
    @State private var reading = false
    @State private var starting = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var compact: Bool { sizeClass == .compact }

    private var originalCaption: (title: String, detail: String?) {
        T3ReviewCopy.compareCaption(label: originalLabel, side: "Original", project: parts?.project, thread: parts?.thread)
    }

    private var revisionCaption: (title: String, detail: String?) {
        T3ReviewCopy.compareCaption(label: label, side: "Revision", project: parts?.project, thread: parts?.thread)
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            T3RevisionCompare(original: original, revision: revision, originalLabel: originalCaption.title, label: revisionCaption.title, side: $side)
                .padding(.horizontal, compact ? Space.s12 : Space.s24)
                .padding(.vertical, Space.s8)
            bottom
        }
        .background(WaveInk.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $reading) {
            if let reply { T3ReplySheet(destination: destination ?? "T3 Code", reply: reply) { reading = false } }
        }
    }

    private var top: some View {
        HStack(spacing: Space.s12) {
            WaveRoundButton(symbol: "xmark", label: "Close", style: .quiet, action: done)
            Spacer(minLength: 0)
            if !compact { T3CompareToggle(side: $side) }
            Spacer(minLength: 0)
            if reply != nil {
                Button("Reply") { reading = true }
                    .font(WaveInk.font(17, .bold))
                    .foregroundStyle(WaveInk.text)
                    .padding(.horizontal, Space.s8)
                    .frame(minWidth: 50, minHeight: 50)
                    .contentShape(Rectangle())
                    .buttonStyle(ChromePressStyle())
                    .accessibilityHint("Shows the agent\u{2019}s reply")
            } else {
                Color.clear.frame(width: 50, height: 50)
            }
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s8)
    }

    @ViewBuilder
    private var bottom: some View {
        if compact {
            VStack(spacing: Space.s12) {
                T3CompareToggle(side: $side)
                caption.frame(maxWidth: .infinity, alignment: .leading)
                reviewButton
            }
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s12)
        } else {
            HStack(spacing: Space.s16) {
                caption.frame(maxWidth: .infinity, alignment: .leading)
                reviewButton.frame(maxWidth: 280)
            }
            .padding(.horizontal, Space.s24)
            .padding(.vertical, Space.s12)
        }
    }

    private var caption: some View {
        let shown = side == .revision ? revisionCaption : originalCaption
        return VStack(alignment: .leading, spacing: 2) {
            Text(shown.title)
                .font(WaveInk.font(17, .bold))
                .foregroundStyle(WaveInk.text)
                .contentTransition(.opacity)
            if let detail = shown.detail {
                Text(detail)
                    .font(WaveInk.font(14, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .truncationMode(.middle)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var reviewButton: some View {
        if let more {
            WaveAction("Review revision", icon: "pencil.tip", primary: true) {
                guard !starting else { return }
                starting = true
                Haptics.selection()
                more()
            }
            .disabled(starting)
            .accessibilityLabel("Review revision")
            .accessibilityHint("Opens \(T3ReviewCopy.isGeneric(label) ? "the revision" : label) for new marks. It goes back to the same thread.")
        }
    }
}

struct T3CompareToggle: View {
    @Binding var side: T3CompareSide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            segment(.original, title: "Original", symbol: "rectangle.lefthalf.filled")
            segment(.revision, title: "Revision", symbol: "rectangle.righthalf.filled")
        }
        .padding(3)
        .background(WaveInk.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(WaveInk.secondary.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Compare")
    }

    private func segment(_ value: T3CompareSide, title: String, symbol: String) -> some View {
        let on = side == value
        return Button {
            guard side != value else { return }
            Haptics.selection()
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86)) { side = value }
        } label: {
            Label(title, systemImage: symbol)
                .font(WaveInk.font(16, on ? .bold : .medium))
                .foregroundStyle(on ? WaveInk.text : WaveInk.secondary)
                .padding(.horizontal, Space.s16)
                .frame(minWidth: 120, minHeight: 44)
                .background { if on { Capsule().fill(WaveInk.background) } }
                .contentShape(Capsule())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct T3RevisionCompare: View {
    let original: UIImage
    let revision: UIImage
    let originalLabel: String
    let label: String
    @Binding var side: T3CompareSide
    @State private var reveal: CGFloat = 0
    @State private var dragging = false
    @State private var width: CGFloat = 1
    @State private var rejected = false
    @GestureState private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var aligned: Bool { T3CompareMath.aligned(original.size, revision.size) }

    private var settleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84)
    }

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            if aligned {
                slider(rect: T3CompareMath.fit(revision.size, in: bounds))
            } else {
                fallback(bounds: bounds)
            }
        }
        .onAppear { reveal = side.reveal }
        .onChange(of: side) { _, value in
            guard !dragging, reveal != value.reveal else { return }
            glide(to: value)
        }
        .onChange(of: pressed) { _, down in
            guard !down else { return }
            rejected = false
            Task { @MainActor in
                if dragging && !pressed { finish(velocity: 0) }
            }
        }
    }

    private func slider(rect: CGRect) -> some View {
        T3ComparisonSurface(original: original, revision: revision, rect: rect, reveal: reveal, active: dragging)
        .contentShape(Path(rect))
        .onChange(of: rect) {
            if pressed { rejected = true }
            if dragging { finish(velocity: 0) }
        }
        .gesture(drag(rect: rect).exclusively(before: TapGesture().onEnded { toggle() }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compare original and revision")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to switch. Drag across to compare.")
        .accessibilityAddTraits(.isImage)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(.original)
            case .decrement: set(.revision)
            @unknown default: break
            }
        }
        .accessibilityAction { toggle() }
        .accessibilityAction(named: "Show original") { set(.original) }
        .accessibilityAction(named: "Show revision") { set(.revision) }
    }

    private var accessibilityValue: String {
        if dragging { return "\(T3CompareMath.percent(reveal)) percent original" }
        return side == .revision ? "Showing revision, \(label)" : "Showing original, \(originalLabel)"
    }

    private func drag(rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($pressed) { _, state, _ in state = true }
            .onChanged { value in
                guard !rejected else { return }
                let next = T3CompareMath.reveal(x: value.location.x, in: rect)
                if !dragging {
                    guard T3CompareMath.horizontal(value.translation) else { rejected = true; return }
                    dragging = true
                    width = rect.width
                }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { reveal = next }
            }
            .onEnded { value in
                guard dragging else { return }
                finish(velocity: value.velocity.width)
            }
    }

    private func finish(velocity: CGFloat) {
        let target = T3CompareMath.settle(reveal: reveal, velocity: velocity, width: width)
        dragging = false
        if target != side { Haptics.selection() }
        side = target
        glide(to: target)
    }

    private func glide(to value: T3CompareSide) {
        guard reveal != value.reveal else { return }
        withAnimation(settleAnimation) { reveal = value.reveal }
    }

    private func toggle() {
        guard !dragging else { return }
        Haptics.selection()
        set(side.other)
    }

    private func set(_ value: T3CompareSide) {
        side = value
        glide(to: value)
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(value == .original ? "Original" : "Revision").post()
        }
    }

    private func fallback(bounds: CGRect) -> some View {
        ZStack {
            Image(uiImage: side == .revision ? revision : original)
                .resizable()
                .scaledToFit()
                .frame(width: bounds.width, height: bounds.height)
                .id(side)
                .transition(.opacity)
        }
        .frame(width: bounds.width, height: bounds.height)
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.22), value: side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(side == .revision ? "Revision, \(label)" : "Original, \(originalLabel)")
        .accessibilityHint("Shapes differ, so the images switch instead of sliding. Double-tap to switch.")
        .accessibilityAddTraits(.isImage)
        .accessibilityAction { toggle() }
        .accessibilityAction(named: "Show original") { set(.original) }
        .accessibilityAction(named: "Show revision") { set(.revision) }
    }
}

private struct T3ComparisonSurface: View, Animatable {
    let original: UIImage
    let revision: UIImage
    let rect: CGRect
    nonisolated var reveal: CGFloat
    let active: Bool

    nonisolated var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        let rect = CGRect(origin: .zero, size: self.rect.size)
        let x = T3CompareMath.dividerX(reveal: reveal, in: rect)
        let handle = T3CompareMath.handleX(reveal: reveal, in: rect)
        let edge = min(x - rect.minX, rect.maxX - x)
        ZStack(alignment: .topLeading) {
            image(revision)
            image(original)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: x - rect.minX)
                }
            Rectangle()
                .fill(WaveInk.text)
                .frame(width: 1, height: rect.height)
                .shadow(color: WaveInk.background.opacity(0.5), radius: 1.5)
                .opacity(min(1, edge / 18))
                .position(x: x, y: rect.midY)
            Circle()
                .fill(WaveInk.background.opacity(0.88))
                .overlay(Circle().strokeBorder(WaveInk.text.opacity(0.85), lineWidth: 1))
                .overlay {
                    HStack(spacing: 3) {
                        if x > rect.minX { Image(systemName: "chevron.left") }
                        if x < rect.maxX { Image(systemName: "chevron.right") }
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WaveInk.text)
                }
                .frame(width: 34, height: 34)
                .shadow(color: WaveInk.background.opacity(0.25), radius: 3, y: 1)
                .scaleEffect(active ? 1.08 : 1)
                .position(x: handle, y: rect.midY)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .position(x: self.rect.midX, y: self.rect.midY)
        .transaction { $0.animation = nil }
    }

    private func image(_ source: UIImage) -> some View {
        Image(uiImage: source)
            .resizable()
            .scaledToFit()
            .frame(width: rect.width, height: rect.height)
    }
}
