import SwiftUI

struct ReviewHeader: View {
    let item: Item
    let link: URL?

    @State private var showDetail = false

    private var note: String {
        item.note.replacingOccurrences(of: "\n", with: " ")
    }

    private var hasDetail: Bool { !item.note.isEmpty || link != nil }

    private var pendingLine: String? {
        if !note.isEmpty { return note }
        return item.originLabel
    }

    var body: some View {
        Button {
            if hasDetail { showDetail = true }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: Space.s4) {
                    Text(item.title)
                        .font(.display(.headline))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if hasDetail {
                        Image.icon("chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                secondLine
            }
            .frame(maxWidth: 360)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showDetail) {
            AskDetail(item: item, link: link)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.isDone ? "" : item.note)
        .accessibilityHint(hasDetail ? "Shows the full request" : "")
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var secondLine: some View {
        if item.isDone {
            HStack(spacing: Space.s8) {
                item.statusLabel
                if let date = item.displayDate { Text("\u{00B7} \(date.relativeLabel)") }
                if let origin = item.originLabel { Text("\u{00B7} \(origin)").lineLimit(1) }
                if let branch = item.branch {
                    Text(branch).font(.mono(.footnote)).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.textTertiary)
        } else if let line = pendingLine {
            Text(line)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

struct AskDetail: View {
    let item: Item
    let link: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text(item.title)
                .font(.display(.title3))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if !item.note.isEmpty {
                ScrollView {
                    Text(item.note)
                        .font(.body)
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
                .font(.footnote)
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
        .frame(width: 380, alignment: .leading)
        .presentationBackground(Theme.surfaceRaised)
    }
}
