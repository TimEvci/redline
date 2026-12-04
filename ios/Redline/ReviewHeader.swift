import SwiftUI

struct ReviewHeader: View {
    let item: Item
    let link: URL?
    let showMeta: Bool

    @State private var showDetail = false

    private var meta: String? {
        guard showMeta else { return nil }
        if item.isDone {
            let parts = ["Sent", item.displayDate?.relativeLabel, item.originLabel].compactMap { $0 }
            return parts.joined(separator: " \u{00B7} ")
        }
        return item.originLabel
    }

    private var titleText: some View {
        Text(item.title)
            .padFont(.title)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    var body: some View {
        Button { showDetail = true } label: {
            Group {
                if item.isDone, !showMeta {
                    HStack(spacing: Space.s12) {
                        titleText
                        item.statusLabel
                            .padFont(.meta)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        if let meta {
                            HStack(alignment: .firstTextBaseline, spacing: Space.s12) {
                                titleText.fixedSize()
                                Text(meta)
                                    .padFont(.meta)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        titleText.fixedSize()
                        titleText
                    }
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .popover(isPresented: $showDetail) {
            AskDetail(item: item, link: link)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.isDone ? "Sent" : item.note)
        .accessibilityHint("Shows the full request")
        .accessibilityAddTraits(.isHeader)
    }
}

struct AskDetail: View {
    let item: Item
    let link: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text(item.title)
                .padFont(.display)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if !item.note.isEmpty {
                ScrollView {
                    Text(item.note)
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 360)
                .fixedSize(horizontal: false, vertical: true)
            }
            if item.originLabel != nil || item.branch != nil {
                HStack(spacing: Space.s8) {
                    if let origin = item.originLabel { Text(origin) }
                    if let branch = item.branch {
                        Text(branch).font(.mono(.footnote)).lineLimit(1).truncationMode(.middle)
                    }
                }
                .padFont(.meta)
                .foregroundStyle(Theme.textTertiary)
            }
            if let link {
                Button { openURL(link) } label: {
                    HStack(spacing: Space.s4) {
                        Text("Open conversation")
                        Image.icon("arrow.up.right")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
        }
        .padding(Space.s20)
        .frame(minWidth: 260, idealWidth: 360, maxWidth: 380, alignment: .leading)
        .presentationBackground(Theme.surface)
    }
}
