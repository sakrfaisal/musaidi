import SwiftUI
import SwiftData
import UIKit
import MusaidiCore

struct HomeView: View {
    private enum Destination: Identifiable {
        case item(SavedItem)
        case edit(UUID, ItemDraft)
        case capture(Capture)
        var id: String {
            switch self {
            case .item(let item): return "item-\(item.id)"
            case .edit(let id, _): return "edit-\(id)"
            case .capture(let capture): return "capture-\(capture.id)"
            }
        }
    }
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \SavedItem.createdAt, order: .reverse) private var items: [SavedItem]
    @Query(sort: \Capture.createdAt, order: .reverse) private var captures: [Capture]
    @State private var text = {
        #if DEBUG
        if RedesignPreview.enabled {
            switch RedesignPreview.screen {
            case "composer-short": return "ملاحظة قصيرة للاختبار"
            case "composer-multiline": return "ملاحظة قصيرة للاختبار\nالسطر الثاني من الملاحظة"
            case "composer-long": return "السطر الأول من ملاحظة الاختبار\nالسطر الثاني من الملاحظة\nالسطر الثالث للتأكد من المحاذاة\nالسطر الرابع من النص\nالسطر الخامس والأخير"
            default: break
            }
        }
        #endif
        return ""
    }()
    @State private var destination: Destination?
    @State private var pendingDeletion: Capture?
    @State private var confirmingClearAllPending = false
    @State private var showingRecorder = false
    @State private var undoTarget: SavedItem?
    @State private var undoing = false
    @FocusState private var typing: Bool
    var onShowReminders: () -> Void = {}

    private var pending: [Capture] {
        var groups = Set<UUID>()
        return captures.filter { capture in
            guard capture.state != .saved else { return false }
            if let group = capture.groupID { return groups.insert(group).inserted }
            return true
        }
    }
    private var result: SavedItem? { items.first { $0.id == store.successID && $0.isReady } }
    private var readyItems: [SavedItem] { items.filter(\.isReady) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                captureComposer
                if !store.hasAPIConfiguration {
                    Label("خدمة الفهم غير مهيأة. يمكنك حفظ ما في بالك على الجهاز لحين تفعيلها.", systemImage: "key")
                        .font(.footnote).foregroundStyle(Theme.secondaryInk)
                }
                if let result { successView(result) }
                if !pending.isEmpty { pendingSection }
                agendaSection
                archiveSection
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 16)
        }
        .contentMargins(.bottom, 84, for: .scrollContent)
        .background(Theme.background)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar { dateToolbar }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if let message = store.alertIssueMessage {
                    AlertIssueBanner(message: message,
                                     offersSettings: store.alertIssueOffersSettings,
                                     onDismiss: store.dismissAlertIssue)
                }
                if !store.connectivity.isOnline { OfflineStatusBanner() }
            }
        }
        .fullScreenCover(isPresented: $showingRecorder) { FocusedRecordingView() }
        .sheet(item: $destination) { target in
            switch target {
            case .item(let item): NavigationStack { ItemDetailView(item: item) }
            case .edit(let id, let draft): ItemEditor(id: id, draft: draft)
            case .capture(let capture): captureDestination(capture)
            }
        }
        .confirmationDialog("التراجع وحذف «\(undoTarget?.title ?? "العنصر")»؟", isPresented: $undoing, titleVisibility: .visible) {
            Button("حذف العنصر وإلغاء تنبيهه", role: .destructive) {
                if let undoTarget { store.deleteCapture(id: undoTarget.id) }
                undoTarget = nil
            }
            Button("إلغاء", role: .cancel) { undoTarget = nil }
        }
        .confirmationDialog("حذف هذه المراجعة؟", isPresented: pendingDeletionBinding, titleVisibility: .visible) {
            Button("حذف المراجعة وتسجيلها", role: .destructive) {
                if let capture = pendingDeletion { deletePending(capture) }
                pendingDeletion = nil
            }
            Button("إلغاء", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("يُحذف التسجيل عند حذف آخر عنصر مرتبط به. لا يمكن التراجع.")
        }
        .confirmationDialog(
            "حذف جميع المراجعات المعلّقة (\(pending.count.formatted(.number.locale(Theme.locale))))؟",
            isPresented: $confirmingClearAllPending,
            titleVisibility: .visible
        ) {
            Button("حذف الكل وتسجيلاتها", role: .destructive) {
                _ = store.deleteAllPendingCaptures()
            }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("ستُحذف جميع العناصر غير المحفوظة وتسجيلاتها الصوتية. لن تتأثر العناصر المحفوظة في مكتبتك.")
        }
    }

    private var pendingDeletionBinding: Binding<Bool> {
        Binding(get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } })
    }

    private func requestDeletion(_ capture: Capture) {
        // A capture being processed is held by the analysis task; deleting it mid-flight is unsafe.
        guard !store.isBusy, !store.recorder.isRecording else { return }
        pendingDeletion = capture
    }

    private func deletePending(_ capture: Capture) {
        if store.playback.isPlaying(id: capture.id) { store.playback.stop() }
        guard let group = capture.groupID else {
            _ = store.deleteCapture(id: capture.id)
            return
        }
        // A group card represents every member still awaiting review; saved items are kept.
        let members = captures.filter { $0.groupID == group && $0.state != .saved }
        if members.isEmpty {
            _ = store.deleteCapture(id: capture.id)
        } else {
            for member in members { _ = store.deleteCapture(id: member.id) }
        }
    }

    @ToolbarContentBuilder private var dateToolbar: some ToolbarContent {
        if !dynamicTypeSize.isAccessibilitySize {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .topBarLeading) { dateLabel }.sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarLeading) { dateLabel }
            }
        }
    }

    private var dateLabel: some View {
        Text(Theme.day(.now)).font(.caption).foregroundStyle(Theme.secondaryInk)
            .fixedSize(horizontal: true, vertical: false)
    }

    private var captureComposer: some View {
        VStack(alignment: .leading, spacing: 16) {
            if dynamicTypeSize.isAccessibilitySize {
                Text(Theme.day(.now)).font(.subheadline).foregroundStyle(Theme.secondaryInk)
            }
            Text("ما الذي يشغلك؟").font(.largeTitle.weight(.semibold)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            VoiceMark().frame(maxWidth: .infinity).padding(.vertical, 10)
            Button {
                typing = false
                showingRecorder = true
            } label: {
                Label("تحدث", systemImage: "mic")
            }
            .buttonStyle(MusaidiPrimaryButtonStyle())
            .disabled(!store.canAcceptCapture || store.recorder.isRecording)
            .accessibilityIdentifier("capture.voice")
            .accessibilityHint("يبدأ التسجيل بلمسة واحدة، ويحفظ صوتك على الجهاز أولاً. دقيقتان كحد أقصى.")

            HStack(alignment: .top, spacing: 8) {
                TextField("اكتب ما في بالك…", text: $text,
                          prompt: Text("اكتب ما في بالك…").foregroundStyle(Theme.secondaryInk), axis: .vertical)
                    .font(.body).lineLimit(1...5).focused($typing)
                    .padding(.vertical, 12)
                    .accessibilityLabel("اكتب ما في بالك")
                    .accessibilityIdentifier("capture.text")
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        if store.submit(text: text) { text = ""; typing = false }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 32, minHeight: 32)
                            .foregroundStyle(Theme.onAction)
                            .background(Theme.action, in: RoundedRectangle(cornerRadius: 9))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("إرسال النص")
                    .accessibilityIdentifier("capture.send")
                    .disabled(!store.canAcceptCapture || store.recorder.isRecording)
                    .padding(.top, 2)
                } else {
                    Menu {
                        ForEach(QuickPromptChip.allChips) { chip in
                            Button(chip.title, systemImage: chip.icon) {
                                text = chip.prefix
                                typing = true
                                Haptics.playSelection()
                            }
                        }
                    } label: {
                        Image(systemName: "square.and.pencil").padding(.vertical, 4).frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(Theme.action)
                    }.accessibilityLabel("بداية سريعة: تذكير أو فكرة أو ملاحظة")
                        .disabled(!store.canAcceptCapture || store.recorder.isRecording)
                        .padding(.top, 2)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 0.5) }

            Text("يُحفظ على جهازك أولاً، ويُرسل إلى Gemini للفهم.")
                .font(.caption).foregroundStyle(Theme.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if pending.count > 1 {
                HStack {
                    SectionTitle(title: "المحتوى الوارد")
                    Button("حذف الكل", role: .destructive) {
                        confirmingClearAllPending = true
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.danger)
                    .fixedSize()
                    .musaidiTouchTarget(minHeight: 44)
                    .disabled(store.isBusy || store.recorder.isRecording)
                }
                .padding(.bottom, 6)
            }
            ForEach(pending) { capture in
                let display = pendingPresentation(for: capture)
                Button { destination = .capture(capture) } label: {
                    HStack(alignment: .center, spacing: 12) {
                        if capture.state == .processing || capture.state == .recording || (capture.state == .committing && store.isSaving) {
                            ProgressView().tint(Theme.action).frame(width: 24)
                        } else {
                            Image(systemName: capture.state == .review ? "text.badge.checkmark" : "clock")
                                .foregroundStyle(Theme.action).frame(width: 24)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(display.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(display.subtitle)
                                .font(.caption).foregroundStyle(Theme.secondaryInk).lineLimit(2)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(Theme.secondaryInk)
                    }.padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("مراجعة", systemImage: "doc.text.magnifyingglass") {
                        destination = .capture(capture)
                    }
                    if capture.state == .rejected || capture.state == .queued {
                        Button("إعادة المعالجة", systemImage: "arrow.clockwise") {
                            store.retry(capture)
                        }
                        .disabled(store.isBusy || store.recorder.isRecording)
                    }
                    Divider()
                    Button("حذف", systemImage: "trash", role: .destructive) {
                        requestDeletion(capture)
                    }
                    .disabled(store.isBusy || store.recorder.isRecording)
                }
                .accessibilityAction(named: "حذف") {
                    requestDeletion(capture)
                }
                if capture.id != pending.last?.id { Divider().overlay(Theme.border) }
            }
        }
    }

    private func pendingPresentation(for capture: Capture) -> (title: String, subtitle: String) {
        let draftTitle = store.reviewDraft(capture.id)?.title.trimmed
        let hasDraftTitle = draftTitle?.isEmpty == false
        let title = hasDraftTitle ? draftTitle! : capture.state.presentationTitle
        let detail = capture.message ?? capture.text ?? "حُفظ التسجيل على جهازك"
        let subtitle = hasDraftTitle ? "\(capture.state.presentationTitle) · \(detail)" : detail
        return (title, subtitle)
    }

    private var agendaSection: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let reminders = readyItems.filter { $0.kind == .reminder && $0.completedAt == nil && $0.due != nil }
                .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            let overdue = reminders.filter { ($0.due ?? .distantFuture) < context.date }
            let upcoming = reminders.filter { ($0.due ?? .distantPast) >= context.date }
            let visible = Array((upcoming.isEmpty ? overdue : upcoming).prefix(1))
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: overdue.isEmpty ? "المواعيد" : "المواعيد · \(overdue.count.formatted(.number.locale(Theme.locale))) متأخر")
                    Button("عرض الكل", action: onShowReminders)
                        .font(.subheadline).fixedSize().musaidiTouchTarget(minHeight: 44)
                }
                if visible.isEmpty {
                    Text("لا مواعيد قادمة. التقط فكرة جديدة متى أحببت.")
                        .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                        .padding(.vertical, 8)
                } else {
                    ForEach(visible) { item in
                        ItemRow(item: item, onSelect: { destination = .item(item) })
                        if item.id != visible.last?.id { Divider().overlay(Theme.border) }
                    }
                }
            }
        }
    }

    private var archiveSection: some View {
        VStack(spacing: 16) {
            Divider().overlay(Theme.border)
            DisclosureGroup {
                if readyItems.isEmpty {
                    Text("ستجد هنا ما تحفظه من أفكار وملاحظات ومواعيد.")
                        .font(.subheadline).foregroundStyle(Theme.secondaryInk).padding(.vertical, 12)
                } else {
                    ForEach(Array(readyItems.prefix(8))) { item in
                        ItemRow(item: item, onSelect: { destination = .item(item) }).padding(.vertical, 8)
                        Divider().overlay(Theme.border)
                    }
                }
            } label: { Text("آخر العناصر").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink) }
            DisclosureGroup {
                TodayProductivityHighlightsCard(items: items).padding(.top, 12)
            } label: { Text("ملخص اليوم").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink) }
        }
    }

    private func successView(_ item: SavedItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(item.kind == .reminder ? (item.alertType == .alarm ? "تم الحفظ وضبط المنبّه" : "تم الحفظ وجدولة الإشعار") : "تم الحفظ",
                  systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.success)
            Button { destination = .item(item) } label: {
                ItemSummary(item: item, alertState: store.alertState(for: item))
            }.buttonStyle(.plain)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { resultActions(item) }
                VStack(alignment: .leading, spacing: 4) { resultActions(item) }
            }.font(.subheadline).disabled(store.isBusy)
        }.musaidiCard()
    }

    @ViewBuilder private func resultActions(_ item: SavedItem) -> some View {
        Button("تراجع") { undoTarget = item; undoing = true }.musaidiTouchTarget(minHeight: 44)
        Button("تعديل") { destination = .edit(item.id, item.draft) }.musaidiTouchTarget(minHeight: 44)
        Button("إخفاء") { store.successID = nil }.foregroundStyle(Theme.secondaryInk).musaidiTouchTarget(minHeight: 44)
    }

    @ViewBuilder private func captureDestination(_ capture: Capture) -> some View {
        if let group = capture.groupID {
            GroupReview(groupID: group)
        } else if (capture.state == .review || capture.state == .committing), capture.reviewReadError == nil, let draft = store.reviewDraft(capture.id) {
            ItemEditor(id: capture.id, draft: draft, questions: capture.message)
        } else {
            NavigationStack {
                ScrollView { PendingRow(capture: capture).padding(24) }
                    .background(Theme.background).navigationTitle("حالة الالتقاط")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("إغلاق") { destination = nil } }
            }.tint(Theme.action)
        }
    }
}

