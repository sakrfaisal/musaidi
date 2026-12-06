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
            }.foregroundStyle(capture.state == .rejected ? Theme.danger : Theme.action)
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
    @State private var summary: GroupSaveResult?
    @Query(sort: \Capture.createdAt) private var captures: [Capture]
    private var members: [Capture] { captures.filter { $0.groupID == groupID } }
    private var source: Capture? { members.first }

    var body: some View {
        Group {
            if let selected, selected.reviewReadError == nil, let draft = store.reviewDraft(selected.id) {
                ItemEditor(id: selected.id, draft: draft, questions: selected.message, onClose: { self.selected = nil })
            } else {
                reviewBody
            }
        }
        .tint(Theme.action)
        .onDisappear { if let source, store.playback.isPlaying(id: source.id) { store.playback.stop() } }
    }

    private var reviewBody: some View {
        let groupMembers = members
        let projects = (try? store.projectNames()) ?? []
        let now = Date()
        let draftsByID = Dictionary(uniqueKeysWithValues: groupMembers.compactMap { member -> (UUID, ItemDraft)? in
            guard let data = member.reviewDraftData,
                  let draft = try? JSONDecoder().decode(ItemDraft.self, from: data) else { return nil }
            return (member.id, draft)
        })
        let readinessByID = Dictionary(uniqueKeysWithValues: groupMembers.map { member in
            (member.id, store.reviewReadiness(member, projects: projects, now: now))
        })
        let readyCount = groupMembers.reduce(0) { count, member in
            count + (readinessByID[member.id]?.isReady == true ? 1 : 0)
        }

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("عناصر من مصدر واحد. راجع النوع والمشروع والموعد قبل الحفظ.")
                        .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                    if let summary {
                        summaryCard(summary, members: groupMembers, draftsByID: draftsByID, hasReadyMembers: readyCount > 0)
                    }
                    if groupMembers.isEmpty {
                        EmptyState(title: "لا عناصر في هذه المراجعة", message: "يمكنك إغلاق المراجعة والعودة إلى الالتقاط.", symbol: "checkmark.circle")
                    }
                    ForEach(groupMembers) { capture in
                        captureCard(capture, draft: draftsByID[capture.id], readiness: readinessByID[capture.id])
                    }
                    sourceDisclosure
                    if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Theme.danger) }
                    if summary == nil, let error = store.errorMessage {
                        Text(error).font(.subheadline).foregroundStyle(Theme.danger)
                    }
                }.padding(24)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    Button {
                        Task {
                            summary = await store.saveReady(inGroup: groupID)
                        }
                    } label: {
                        HStack {
                            if store.isSaving { ProgressView().tint(Theme.onAction) }
                            Text(store.isSaving
                                 ? "جارٍ إتمام الحفظ…"
                                 : "حفظ العناصر الجاهزة (\(readyCount))")
                        }
                    }.buttonStyle(MusaidiPrimaryButtonStyle()).disabled(store.isBusy || readyCount == 0)
                    Text("تبقى العناصر التي تحتاج توضيحاً أو تعثر حفظها للمراجعة، ويظهر سبب كل واحدة.")
                        .font(.caption).foregroundStyle(Theme.secondaryInk).multilineTextAlignment(.center)
                }.padding(.horizontal, 20).padding(.vertical, 12).background(Theme.background)
            }
            .navigationTitle("مراجعة النتائج").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar { Button("إغلاق") { dismiss() }.disabled(store.isBusy) }
        }
    }

    private func captureCard(_ capture: Capture, draft: ItemDraft?, readiness: ReviewReadiness?) -> some View {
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
                    if capture.state == .saved {
                        Label("تم الحفظ", systemImage: "checkmark.circle.fill")
                            .font(.caption).foregroundStyle(Theme.success)
                    } else if let reason = readiness?.reason {
                        Text(reason).font(.footnote).foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let message = capture.message?.trimmed, !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Label("جاهز للحفظ", systemImage: "checkmark.circle")
                            .font(.caption).foregroundStyle(Theme.success)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(capture.state == .saved || store.isBusy)
            if capture.state != .saved { CaptureSourceTools(capture: capture) }
        }.musaidiCard()
    }

    private func summaryCard(_ result: GroupSaveResult, members groupMembers: [Capture],
                             draftsByID: [UUID: ItemDraft], hasReadyMembers: Bool) -> some View {
        let remaining = result.remaining
        let title = remaining.isEmpty
            ? "حُفظ \(result.savedCount) · اكتملت المراجعة"
            : "حُفظ \(result.savedCount) · بقي \(remaining.count)"
        return VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: remaining.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(remaining.isEmpty ? Theme.success : Theme.warning)
            ForEach(groupMembers.filter { remaining[$0.id] != nil }) { capture in
                VStack(alignment: .leading, spacing: 2) {
                    Text(draftsByID[capture.id]?.title ?? capture.text ?? "عنصر")
                        .font(.footnote.weight(.medium)).foregroundStyle(Theme.ink)
                    Text(remaining[capture.id] ?? "").font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !remaining.isEmpty, hasReadyMembers {
                Button("إعادة محاولة المتبقي", systemImage: "arrow.clockwise") {
                    Task { summary = await store.saveReady(inGroup: groupID) }
                }
                .font(.subheadline).musaidiTouchTarget(minHeight: 44)
                .disabled(store.isBusy)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).musaidiCard()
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
