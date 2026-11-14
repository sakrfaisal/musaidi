import SwiftUI
import SwiftData
import MusaidiCore

struct HomeView: View {
    private struct ResultTarget: Identifiable {
        let id: UUID
        let draft: ItemDraft
    }
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SavedItem.createdAt, order: .reverse) private var items: [SavedItem]
    @Query(sort: \Capture.createdAt, order: .reverse) private var captures: [Capture]
    @ScaledMetric(relativeTo: .largeTitle) private var microphoneSize = 42
    @State private var text = ""
    @State private var undoing = false
    @State private var undoTarget: ResultTarget?
    @State private var editingResult: ResultTarget?
    @State private var selectedItemForDetail: SavedItem?
    @FocusState private var typing: Bool

    private var pending: [Capture] {
        var seen = Set<UUID>()
        return captures.filter { capture in
            guard capture.state != .saved else { return false }
            guard let group = capture.groupID else { return true }
            return seen.insert(group).inserted
        }
    }
    private var result: SavedItem? { items.first { $0.id == store.successID && $0.isReady } }

    private var resultActionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 24))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Header
                VStack(alignment: .leading, spacing: 8) {
                    Text("وش في بالك؟").font(.largeTitle.bold()).foregroundStyle(Theme.ink)
                    Text("قلها أو اكتبها، وسنرتّبها لك.")
                        .font(.body).foregroundStyle(.secondary)
                }.padding(.top, 10)

                // Feature 17: Today's Productivity Highlights Card
                TodayProductivityHighlightsCard(items: items)

                VStack(spacing: 15) {
                    Button {
                        typing = false
                        Haptics.prepareRecordStart()
                        _ = withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78)) {
                            Task { await store.toggleRecording() }
                        }
                    } label: {
                        HeroRecordButtonContent(
                            recorder: store.recorder,
                            isProcessing: store.isThinking,
                            microphoneSize: microphoneSize
                        )
                            .foregroundStyle(store.recorder.isRecording ? .white : Theme.onAction)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 180)
                            .background(
                                store.recorder.isRecording ? Color(red: 0.72, green: 0.17, blue: 0.22) : Theme.action,
                                in: RoundedRectangle(cornerRadius: 30)
                            )
                    }
                    .buttonStyle(.plain)
                    .background {
                        if store.recorder.isRecording {
                            HeroBreathingHalo(recorder: store.recorder)
                                .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: store.recorder.isRecording)
                    .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: store.isThinking)
                    .disabled((!store.canAcceptCapture && !store.recorder.isRecording) || store.isThinking)
                    .accessibilityLabel(
                        store.recorder.isRecording ? "إيقاف التسجيل وإرساله" :
                        store.isThinking ? "جارٍ فهم التسجيل وترتيبه…" :
                        "سجّل بصوتك"
                    )
                    .accessibilityHint(
                        store.recorder.isRecording ? "إيقاف التسجيل وإرساله للمعالجة" :
                        store.isThinking ? "جارٍ فهم التسجيل وترتيبه، يرجى الانتظار" :
                        "يحفظ التسجيل على جهازك أولًا. دقيقتان كحد أقصى."
                    )

                    // Feature 15: Quick Voice Action / Prompt Chips
                    QuickPromptChipsView(
                        text: $text,
                        isFocused: $typing,
                        isRecording: store.recorder.isRecording,
                        canAccept: store.canAcceptCapture
                    )

                    HStack(alignment: .bottom, spacing: 12) {
                        TextField("مثال: ذكّرني أراجع مشروع لمسة غدًا الساعة 5 مساءً", text: $text, axis: .vertical)
                            .lineLimit(2...5).focused($typing)
                        Button {
                            if store.submit(text: text) { text = ""; typing = false }
                        } label: {
                            Image(systemName: "arrow.up").font(.headline).padding(13)
                                .foregroundStyle(Theme.onAction).background(Theme.action, in: Circle())
                                .musaidiTouchTarget(minSize: 44)
                        }.accessibilityLabel("إرسال النص")
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.canAcceptCapture || store.recorder.isRecording)
                    }.musaidiCard()
                    if store.connectivity.isOnline {
                        Text("الصوت والنص يُرسلان إلى Gemini للفهم.")
                            .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !Config.isConfigured {
                    Label("أضف مفتاحك في Config.swift لتفعيل الفهم. التسجيلات تبقى محفوظة محليًا حتى ذلك الوقت.", systemImage: "key")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                if let result {
                    VStack(alignment: .leading, spacing: 12) {
                        let saveMessage = result.kind == .reminder ? (result.alertType == .alarm ? "تم الحفظ وضبط المنبّه" : "تم الحفظ وجدولة الإشعار") : "تم الحفظ"
                        Label(saveMessage, systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(Theme.success)
                        ItemSummary(item: result)
                        resultActionLayout {
                            Button("تراجع") {
                                undoTarget = ResultTarget(id: result.id, draft: result.draft)
                                undoing = true
                            }
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .musaidiTouchTarget(minHeight: 44)

                            Button("تعديل") { editingResult = ResultTarget(id: result.id, draft: result.draft) }
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .musaidiTouchTarget(minHeight: 44)

                            if !dynamicTypeSize.isAccessibilitySize {
                                Spacer()
                            }
                            Button("إخفاء") { store.successID = nil }
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(.secondary)
                                .musaidiTouchTarget(minHeight: 44)
                        }.disabled(store.isBusy)
                    }.musaidiCard()
                }

                if !pending.isEmpty {
                    SectionTitle(title: "بانتظار الإتمام")
                    ForEach(pending) { capture in
                        PendingRow(capture: capture).musaidiCard()
                    }
                }

                SectionTitle(title: "آخر العناصر")
                if items.filter(\.isReady).isEmpty {
                    EmptyState(title: "أول فكرة تبدأ من هنا", message: "سجّل تذكيرًا أو فكرة أو ملاحظة، وستظهر هنا بعد حفظها.", symbol: "waveform")
                } else {
                    ForEach(Array(items.filter({ $0.isReady && $0.id != store.successID }).prefix(8))) { item in
                        ItemRow(item: item, onSelect: {
                            selectedItemForDetail = item
                        }).musaidiCard()
                    }
                }
            }.padding(20)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !store.connectivity.isOnline {
                OfflineStatusBanner()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: store.connectivity.isOnline)
        .background(Theme.background).navigationTitle("مساعدي").navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $editingResult) { target in ItemEditor(id: target.id, draft: target.draft) }
        .sheet(item: $selectedItemForDetail) { item in
            NavigationStack {
                ItemDetailView(item: item)
            }
        }
        .confirmationDialog("التراجع وحذف «\(undoTarget?.draft.title ?? "العنصر")»؟", isPresented: $undoing, titleVisibility: .visible) {
            Button("حذف العنصر وإلغاء إشعاره", role: .destructive) {
                if let undoTarget { store.deleteCapture(id: undoTarget.id) }
                undoTarget = nil
            }
            Button("إلغاء", role: .cancel) { undoTarget = nil }
        }
    }
}





