import SwiftUI
import SwiftData
import AVFoundation
import MusaidiCore

struct PendingRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let capture: Capture
    @State private var editing = false
    @State private var reviewingGroup = false
    @State private var deleting = false
    @State private var playbackError: String?

    private var draft: ItemDraft? {
        guard capture.reviewReadError == nil else { return nil }
        if let draft = store.reviewDraft(capture.id) { return draft }
        if let item = try? store.item(capture.id) { return item.draft }
        guard let data = capture.proposalData, let proposal = try? Proposal.decode(data) else { return nil }
        return try? ProposalValidator.assess(proposal, projects: store.projectNames(), now: Date()).draft
    }

    private var actionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if capture.state == .processing || capture.state == .recording || (capture.state == .committing && store.isSaving) { ProgressView() }
                else { Image(systemName: capture.state == .rejected ? "exclamationmark.bubble" : "clock") }
                Text(capture.state.presentationTitle).font(.headline)
                Spacer()

                if capture.state == .rejected {
                    Button("إعادة المعالجة") { store.retry(capture) }
                }
            }.foregroundStyle(capture.state == .rejected ? Color.red : Theme.blue)
            Text(capture.text ?? "تسجيل صوتي · \(Theme.date(capture.createdAt))")
                .font(.subheadline).lineLimit(3)
                .textSelection(.enabled)
            if let readError = capture.reviewReadError {
                Text(readError).foregroundStyle(Theme.danger)
            }
            if let message = capture.message, !message.isEmpty {
                Text(message).font(.footnote).foregroundStyle(Theme.secondaryInk)
            }
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Theme.danger) }
            if let groupID = capture.groupID {
                Button("مراجعة المجموعة وحفظها") { reviewingGroup = true }
                    .sheet(isPresented: $reviewingGroup) { GroupReview(groupID: groupID) }
            }
            actionLayout {
                if capture.audioFilename != nil {
                    let isPlaying = store.playback.isPlaying(id: capture.id)
                    Button {
                        do {
                            playbackError = nil
                            if isPlaying {
                                store.playback.stop()
                                Haptics.playRecordStop()
                            } else if let filename = capture.audioFilename {
                                try store.playback.play(id: capture.id, url: AudioFiles.url(for: filename))
                                Haptics.playRecordStart()
                            }
                        } catch { playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)" }
                    } label: {
                        Label(isPlaying ? "إيقاف الصوت" : "استماع", systemImage: isPlaying ? "stop.circle" : "play.circle")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .musaidiTouchTarget(minHeight: 44)
                }
                if capture.state == .rejected {
                    Button {
                        deleting = true
                    } label: {
                        Label("استبعاد المحاولة", systemImage: "xmark.circle")
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                    .musaidiTouchTarget(minHeight: 44)
                    .accessibilityHint("يحذف هذه المحاولة المرفوضة من القائمة")
                } else if capture.state == .committing, let draft {
                    Button {
                        Task { await store.save(id: capture.id, draft: draft) }
                    } label: {
                        Label("إتمام الحفظ", systemImage: "checkmark.circle")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .musaidiTouchTarget(minHeight: 44)

                    Button {
                        editing = true
                    } label: {
                        Label("تعديل", systemImage: "pencil")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .review, draft != nil {
                    Button {
                        editing = true
                    } label: {
                        Label("مراجعة وإجابة", systemImage: "pencil.and.list.clipboard")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .queued || capture.state == .review {
                    Button {
                        store.retry(capture)
                    } label: {
                        Label("إعادة المعالجة", systemImage: "arrow.clockwise")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .musaidiTouchTarget(minHeight: 44)
                }
                Spacer(minLength: 0)
                if capture.state != .rejected {
                    Button("حذف", systemImage: "trash", role: .destructive) { deleting = true }
                        .labelStyle(.iconOnly)
                        .musaidiTouchTarget(minSize: 44)
                        .accessibilityLabel("حذف محاولة \(capture.text ?? Theme.date(capture.createdAt))")
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .disabled(store.isBusy || store.recorder.isRecording)
        }
        .sheet(isPresented: $editing) {
            if let draft { ItemEditor(id: capture.id, draft: draft, questions: capture.message) }
        }
        .confirmationDialog("حذف هذه المحاولة؟", isPresented: $deleting, titleVisibility: .visible) {
            Button("حذف المحاولة", role: .destructive) {
                if store.playback.isPlaying(id: capture.id) { store.playback.stop() }
                store.deleteCapture(id: capture.id)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("يُحذف التسجيل عند حذف آخر عنصر مرتبط به.") }
        .onDisappear { if store.playback.isPlaying(id: capture.id) { store.playback.stop() } }
    }
}

struct GroupReview: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID
    @State private var selected: Capture?
    @State private var playbackError: String?
    @Query(sort: \Capture.createdAt) private var captures: [Capture]
    private var members: [Capture] { captures.filter { $0.groupID == groupID } }
    private var source: Capture? { members.first }
    private var ready: [Capture] {
        members.filter { capture in
            guard capture.state != .saved, capture.reviewReadError == nil, let data = capture.proposalData,
                  let proposal = try? Proposal.decode(data), proposal.question == nil else { return false }
            return store.reviewDraft(capture.id) != nil
        }
    }

    var body: some View {
        Group {
            if let selected, selected.reviewReadError == nil, let draft = store.reviewDraft(selected.id) {
                ItemEditor(id: selected.id, draft: draft, questions: selected.message, onClose: { self.selected = nil })
            } else {
                reviewBody
            }
        }.tint(Theme.action)
            .onDisappear { if let source, store.playback.isPlaying(id: source.id) { store.playback.stop() } }
    }

    private var reviewBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("عناصر من مصدر واحد. راجع النوع والمشروع والموعد قبل الحفظ.")
                        .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                    if members.isEmpty {
                        EmptyState(title: "لا عناصر في هذه المراجعة", message: "يمكنك إغلاق المراجعة والعودة إلى الالتقاط.", symbol: "checkmark.circle")
                    }
                    ForEach(members) { capture in captureCard(capture) }
                    sourceDisclosure
                    if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Theme.danger) }
                    if let error = store.errorMessage { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
                }.padding(24)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    Button {
                        Task {
                            for capture in ready {
                                if let draft = store.reviewDraft(capture.id) { _ = await store.save(id: capture.id, draft: draft) }
                            }
                        }
                    } label: {
                        HStack {
                            if store.isSaving { ProgressView().tint(Theme.onAction) }
                            Text(store.isSaving ? "جارٍ إتمام الحفظ…" : "حفظ العناصر الجاهزة")
                        }
                    }.buttonStyle(MusaidiPrimaryButtonStyle()).disabled(store.isBusy || ready.isEmpty)
                    Text("تبقى العناصر التي تحتاج توضيحاً أو تعثر حفظها للمراجعة.")
                        .font(.caption).foregroundStyle(Theme.secondaryInk).multilineTextAlignment(.center)
                }.padding(.horizontal, 20).padding(.vertical, 12).background(Theme.background)
            }
            .navigationTitle("مراجعة النتائج").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar { Button("إغلاق") { dismiss() }.disabled(store.isBusy) }
        }
    }

    private func captureCard(_ capture: Capture) -> some View {
        let draft = store.reviewDraft(capture.id)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                store.playback.stop()
                selected = capture
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: capture.state == .saved ? "checkmark.circle.fill" : (draft?.kind.symbol ?? "text.badge.checkmark"))
                            .foregroundStyle(capture.state == .saved ? Theme.success : Theme.action)
                        Text(draft?.title ?? "عنصر يحتاج مراجعتك").font(.headline).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(Theme.secondaryInk)
                    }
                    if let draft {
                        Text([draft.kind.label, draft.project].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                        if let due = draft.due {
                            Label(Theme.date(due), systemImage: draft.alertType == .alarm ? "alarm" : "calendar")
                                .font(.subheadline).foregroundStyle(Theme.action)
                        }
                    }
                    if let readError = capture.reviewReadError { Text(readError).foregroundStyle(Theme.danger) }
                    Text(capture.state.presentationTitle).font(.caption)
                        .foregroundStyle(capture.state == .saved ? Theme.success : Theme.secondaryInk)
                    if let message = capture.message, !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(Theme.warning)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(capture.state == .saved || store.isBusy)
            if capture.state != .saved { CaptureSourceTools(capture: capture) }
        }.musaidiCard()
    }

    private var sourceDisclosure: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                if let source {
                    Text(source.text ?? store.reviewDraft(source.id)?.transcript ?? "تسجيل صوتي")
                        .font(.body).foregroundStyle(Theme.ink).textSelection(.enabled)
                    if let filename = source.audioFilename {
                        Button {
                            do {
                                playbackError = nil
                                if store.playback.isPlaying(id: source.id) { store.playback.stop() }
                                else { try store.playback.play(id: source.id, url: AudioFiles.url(for: filename)) }
                            } catch { playbackError = error.localizedDescription }
                        } label: {
                            Label(store.playback.isPlaying(id: source.id) ? "إيقاف الصوت" : "استماع للمصدر",
                                  systemImage: store.playback.isPlaying(id: source.id) ? "stop.fill" : "play.fill")
                        }.musaidiTouchTarget(minHeight: 44)
                    }
                }
            }.padding(.top, 12)
        } label: {
            Label("المصدر الأصلي", systemImage: "quote.bubble").font(.subheadline).foregroundStyle(Theme.secondaryInk)
        }
    }
}

