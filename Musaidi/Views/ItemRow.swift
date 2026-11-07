import SwiftUI
import MusaidiCore

struct ItemRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let item: SavedItem
    var onSelect: (() -> Void)? = nil

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var snoozingCustom = false
    @State private var snoozeDate = Date().addingTimeInterval(3600)
    @State private var playbackError: String?
    @State private var hasAudio: Bool = false

    private var isPlaying: Bool {
        store.playback.isPlaying(id: item.id)
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private var completeButton: some View {
        Button {
            store.complete(item)
        } label: {
            Label("إكمال", systemImage: "checkmark.circle")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .musaidiTouchTarget(minHeight: 44)
        .accessibilityLabel("إكمال \(item.title)")
    }

    @ViewBuilder
    private var snoozeMenu: some View {
        Menu {
            Button {
                snooze(to: QuickSnooze.plusOneHour())
            } label: {
                Label("بعد ساعة", systemImage: "hourglass")
            }
            .accessibilityLabel("تأجيل بعد ساعة")

            if let tonight = QuickSnooze.tonight8PM() {
                Button {
                    snooze(to: tonight)
                } label: {
                    Label("مساء اليوم (٨ م)", systemImage: "moon")
                }
                .accessibilityLabel("تأجيل إلى مساء اليوم، الساعة الثامنة مساءً")
            } else {
                Button {
                    snooze(to: QuickSnooze.next8PM())
                } label: {
                    Label("مساء الغد (٨ م)", systemImage: "moon")
                }
                .accessibilityLabel("تأجيل إلى مساء الغد، الساعة الثامنة مساءً")
            }

            Button {
                snooze(to: QuickSnooze.tomorrow9AM())
            } label: {
                Label("صباح الغد (٩ ص)", systemImage: "sun.max")
            }
            .accessibilityLabel("تأجيل إلى صباح الغد، الساعة التاسعة صباحًا")

            Divider()

            Button {
                snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
                Task { @MainActor in
                    snoozingCustom = true
                }
            } label: {
                Label("تاريخ مخصص...", systemImage: "calendar")
            }
            .accessibilityLabel("اختيار تاريخ ووقت مخصص")
        } label: {
            Label("تأجيل", systemImage: "clock.arrow.circlepath")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .musaidiTouchTarget(minHeight: 44)
        }
        .accessibilityLabel("تأجيل")
        .accessibilityHint("يعرض خيارات التأجيل السريع أو تحديد موعد مخصص")
    }

    @ViewBuilder
    private var editButton: some View {
        Button {
            editing = true
        } label: {
            Label("تعديل", systemImage: "pencil")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .musaidiTouchTarget(minHeight: 44)
        .accessibilityLabel("تعديل \(item.title)")
    }

    @ViewBuilder
    private var shareButton: some View {
        ShareLink(
            item: item.formattedMarkdown,
            subject: Text(item.title),
            message: Text(item.title)
        ) {
            Label("مشاركة", systemImage: "square.and.arrow.up")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .musaidiTouchTarget(minHeight: 44)
        }
        .accessibilityLabel("مشاركة \(item.title)")
        .accessibilityHint("مشاركة تفاصيل العنصر كنص منسق بصيغة Markdown")
    }

    @ViewBuilder
    private var deleteButton: some View {
        Button("حذف", systemImage: "trash", role: .destructive) {
            confirmingDelete = true
        }
        .labelStyle(.iconOnly)
        .musaidiTouchTarget(minSize: 44)
        .accessibilityLabel("حذف \(item.title)")
    }

    @ViewBuilder
    private var actionsSection: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                if item.kind == .reminder && item.completedAt == nil {
                    completeButton
                    snoozeMenu
                }
                editButton
                shareButton
                deleteButton
            }
        } else {
            ViewThatFits(in: .horizontal) {
                // Wide layout (iPad, Mac, landscape)
                HStack(spacing: 14) {
                    if item.kind == .reminder && item.completedAt == nil {
                        completeButton
                        snoozeMenu
                    }
                    editButton
                    shareButton
                    Spacer(minLength: 0)
                    deleteButton
                }

                // Compact layout (iPhone portrait)
                VStack(alignment: .leading, spacing: 8) {
                    if item.kind == .reminder && item.completedAt == nil {
                        HStack(spacing: 14) {
                            completeButton
                            snoozeMenu
                            Spacer(minLength: 0)
                        }
                    }
                    HStack(spacing: 14) {
                        editButton
                        shareButton
                        Spacer(minLength: 0)
                        deleteButton
                    }
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                onSelect?()
            } label: {
                ItemSummary(item: item)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if hasAudio {
                audioPlaybackSection
            }

            if let playbackError {
                Text(playbackError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            actionsSection
                .font(.subheadline)
                .buttonStyle(.borderless)
                .disabled(store.isBusy)
        }
        .onAppear {
            hasAudio = store.hasAudio(id: item.id)
        }
        .sheet(isPresented: $editing) { ItemEditor(id: item.id, draft: item.draft) }
        .sheet(isPresented: $snoozingCustom) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .environment(\.locale, Theme.locale)

                        Button("تأجيل التذكير") {
                            snooze(to: snoozeDate)
                            snoozingCustom = false
                        }
                        .frame(minHeight: 44)
                        .disabled(store.isBusy || snoozeDate <= Date())

                        if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                    }
                    .listRowBackground(Theme.surface)
                }
                .musaidiSheetStyle()
                .listRowSeparatorTint(Theme.border)
                .navigationTitle("تأجيل")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { snoozingCustom = false }.disabled(store.isSaving) } }
            }
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled(store.isSaving)
        }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if store.playback.isPlaying(id: item.id) {
                    store.playback.stop()
                }
                store.deleteCapture(id: item.id)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("سيُلغى إشعار التذكير ويُحذف التسجيل المحلي المرتبط به.") }
        .onDisappear {
            if store.playback.isPlaying(id: item.id) {
                store.playback.stop()
            }
        }
    }

    // MARK: - Audio Playback Section

    private var audioPlaybackSection: some View {
        HStack(spacing: 8) {
            // Play / Pause Button
            Button {
                togglePlayback()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.caption.bold())
                    Text(isPlaying ? "إيقاف الصوت" : "استماع للتسجيل")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(isPlaying ? Theme.warning : Theme.action)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    (isPlaying ? Theme.warning : Theme.action).opacity(0.12),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .musaidiTouchTarget(minHeight: 44)
            .accessibilityLabel(isPlaying ? "إيقاف التسجيل الصوتي" : "تشغيل التسجيل الصوتي")
            .accessibilityHint(isPlaying ? "يوقف تشغيل الصوت الحالي" : "يشغل التسجيل الصوتي المحفوظ لهذا العنصر")

            // Speed Control Menu & Cycle Button
            Menu {
                Picker("سرعة التشغيل", selection: Binding(
                    get: { store.playback.playbackRate },
                    set: { newRate in
                        store.playback.setRate(newRate)
                        Haptics.playSelection()
                        VoiceOverAnnouncement.broadcast(newRate.voiceOverLabel)
                    }
                )) {
                    ForEach(PlaybackRate.allCases) { rate in
                        Text(rate.label).tag(rate)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(store.playback.playbackRate.label)
                        .font(.caption.bold())
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
            } primaryAction: {
                let nextRate = store.playback.cycleRate()
                Haptics.playSelection()
                VoiceOverAnnouncement.broadcast(nextRate.voiceOverLabel)
            }
            .buttonStyle(.plain)
            .musaidiTouchTarget(minSize: 44)
            .accessibilityLabel("سرعة التشغيل: \(store.playback.playbackRate.label)")
            .accessibilityHint("اضغط للتبديل بين السرعات، أو اضغط مطولاً لاختيار سرعة محددة")

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func togglePlayback() {
        playbackError = nil
        do {
            if isPlaying {
                store.playback.stop()
                Haptics.playRecordStop()
                VoiceOverAnnouncement.broadcast("تم إيقاف الصوت")
            } else {
                let url = try store.audioURL(id: item.id)
                try store.playback.play(id: item.id, url: url)
                Haptics.playRecordStart()
                VoiceOverAnnouncement.broadcast("بدأ تشغيل التسجيل الصوتي بسرعة \(store.playback.playbackRate.label)")
            }
        } catch {
            playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)"
            Haptics.playWarning()
        }
    }

    private func snooze(to date: Date) {
        Haptics.playSelection()
        Task {
            var draft = item.draft
            draft.due = date
            await store.save(id: item.id, draft: draft)
        }
    }
}
