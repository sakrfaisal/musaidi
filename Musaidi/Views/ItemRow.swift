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
    @State private var playbackError: String?
    @State private var hasAudio = false
    private var isPlaying: Bool { store.playback.isPlaying(id: item.id) }
    private var canComplete: Bool { item.kind == .reminder && item.completedAt == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                if canComplete && !dynamicTypeSize.isAccessibilitySize { completeButton }
                Button { onSelect?() } label: {
                    ItemSummary(item: item, alertState: store.alertState(for: item), showsChevron: false).contentShape(Rectangle())
                }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize {
                    if canComplete { snoozeMenu }
                    moreMenu
                }
            }
            if dynamicTypeSize.isAccessibilitySize {
                HStack {
                    if canComplete { completeButton; snoozeMenu }
                    moreMenu
                    Spacer(minLength: 0)
                }
            }
            if isPlaying { audioPlaybackSection }
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Theme.danger) }
        }
        .padding(.vertical, 4)
        .onAppear { hasAudio = store.hasAudio(id: item.id) }
        .sheet(isPresented: $editing) { ItemEditor(id: item.id, draft: item.draft) }
        .sheet(isPresented: $snoozingCustom) { CustomSnoozeSheet(item: item) }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if isPlaying { store.playback.stop() }
                store.deleteCapture(id: item.id)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("سيُلغى تنبيه التذكير ويُحذف التسجيل عندما لا يرتبط بعناصر أخرى.") }
        .onDisappear { if isPlaying { store.playback.stop() } }
    }

    private var completeButton: some View {
        Button { store.complete(item) } label: {
            Image(systemName: "circle").font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.secondaryInk).frame(minWidth: 44, minHeight: 44)
        }.buttonStyle(.borderless).disabled(store.isSaving || store.isRestoring)
            .accessibilityLabel("إكمال \(item.title)")
    }

    private var moreMenu: some View {
        Menu {
            Button("تعديل", systemImage: "pencil") { editing = true }
            if hasAudio {
                Button(isPlaying ? "إيقاف الصوت" : "استماع للتسجيل", systemImage: isPlaying ? "stop.fill" : "play.fill") {
                    togglePlayback()
                }
                Picker("سرعة التشغيل", selection: Binding(
                    get: { store.playback.playbackRate },
                    set: { store.playback.setRate($0); Haptics.playSelection() }
                )) {
                    ForEach(PlaybackRate.allCases) { rate in Text(rate.label).tag(rate) }
                }
            }
            Button("حذف", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } label: {
            Image(systemName: "ellipsis").font(.body).foregroundStyle(Theme.secondaryInk)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.disabled(store.isBusy).accessibilityLabel("خيارات \(item.title)")
    }

    private var snoozeMenu: some View {
        Menu {
            Button("بعد ساعة", systemImage: "hourglass") { snooze(to: QuickSnooze.plusOneHour()) }
            if let tonight = QuickSnooze.tonight8PM() {
                Button("مساء اليوم (8 م)", systemImage: "moon") { snooze(to: tonight) }
            } else {
                Button("مساء الغد (8 م)", systemImage: "moon") { snooze(to: QuickSnooze.next8PM()) }
            }
            Button("صباح الغد (9 ص)", systemImage: "sun.max") { snooze(to: QuickSnooze.tomorrow9AM()) }
            Divider()
            Button("تاريخ مخصص…", systemImage: "calendar") { snoozingCustom = true }
        } label: {
            Image(systemName: "clock.arrow.circlepath").font(.body).foregroundStyle(Theme.action)
                .frame(minWidth: 44, minHeight: 44)
        }.disabled(store.isBusy).accessibilityLabel("تأجيل \(item.title)")
            .accessibilityHint("بعد ساعة أو مساءً أو صباح الغد أو موعد مخصص")
    }

    private var audioPlaybackSection: some View {
        HStack(spacing: 8) {
            Button(action: togglePlayback) {
                Label("إيقاف الصوت", systemImage: "stop.fill").font(.subheadline)
            }.musaidiTouchTarget(minHeight: 44)
            Menu {
                Picker("سرعة التشغيل", selection: Binding(
                    get: { store.playback.playbackRate }, set: { store.playback.setRate($0); Haptics.playSelection() }
                )) {
                    ForEach(PlaybackRate.allCases) { rate in Text(rate.label).tag(rate) }
                }
            } label: {
                Text(store.playback.playbackRate.label).font(.subheadline.monospacedDigit()).musaidiTouchTarget(minSize: 44)
            } primaryAction: {
                let rate = store.playback.cycleRate()
                Haptics.playSelection()
                VoiceOverAnnouncement.broadcast(rate.voiceOverLabel)
            }.accessibilityLabel("سرعة التشغيل: \(store.playback.playbackRate.label)")
            Spacer(minLength: 0)
        }.foregroundStyle(Theme.action).buttonStyle(.borderless)
    }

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
