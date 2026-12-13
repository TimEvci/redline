import SwiftUI

struct WaveAnnotationMenu: View {
    let items: [WaveReviewInspector.Summary]
    let focused: UUID?
    let select: (UUID) -> Void

    var body: some View {
        Menu {
            ForEach(items) { item in
                Button {
                    select(item.id)
                } label: {
                    Label(item.text, systemImage: item.id == focused ? "checkmark" : item.mark ? "scribble" : "waveform")
                }
            }
        } label: {
            Image(systemName: "text.bubble")
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .accessibilityLabel("All feedback")
    }
}