/// Shared source actions remain reachable from both individual and grouped review.
struct CaptureSourceTools: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let capture: Capture
    var onDelete: () -> Void = {}
    @State private var deleting = false
    @State private var playbackError: String?
    private var isPlaying: Bool { store.playback.isPlaying(id: capture.id) }
    private var canRetry: Bool {
        capture.state == .queued || capture.state == .rejected || (capture.state == .review && store.reviewDraft(capture.id) == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if let filename = capture.audioFilename {
                    Button {
                        do {
                            playbackError = nil
                            if isPlaying { store.playback.stop() }
                            else { try store.playback.play(id: capture.id, url: AudioFiles.url(for: filename)) }
                        } catch { playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)" }
                    } label: {
                        Label(isPlaying ? "إيقاف الصوت" : "استماع للمصدر", systemImage: isPlaying ? "stop.fill" : "play.fill")
                    }.musaidiTouchTarget(minHeight: 44)
                }
                if canRetry {
                    Button("إعادة المعالجة", systemImage: "arrow.clockwise") { store.retry(capture) }
                        .musaidiTouchTarget(minHeight: 44)
                }
                Spacer(minLength: 0)
                Button("حذف المحاولة", systemImage: "trash", role: .destructive) { deleting = true }
                    .labelStyle(.iconOnly).musaidiTouchTarget(minSize: 44)
            }.font(.subheadline).buttonStyle(.borderless).disabled(store.isBusy || store.recorder.isRecording)
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Theme.danger) }
        }
        .confirmationDialog("حذف هذه المحاولة؟", isPresented: $deleting, titleVisibility: .visible) {
            Button("حذف المحاولة", role: .destructive) {
                if isPlaying { store.playback.stop() }
                if store.deleteCapture(id: capture.id) { onDelete() }
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("تُحذف التسجيلات التي لم تعد مرتبطة بعناصر أخرى.") }
        .onDisappear { if isPlaying { store.playback.stop() } }
    }
}
