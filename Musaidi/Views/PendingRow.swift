import SwiftUI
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
                Text(capture.state.label).font(.headline)
                Spacer()

                if capture.state == .rejected {
                    Button("إعادة المعالجة") { store.retry(capture) }
                    Button {
                        dismissRejectedCapture()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .musaidiTouchTarget(minSize: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("استبعاد المحاولة المرفوضة")
                }
            }.foregroundStyle(capture.state == .rejected ? Color.red : Theme.blue)
            Text(capture.text ?? "تسجيل صوتي · \(Theme.date(capture.createdAt))")
                .font(.subheadline).lineLimit(3)
                .textSelection(.enabled)
            if let message = capture.message, !message.isEmpty {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(.red) }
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
                        dismissRejectedCapture()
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
            Button("حذف المحاولة والتسجيل", role: .destructive) {
                if store.playback.isPlaying(id: capture.id) { store.playback.stop() }
                store.deleteCapture(id: capture.id)
            }
            Button("إلغاء", role: .cancel) {}
        }
        .onDisappear { if store.playback.isPlaying(id: capture.id) { store.playback.stop() } }
    }

    private func dismissRejectedCapture() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            store.deleteCapture(id: capture.id)
        }
        Haptics.playSelection()
        VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")
    }
}


struct GroupReview: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID
    @State private var selected: Capture?
    private var members: [Capture] { ((try? store.captures()) ?? []).filter { $0.groupID == groupID } }
    var body: some View {
        NavigationStack {
            List {
                Text("راجع العناصر ومواعيدها. سيُحفظ كل تذكير بإشعاره، وتبقى المحاولات المتعثرة لإتمامها.")
                ForEach(members) { capture in
                    Button {
                        selected = capture
                    } label: {
                        VStack(alignment: .leading) {
                            Text(store.reviewDraft(capture.id)?.title ?? "مراجعة")
                            Text(capture.state.label).font(.caption)
                            if let message = capture.message { Text(message).font(.footnote) }
                        }
                    }.disabled(capture.state == .saved || store.isBusy)
                }
                Button("حفظ العناصر الجاهزة") {
                    Task {
                        for capture in members where capture.state != .saved {
                            if let data = capture.proposalData,
                               let proposal = try? Proposal.decode(data), proposal.question == nil,
                               let draft = store.reviewDraft(capture.id) {
                                _ = await store.save(id: capture.id, draft: draft)
                            }
                        }
                    }
                }.disabled(store.isBusy)
                if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("مراجعة المجموعة")
            .toolbar { Button("إغلاق") { dismiss() }.disabled(store.isBusy) }
            .sheet(item: $selected) { capture in
                if let draft = store.reviewDraft(capture.id) {
                    ItemEditor(id: capture.id, draft: draft, questions: capture.message)
                }
            }
        }.tint(Theme.action)
    }
}
