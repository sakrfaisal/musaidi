import SwiftUI
import SwiftData
import MusaidiCore

struct ItemDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    @Bindable var item: SavedItem

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var snoozingCustom = false
    @State private var hasAudio = false
    @State private var audioDuration: TimeInterval = 0
    @State private var isScrubbing = false
    @State private var scrubbedTime: TimeInterval = 0
    @State private var playbackError: String?

    private var isPlaying: Bool {
        store.playback.isPlaying(id: item.id)
    }

    private var isActiveAudio: Bool {
        store.playback.isActive(id: item.id)
    }

    private var isPausedAudio: Bool {
        isActiveAudio && store.playback.isPaused
    }

    private var effectiveDuration: TimeInterval {
        (isActiveAudio && store.playback.duration > 0) ? store.playback.duration : audioDuration
    }

    private var displayedTime: TimeInterval {
        isScrubbing ? scrubbedTime : (isActiveAudio ? store.playback.currentTime : 0)
    }

    private var canComplete: Bool {
        item.kind == .reminder && item.completedAt == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header: Title & Badges
                headerSection

                if canComplete {
                    reminderActionsSection
                }

                // Audio Player Section (if has recorded audio)
                if hasAudio {
                    audioSection
                }

                if let playbackError {
                    Text(playbackError)
                        .font(.footnote)
                        .foregroundStyle(Theme.danger)
                }

                // Structured Content / Checklist Section (المحتوى المنظم والمرتب)
                ContentActions(item: item)
                structuredContentSection

                // Original Speech Transcript Section (النص الأصلي المنطوق)
                originalTranscriptSection

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(item.kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        editing = true
                    } label: {
                        Label("تعديل", systemImage: "pencil")
                    }

                    ShareLink(
                        item: item.formattedMarkdown,
                        subject: Text(item.title),
                        message: Text(item.title)
                    ) {
                        Label("مشاركة كـ Markdown", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        UIPasteboard.general.string = item.formattedMarkdown
                        Haptics.playSelection()
                    } label: {
                        Label("نسخ المحتوى كـ Markdown", systemImage: "doc.on.doc")
                    }

                    Divider()

                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label("حذف", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Theme.action)
                        .musaidiTouchTarget(minSize: 44)
                }
            }

            ToolbarItem(placement: .cancellationAction) {
                Button("إغلاق") {
                    dismiss()
                }
            }
        }
        .onAppear {
            hasAudio = store.hasAudio(id: item.id)
            if hasAudio {
                audioDuration = (try? store.audioURL(id: item.id)).flatMap(AudioFiles.duration(of:)) ?? 0
            }
        }
        .sheet(isPresented: $editing) {
            ItemEditor(id: item.id, draft: item.draft)
        }
        .sheet(isPresented: $snoozingCustom) {
            CustomSnoozeSheet(item: item)
        }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if store.playback.isActive(id: item.id) {
                    store.playback.stop()
                }
                store.deleteCapture(id: item.id)
                dismiss()
            }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("سيُحذف العنصر نهائيًا والتسجيل الصوتي المرتبط به.")
        }
        .onDisappear {
            if store.playback.isActive(id: item.id) {
                store.playback.stop()
            }
        }
    }

    // MARK: - Header Section

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let project = item.project, !project.isEmpty {
                Label(project, systemImage: "folder").font(.subheadline).foregroundStyle(Theme.action)
            }
            Text(item.title).font(.title.weight(.semibold)).foregroundStyle(Theme.ink)
                .strikethrough(item.completedAt != nil).frame(maxWidth: .infinity, alignment: .leading)
            if let due = item.due {
                Label(Theme.date(due), systemImage: item.alertType == .alarm ? "alarm" : "bell")
                    .font(.subheadline).foregroundStyle(due < Date() && item.completedAt == nil ? Theme.warning : Theme.secondaryInk)
            }
            if item.completedAt != nil {
                Label("مكتمل", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.success)
            }
            if let state = store.alertState(for: item), let presentation = state.issuePresentation {
                Label(presentation.text, systemImage: presentation.symbol)
                    .font(.subheadline)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(Theme.date(item.createdAt)).font(.caption).foregroundStyle(Theme.secondaryInk)
        }.padding(.vertical, 4)
    }

    // MARK: - Reminder Quick Actions

    private var reminderActionsSection: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button {
                store.complete(item)
            } label: {
                Label("إتمام التذكير", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.onAction)
                    .musaidiTouchTarget(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.action)
            .disabled(store.isStartingRecording || store.isAssisting || store.isFinishingRecording)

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
                Label("تأجيل", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.action)
                    .musaidiTouchTarget(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(Theme.action)
            .disabled(store.isStartingRecording || store.isAssisting || store.isFinishingRecording)
        }
    }

    // MARK: - Audio Playback Section

    private var audioSection: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                Button(action: togglePlayback) {
                    Label(
                        isPlaying ? "إيقاف مؤقت" : (isPausedAudio ? "متابعة الصوت" : "استماع للمصدر"),
                        systemImage: isPlaying ? "pause.fill" : "play.fill"
                    )
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.action)
                    .musaidiTouchTarget(minHeight: 44)
                }.buttonStyle(.plain)
                Spacer(minLength: 0)
                Menu {
                    Picker("سرعة التشغيل", selection: Binding(
                        get: { store.playback.playbackRate },
                        set: { store.playback.setRate($0); Haptics.playSelection() }
                    )) {
                        ForEach(PlaybackRate.allCases) { rate in Text(rate.label).tag(rate) }
                    }
                } label: {
                    Label(store.playback.playbackRate.label, systemImage: "chevron.up.chevron.down")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink)
                        .musaidiTouchTarget(minSize: 44)
                } primaryAction: {
                    let rate = store.playback.cycleRate()
                    Haptics.playSelection()
                    VoiceOverAnnouncement.broadcast(rate.voiceOverLabel)
                }.accessibilityLabel("سرعة التشغيل: \(store.playback.playbackRate.label)")
            }

            if effectiveDuration > 0 {
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { displayedTime },
                            set: { scrubbedTime = $0 }
                        ),
                        in: 0...effectiveDuration,
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbing = true
                                scrubbedTime = displayedTime
                            } else {
                                isScrubbing = false
                                seekAudio(to: scrubbedTime)
                            }
                        }
                    )
                    .tint(Theme.action)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel("موضع التشغيل")
                    .accessibilityValue("\(BackupExporter.formatDuration(displayedTime)) من \(BackupExporter.formatDuration(effectiveDuration))")

                    HStack {
                        Text(BackupExporter.formatDuration(displayedTime))
                        Spacer(minLength: 0)
                        Text(BackupExporter.formatDuration(effectiveDuration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.secondaryInk)
                    .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Structured Content Section

    private var structuredContentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("المحتوى المرتّب", systemImage: "checklist")
                    .font(.headline)
                    .foregroundStyle(Theme.action)

                Spacer()

                Button {
                    editing = true
                } label: {
                    Label("تعديل", systemImage: "pencil")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.action)
                        .musaidiTouchTarget(minHeight: 44)
                }
            }

            if let notes = item.displayNotes, !notes.isEmpty {
                MarkdownContent(notes: notes) { index in store.toggleChecklist(item, line: index) }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 8) {
                    Text("لا توجد قائمة تفاصيل مرتبة لهذا العنصر بعد.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryInk)

                    Button {
                        editing = true
                    } label: {
                        Text("إضافة قائمة مهام أو تفاصيل")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.action)
                    }
                    .padding(.top, 4)
                }
                .padding(22)
                .frame(maxWidth: .infinity)
                .background(Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    // MARK: - Original Verbatim Transcript Section

    private var originalTranscriptSection: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.transcript).font(.body).foregroundStyle(Theme.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    UIPasteboard.general.string = item.transcript
                    Haptics.playSelection()
                } label: {
                    Label("نسخ النص الأصلي", systemImage: "doc.on.doc").font(.subheadline)
                }.musaidiTouchTarget(minHeight: 44)
            }.padding(.top, 12)
        } label: {
            Label(hasAudio ? "المصدر الأصلي · تسجيل صوتي" : "المصدر الأصلي · نص مكتوب", systemImage: "quote.bubble")
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.secondaryInk)
        }
        .padding(.top, 16)
    }

    // MARK: - Audio Playback Helpers

    private func togglePlayback() {
        playbackError = nil
        do {
            if isPlaying {
                store.playback.pause()
                Haptics.playRecordStop()
            } else if isPausedAudio {
                store.playback.resume()
                Haptics.playRecordStart()
            } else {
                let url = try store.audioURL(id: item.id)
                try store.playback.play(id: item.id, url: url)
                Haptics.playRecordStart()
            }
        } catch {
            playbackError = "تعذّر تشغيل الصوت: \(error.localizedDescription)"
        }
    }

    private func seekAudio(to time: TimeInterval) {
        playbackError = nil
        do {
            if isActiveAudio {
                store.playback.seek(to: time)
            } else {
                let url = try store.audioURL(id: item.id)
                try store.playback.play(id: item.id, url: url)
                store.playback.seek(to: time)
            }
        } catch {
            playbackError = "تعذّر تشغيل الصوت: \(error.localizedDescription)"
        }
    }

    private func snooze(to date: Date) {
        Haptics.playSelection()
        Task {
            await store.snooze(id: item.id, to: date)
        }
    }
}


