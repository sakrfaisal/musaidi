import SwiftUI

struct QuickPromptChip: Identifiable, Sendable {
    let id: String
    let title: String
    let icon: String
    let prefix: String
    let hint: String

    static let allChips: [QuickPromptChip] = [
        QuickPromptChip(
            id: "reminder",
            title: "تذكير جديد",
            icon: "bell.badge",
            prefix: "ذكّرني ",
            hint: "تعبئة حقل النص ببدء تذكير جديد وتفعيل لوحة المفاتيح"
        ),
        QuickPromptChip(
            id: "idea",
            title: "فكرة سريعة",
            icon: "lightbulb",
            prefix: "فكرة: ",
            hint: "تعبئة حقل النص ببدء فكرة جديدة وتفعيل لوحة المفاتيح"
        ),
        QuickPromptChip(
            id: "note",
            title: "ملاحظة",
            icon: "note.text",
            prefix: "ملاحظة: ",
            hint: "تعبئة حقل النص ببدء ملاحظة جديدة وتفعيل لوحة المفاتيح"
        )
    ]
}

struct QuickPromptChipsView: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let isRecording: Bool
    let canAccept: Bool

    init(
        text: Binding<String>,
        isFocused: FocusState<Bool>.Binding,
        isRecording: Bool,
        canAccept: Bool
    ) {
        self._text = text
        self._isFocused = isFocused
        self.isRecording = isRecording
        self.canAccept = canAccept
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(QuickPromptChip.allChips) { chip in
                    let isSelected = isChipSelected(chip)
                    Button {
                        apply(chip: chip)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: chip.icon)
                                .font(.subheadline)
                            Text(chip.title)
                                .font(.subheadline.weight(.medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(
                            isSelected ? Theme.action.opacity(0.15) : Theme.surface,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    isSelected ? Theme.action : Theme.border,
                                    lineWidth: isSelected ? 1.5 : 0.8
                                )
                        }
                        .foregroundStyle(isSelected ? Theme.action : Theme.ink)
                    }
                    .buttonStyle(.plain)
                    .disabled(isRecording || !canAccept)
                    .accessibilityLabel(chip.title)
                    .accessibilityHint(chip.hint)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func isChipSelected(_ chip: QuickPromptChip) -> Bool {
        text.hasPrefix(chip.prefix)
    }

    private func apply(chip: QuickPromptChip) {
        Haptics.playSelection()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.hasPrefix(chip.prefix) {
            isFocused = true
            return
        }

        let otherPrefixes = QuickPromptChip.allChips.map(\.prefix)
        if trimmed.isEmpty || otherPrefixes.contains(text) {
            text = chip.prefix
        } else {
            var remaining = text
            for p in otherPrefixes where remaining.hasPrefix(p) {
                remaining.removeFirst(p.count)
                break
            }
            text = chip.prefix + remaining
        }

        isFocused = true
    }
}