// MARK: - Offline Status Banner Component (R-18)

struct OfflineStatusBanner: View {
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("أنت بلا اتصال بالإنترنت")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)

                Text("تسجيلاتك تُحفظ بأمان محليًا، وتُعالج تلقائيًا عند عودة الشبكة.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.surface.overlay(Theme.warning.opacity(0.08)))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("تنبيه: أنت بلا اتصال بالإنترنت. تسجيلاتك تُحفظ بأمان محليًا وتُعالج تلقائيًا عند عودة الشبكة.")
    }
}

// MARK: - Recording Subviews

private struct RecordingTimerBadge: View {
    let recorder: AudioRecorder
    var body: some View {
        let locale = Theme.locale
        Text("\(Int(recorder.elapsed).formatted(.number.locale(locale))) / \(120.formatted(.number.locale(locale))) ثانية")
            .font(.subheadline.monospacedDigit()).accessibilityHidden(true)
    }
}

private struct HeroRecordButtonContent: View {
    let recorder: AudioRecorder
    let isProcessing: Bool
    let microphoneSize: CGFloat

    var body: some View {
        VStack(spacing: 12) {
            if recorder.isRecording {
                Image(systemName: "stop.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .padding(10)
                    .background(Color.white.opacity(0.18), in: Circle())
                    .transition(.scale.combined(with: .opacity))

                AudioWaveformVisualizer(recorder: recorder)
                    .frame(height: 38)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))

                Text("إيقاف وإرسال")
                    .font(.headline)

                RecordingTimerBadge(recorder: recorder)
                    .transition(.opacity)
            } else if isProcessing {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.onAction)
                    .transition(.scale.combined(with: .opacity))

                Text("جارٍ فهم التسجيل وترتيبه…")
                    .font(.headline)
                    .foregroundStyle(Theme.onAction)
                    .transition(.opacity)

                Text("لحظات ويظهر في قائمتك")
                    .font(.caption)
                    .foregroundStyle(Theme.onAction.opacity(0.8))
                    .transition(.opacity)
            } else {
                Image(systemName: "mic.fill")
                    .font(.system(size: microphoneSize, weight: .medium))
                    .transition(.scale.combined(with: .opacity))

                Text("سجّل بصوتك")
                    .font(.headline)
            }
        }
    }
}