struct MarkdownContent: View {
    let notes: String
    var onToggle: ((Int) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(notes.components(separatedBy: .newlines).enumerated()), id: \.offset) { index, line in
                let indent = line.prefix(while: { $0.isWhitespace }).count
                Group {
                    switch MarkdownBlock.parse(line) {
                    case .check(let text, let checked):
                        let row = HStack(alignment: .top) {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                            Text(text).strikethrough(checked).frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(minHeight: 44).accessibilityValue(checked ? "مكتمل" : "غير مكتمل")
                        if let onToggle { Button { onToggle(index) } label: { row }.buttonStyle(.plain) }
                        else { row }
                    case .heading(let text): Text(text).font(.headline)
                    case .bullet(let text): Text("• " + text)
                    case .numbered(let text): Text(text)
                    case .paragraph(let text):
                        if !text.isEmpty { Text(text).textSelection(.enabled) }
                    }
                }.padding(.leading, CGFloat(min(indent, 12)) * 5)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ContentActions: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    @Bindable var item: SavedItem
    @State private var showing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button("تحسين الصياغة", systemImage: "sparkles") {
                    showing = true
                    Task { await store.startContentEdit(item, voice: false) }
                }
                Button("تعديل بالصوت", systemImage: "mic") {
                    showing = true
                    Task { await store.startContentEdit(item, voice: true) }
                }
            }.buttonStyle(.bordered).controlSize(.large).disabled(store.isBusy || store.recorder.isRecording)
            if item.editData != nil {
                Button("متابعة مسودة التعديل") { showing = true }
            }
        }
        .tint(Theme.action)
        .sheet(isPresented: $showing) { ContentEditPreview(item: item) }
    }
}

