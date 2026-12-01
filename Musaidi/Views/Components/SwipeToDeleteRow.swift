import SwiftUI

/// Reveals a delete action when the row is dragged to the right.
/// Home uses a `ScrollView`, where native `swipeActions` are unavailable.
struct SwipeToDeleteRow<Content: View>: View {
    @Environment(\.layoutDirection) private var layoutDirection
    let onDelete: () -> Void
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var isOpen = false

    private let actionWidth: CGFloat = 84
    private let revealThreshold: CGFloat = 44

    /// Content moves right, so the exposed strip is on the physical left.
    private var actionAlignment: Alignment {
        layoutDirection == .rightToLeft ? .trailing : .leading
    }

    var body: some View {
        ZStack(alignment: actionAlignment) {
            Button(role: .destructive) {
                onDelete()
                close()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "trash").font(.body.weight(.medium))
                    Text("حذف").font(.caption.weight(.medium))
                }
                .frame(width: actionWidth)
                .frame(maxHeight: .infinity)
                .foregroundStyle(Theme.danger)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(offset > 4 ? 1 : 0)
            .allowsHitTesting(offset > 4)
            .accessibilityHidden(offset <= 4)
            .accessibilityLabel("حذف")
            .accessibilityHint("يحذف هذه المحاولة وتسجيلها")

            content
                .background(Theme.background)
                .offset(x: offset)
                .simultaneousGesture(dragGesture)
                .accessibilityAction(named: "حذف") { onDelete() }
                .contextMenu {
                    Button("حذف", systemImage: "trash", role: .destructive) { onDelete() }
                }
        }
        .clipped()
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                // Only a mostly-horizontal rightward drag moves the row; vertical stays scrollable.
                let width = value.translation.width
                let height = abs(value.translation.height)
                guard width > 0, width > height * 1.4 else { return }
                let base = isOpen ? actionWidth : 0
                offset = min(actionWidth + 12, base + width * 0.7)
            }
            .onEnded { _ in
                if offset > revealThreshold {
                    withAnimation(.snappy(duration: 0.2)) { offset = actionWidth; isOpen = true }
                } else {
                    close()
                }
            }
    }

    private func close() {
        withAnimation(.snappy(duration: 0.2)) {
            offset = 0
            isOpen = false
        }
    }
}
