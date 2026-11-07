import SwiftUI
import SwiftData
import MusaidiCore

struct ItemDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Bindable var item: SavedItem

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var hasAudio = false
    @State private var playbackError: String?

    private var isPlaying: Bool {
        store.playback.isPlaying(id: item.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header: Title & Badges
                headerSection

                // Audio Player Section (if has recorded audio)
                if hasAudio {
                    audioSection
                }

                if let playbackError {
                    Text(playbackError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                // Structured Content / Checklist Section (المحتوى المنظم والمرتب)
                ContentActions(item: item)
                structuredContentSection

                // Original Speech Transcript Section (النص الأصلي المنطوق)
                originalTranscriptSection

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(item.kind.label)
        .navigationBarTitleDisplayMode(.inline)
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
        }
        .sheet(isPresented: $editing) {
            ItemEditor(id: item.id, draft: item.draft)
        }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if store.playback.isPlaying(id: item.id) {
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
            if store.playback.isPlaying(id: item.id) {
                store.playback.stop()
            }
        }
    }

    // MARK: - Header Section

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.title)
                .font(.title2.bold())
                .foregroundStyle(Theme.ink)
                .strikethrough(item.completedAt != nil)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Badges row
            HStack(spacing: 8) {
                Label(item.kind.label, systemImage: item.kind.symbol)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.blue.opacity(0.12), in: Capsule())
                    .foregroundStyle(Theme.blue)

                if let project = item.project, !project.isEmpty {
                    Label(project, systemImage: "folder")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.action.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.action)
                }

                if let due = item.due {
                    Label(Theme.date(due), systemImage: "clock")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background((due < Date() && item.completedAt == nil ? Theme.warning : Theme.action).opacity(0.12), in: Capsule())
                        .foregroundStyle(due < Date() && item.completedAt == nil ? Theme.warning : Theme.action)
                }

                if item.completedAt != nil {
                    Label("مكتمل", systemImage: "checkmark.circle.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.success.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.success)
                }

                Spacer()
            }

            Text(Theme.date(item.createdAt))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Audio Playback Section

    private var audioSection: some View {
        HStack(spacing: 12) {
            Button {
                togglePlayback()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.caption.bold())
                    Text(isPlaying ? "إيقاف الصوت" : "استماع للتسجيل الأصلي")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(isPlaying ? Theme.warning : Theme.action)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background((isPlaying ? Theme.warning : Theme.action).opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .musaidiTouchTarget(minHeight: 44)

            Menu {
                Picker("سرعة التشغيل", selection: Binding(
                    get: { store.playback.playbackRate },
                    set: { newRate in
                        store.playback.setRate(newRate)
                        Haptics.playSelection()
                    }
                )) {
                    ForEach(PlaybackRate.allCases) { rate in
                        Text(rate.label).tag(rate)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                    Text(store.playback.playbackRate.label)
                        .font(.caption.bold())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.border.opacity(0.4), in: Capsule())
                .foregroundStyle(Theme.ink)
            }
            .musaidiTouchTarget(minHeight: 44)

            Spacer()
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Theme.border, lineWidth: 0.5)
        }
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
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.action)
                }
            }

            if let notes = item.displayNotes, !notes.isEmpty {
                MarkdownContent(notes: notes) { index in store.toggleChecklist(item, line: index) }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else {
                VStack(spacing: 8) {
                    Text("لا توجد قائمة تفاصيل مرتبة لهذا العنصر بعد.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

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
        VStack(alignment: .leading, spacing: 10) {
            Label("النص الأصلي (التفريغ الصوتي)", systemImage: "quote.bubble")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text(item.transcript)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack {
                    Spacer()
                    Button {
                        UIPasteboard.general.string = item.transcript
                        Haptics.playSelection()
                    } label: {
                        Label("نسخ النص الأصلي", systemImage: "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(Theme.action)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Theme.border.opacity(0.7), lineWidth: 0.5)
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Audio Playback Helpers

    private func togglePlayback() {
        playbackError = nil
        do {
            if isPlaying {
                store.playback.stop()
                Haptics.playRecordStop()
            } else {
                let url = try store.audioURL(id: item.id)
                try store.playback.play(id: item.id, url: url)
                Haptics.playRecordStart()
            }
        } catch {
            playbackError = "تعذّر تشغيل الصوت: \(error.localizedDescription)"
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
    @Environment(AppStore.self) private var store
    @Bindable var item: SavedItem
    @State private var showing = false
    var body: some View {
        VStack {
            HStack {
                Button("تحسين الصياغة", systemImage: "sparkles") {
                    showing = true
                    Task { await store.startContentEdit(item, voice: false) }
                }
                Button("تعديل بالصوت", systemImage: "mic") {
                    showing = true
                    Task { await store.startContentEdit(item, voice: true) }
                }
            }.buttonStyle(.bordered).disabled(store.isBusy || store.recorder.isRecording)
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
                        Text("جارٍ تسجيل أمر التعديل…")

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
                                case .insert(_, let line, _): Text("+ " + line).foregroundStyle(.green)
                                case .remove(_, let line, _): Text("− " + line).foregroundStyle(.red)
                                }
                            }
                        }
                        if let error = session.error { Text(error).foregroundStyle(.red) }
                    }
                    if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                }.padding(20)
            }
            .background(Theme.background)
            .navigationTitle("معاينة التعديل")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack {
                    if store.recorder.isRecording {
                        Button("إيقاف وإرسال", systemImage: "stop.circle") { store.recorder.stop() }
                    } else if store.contentSession(item)?.candidate != nil {
                        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                        layout {
                            Button("قبول") { Task { if await store.acceptContentEdit(item) { dismiss() } } }
                            Button("رفض", role: .destructive) { store.rejectContentEdit(item); dismiss() }
                            Button("تنقيح", systemImage: "mic") { Task { await store.startContentEdit(item, voice: true) } }
                        }.disabled(store.isBusy)
                    } else if !store.isAssisting {
                        Button("إعادة المحاولة") { Task { await store.processContentEdit(item) } }
                        Button("رفض", role: .destructive) { store.rejectContentEdit(item); dismiss() }
                    }
                }.buttonStyle(.bordered).padding(12).frame(maxWidth: .infinity).background(.regularMaterial)
            }
            .toolbar { Button("إغلاق") { dismiss() }.disabled(store.recorder.isRecording || store.isAssisting) }
            .interactiveDismissDisabled(store.recorder.isRecording || store.isAssisting)
        }.tint(Theme.action)
    }
}