struct ContentEditPreview: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Bindable var item: SavedItem
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if store.recorder.isRecording {
                        AudioWaveformVisualizer(recorder: store.recorder).frame(height: 90)
                        Text("جارٍ تسجيل أمر التعديل…").font(.headline)

                    } else if store.isAssisting { ProgressView("جارٍ إعداد المعاينة…") }
                    if let session = store.contentSession(item) {
                        if let edit = session.candidate {
                            DisclosureGroup("قبل التعديل") {
                                Text(session.baseline.title)
                                MarkdownContent(notes: session.baseline.notes ?? session.baseline.transcript)
                            }
                            Divider()
                            Text("التعديل المقترح").font(.headline)
                            Text(edit.title).font(.title2)
                            MarkdownContent(notes: edit.notes)
                            // Show changed lines separately so additions/removals are identifiable without color.
                            let old = (session.baseline.notes ?? session.baseline.transcript).components(separatedBy: .newlines)
                            let new = edit.notes.components(separatedBy: .newlines)
                            ForEach(Array(new.difference(from: old)), id: \.self) { change in
                                switch change {
                                case .insert(_, let line, _): Text("+ " + line).foregroundStyle(Theme.success)
                                case .remove(_, let line, _): Text("− " + line).foregroundStyle(Theme.danger)
                                }
                            }
                        }
                        if let error = session.error { Text(error).foregroundStyle(Theme.danger) }
                    } else if item.editData != nil {
                        Text("تعذّرت قراءة مسودة التعديل. ما زالت محفوظة.").foregroundStyle(Theme.danger)
                    }
                    if let error = store.errorMessage { Text(error).foregroundStyle(Theme.danger) }
                }.padding(20)
            }
            .background(Theme.background)
            .navigationTitle("معاينة التعديل")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider().overlay(Theme.border)
                    VStack(spacing: 10) {
                        if store.recorder.isRecording {
                            HStack(spacing: 12) {
                                Button("إيقاف وإرسال", systemImage: "stop.fill") { store.recorder.stop() }
                                    .buttonStyle(MusaidiPrimaryButtonStyle())
                                Button("إلغاء", role: .cancel) { store.recorder.stop(.cancelled) }
                                    .buttonStyle(.bordered)
                                    .tint(Theme.secondaryInk)
                                    .musaidiTouchTarget(minHeight: 44)
                            }
                        } else if store.contentSession(item)?.candidate != nil {
                            let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                            layout {
                                Button("قبول") { Task { if await store.acceptContentEdit(item) { dismiss() } } }
                                    .buttonStyle(MusaidiPrimaryButtonStyle())
                                Button("رفض", role: .destructive) { store.rejectContentEdit(item); dismiss() }
                                Button("تنقيح", systemImage: "mic") { Task { await store.startContentEdit(item, voice: true) } }
                            }.disabled(store.isBusy)
                        } else if !store.isAssisting, store.contentSession(item) != nil {
                            Button("إعادة المحاولة") { Task { await store.processContentEdit(item) } }
                            Button("رفض", role: .destructive) { store.rejectContentEdit(item); dismiss() }
                        }
                    }
                    .buttonStyle(.bordered)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background)
                }
            }
            .toolbar { Button("إغلاق") { dismiss() }.disabled(store.recorder.isRecording || store.isAssisting) }
            .interactiveDismissDisabled(store.recorder.isRecording || store.isAssisting)
        }.tint(Theme.action)
    }
}
