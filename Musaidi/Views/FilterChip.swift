import SwiftUI

/// A reusable horizontal filter capsule chip meeting Apple HIG 44pt touch targets.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    isSelected ? Theme.action : Theme.surface,
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? Theme.onAction : Theme.ink)
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? Color.clear : Theme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .musaidiTouchTarget(minHeight: 44)
    }
}