struct OfflineStatusBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.slash").foregroundStyle(Theme.warning).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("محفوظ على الجهاز · بانتظار الاتصال").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Text("تُستكمل المعالجة عند عودة الاتصال وأثناء استخدام التطبيق.")
                    .font(.caption).foregroundStyle(Theme.secondaryInk)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 24).padding(.vertical, 10)
            .background(Theme.surface).accessibilityElement(children: .combine)
    }
}

struct AlertIssueBanner: View {
    let message: String
    let offersSettings: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "bell.slash")
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if offersSettings {
                    Button("فتح الإعدادات") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .musaidiTouchTarget()
                }
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("إخفاء تنبيه حالة التنبيهات")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(Theme.warning.opacity(0.12))
        .accessibilityElement(children: .contain)
    }
}

private struct VoiceMark: View {
    private let heights: [CGFloat] = [12, 22, 34, 49, 64, 49, 34, 22, 12]
    var body: some View {
        HStack(spacing: 5) {
            ForEach(heights.indices, id: \.self) { index in
                Capsule().fill(Theme.action.opacity(index == 4 ? 1 : 0.65))
                    .frame(width: 4, height: heights[index])
            }
        }.frame(height: 64).accessibilityHidden(true)
    }
}

struct FocusedRecordingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var didStart = false
    @State private var starting = true
    @State private var cancelledWhileStarting = false
    private var previewing = false
    init() {}
    #if DEBUG
    init(preview: Bool) { previewing = preview }
    #endif

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: dynamicTypeSize.isAccessibilitySize ? 10 : 28) {
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 24) }
                    if starting {
                        ProgressView("جارٍ تجهيز التسجيل…").tint(Theme.action)
                    } else {
                        if previewing {
                            AudioWaveformVisualizer(level: 0.65).frame(height: dynamicTypeSize.isAccessibilitySize ? 48 : 112)
                        } else {
                            AudioWaveformVisualizer(recorder: store.recorder).frame(height: dynamicTypeSize.isAccessibilitySize ? 48 : 112)
                        }
                        Text("أنا أستمع").font(.title2.weight(.medium)).foregroundStyle(Theme.ink)
                        RecordingClock(recorder: store.recorder, previewElapsed: previewing ? 18 : nil)
                    }
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 28) }
                }
                .padding(.horizontal, 28).padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 16)
                .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? nil : geometry.size.height, alignment: .top)
            }
        }
        .background(Theme.background.ignoresSafeArea()).tint(Theme.action)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: dynamicTypeSize.isAccessibilitySize ? 8 : 10) {
                let actionsLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                actionsLayout {
                    Button(action: finish) {
                        Label("إيقاف وإرسال", systemImage: "stop.fill")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                        .buttonStyle(MusaidiPrimaryButtonStyle())
                        .disabled(starting)
                        .accessibilityIdentifier("recording.stop")

                    Button(action: cancel) {
                        Label("إلغاء", systemImage: "xmark")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 20)
                            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 14)
                            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 50)
                            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1)
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recording.cancel")
                    .accessibilityHint("يلغي التسجيل ويحذف الصوت فورًا دون حفظ أو معالجة.")
                }

                Text(store.connectivity.isOnline ? "يُحفظ التسجيل على جهازك ثم يُرسل إلى Gemini للفهم." : "يُحفظ التسجيل على جهازك وينتظر الاتصال لإرساله إلى Gemini.")
                    .font(.caption).foregroundStyle(Theme.secondaryInk)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }.padding(.horizontal, 28).padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 16).background(Theme.background)
        }
        .interactiveDismissDisabled()
        .task {
            if previewing { starting = false; return }
            guard !didStart else { return }
            didStart = true
            Haptics.prepareRecordStart()
            await store.toggleRecording()
            starting = false
            if cancelledWhileStarting {
                store.recorder.stop(.cancelled)
                dismiss()
                return
            }
            if !store.recorder.isRecording { dismiss() }
        }
        .onChange(of: store.recorder.isRecording) { wasRecording, isRecording in
            if wasRecording && !isRecording { dismiss() }
        }
        .onDisappear { store.recorder.stop(.interrupted) }
    }

    private func finish() {
        guard !previewing else { return }
        store.recorder.stop()
        dismiss()
    }

    private func cancel() {
        guard !previewing else { return }
        if starting {
            cancelledWhileStarting = true
            return
        }
        store.recorder.stop(.cancelled)
        dismiss()
    }
}

private struct RecordingClock: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let recorder: AudioRecorder
    var previewElapsed: TimeInterval? = nil
    var body: some View {
        let seconds = min(120, Int(previewElapsed ?? recorder.elapsed))
        VStack(spacing: dynamicTypeSize.isAccessibilitySize ? 4 : 12) {
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(.system(.largeTitle, design: .rounded).monospacedDigit()).foregroundStyle(Theme.ink)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel("مدة التسجيل \(seconds.formatted(.number.locale(Theme.locale))) ثانية")
            Text(seconds >= 110 ? "بقي أقل من 10 ثوانٍ" : "حتى دقيقتين")
                .font(.subheadline).foregroundStyle(seconds >= 110 ? Theme.warning : Theme.secondaryInk)
        }
    }
}
