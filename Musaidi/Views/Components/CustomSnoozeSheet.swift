import SwiftUI
import MusaidiCore

/// A reusable modal sheet allowing the user to select a custom snooze date and time.
struct CustomSnoozeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let item: SavedItem
    var onSnooze: ((Date) async -> Void)? = nil

    @State private var snoozeDate: Date

    init(item: SavedItem, onSnooze: ((Date) async -> Void)? = nil) {
        self.item = item
        self.onSnooze = onSnooze
        let initial = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
        _snoozeDate = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "الموعد الجديد",
                        selection: $snoozeDate,
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.locale, Theme.locale)
                    .accessibilityLabel("اختيار موعد التذكير الجديد")

                    Button("تأجيل التذكير") {
                        Haptics.playSelection()
                        Task {
                            if let onSnooze {
                                await onSnooze(snoozeDate)
                                dismiss()
                            } else {
                                var draft = item.draft
                                draft.due = snoozeDate
                                if await store.save(id: item.id, draft: draft) {
                                    dismiss()
                                }
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(store.isBusy || snoozeDate <= Date())
                    .accessibilityLabel("تأجيل التذكير إلى \(Theme.date(snoozeDate))")
                    .accessibilityHint("يحفظ الموعد الجديد ويعيد جدولة الإشعار")

                    if let error = store.errorMessage {
                        Text(error)
                            .foregroundStyle(Theme.danger)
                            .font(.footnote)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .musaidiSheetStyle()
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("تأجيل")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        dismiss()
                    }
                    .disabled(store.isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
}
