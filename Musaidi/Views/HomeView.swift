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
                            isProcessing: store.isProcessing || store.isSaving,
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
                    .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: store.isProcessing || store.isSaving)
                    .disabled((!store.canAcceptCapture && !store.recorder.isRecording) || store.isProcessing || store.isSaving)
                    .accessibilityLabel(
                        store.recorder.isRecording ? "إيقاف التسجيل وإرساله" :
                        (store.isProcessing || store.isSaving) ? "جارٍ فهم التسجيل وترتيبه…" :
                        "سجّل بصوتك"
                    )
                    .accessibilityHint(
                        store.recorder.isRecording ? "إيقاف التسجيل وإرساله للمعالجة" :
                        (store.isProcessing || store.isSaving) ? "جارٍ فهم التسجيل وترتيبه، يرجى الانتظار" :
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
                        Label(result.kind == .reminder ? "تم الحفظ وجدولة الإشعار" : "تم الحفظ", systemImage: "checkmark.circle.fill")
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

// MARK: - Feature 15: Quick Voice Action / Prompt Chips

struct QuickPromptChip: Identifiable, Sendable {
    let id: String
    let title: String
    let icon: String
    let prefix: String
    let hint: String

    static let allChips: [QuickPromptChip] = [
        QuickPromptChip(
            id: "reminder",
            title: "تذكير جديد",
            icon: "bell.badge",
            prefix: "ذكّرني ",
            hint: "تعبئة حقل النص ببدء تذكير جديد وتفعيل لوحة المفاتيح"
        ),
        QuickPromptChip(
            id: "idea",
            title: "فكرة سريعة",
            icon: "lightbulb",
            prefix: "فكرة: ",
            hint: "تعبئة حقل النص ببدء فكرة جديدة وتفعيل لوحة المفاتيح"
        ),
        QuickPromptChip(
            id: "note",
            title: "ملاحظة",
            icon: "note.text",
            prefix: "ملاحظة: ",
            hint: "تعبئة حقل النص ببدء ملاحظة جديدة وتفعيل لوحة المفاتيح"
        )
    ]
}

struct QuickPromptChipsView: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let isRecording: Bool
    let canAccept: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(QuickPromptChip.allChips) { chip in
                    let isSelected = isChipSelected(chip)
                    Button {
                        apply(chip: chip)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: chip.icon)
                                .font(.subheadline)
                            Text(chip.title)
                                .font(.subheadline.weight(.medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(
                            isSelected ? Theme.action.opacity(0.15) : Theme.surface,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    isSelected ? Theme.action : Theme.border,
                                    lineWidth: isSelected ? 1.5 : 0.8
                                )
                        }
                        .foregroundStyle(isSelected ? Theme.action : Theme.ink)
                    }
                    .buttonStyle(.plain)
                    .disabled(isRecording || !canAccept)
                    .accessibilityLabel(chip.title)
                    .accessibilityHint(chip.hint)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func isChipSelected(_ chip: QuickPromptChip) -> Bool {
        text.hasPrefix(chip.prefix)
    }

    private func apply(chip: QuickPromptChip) {
        Haptics.playSelection()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // If already selected, leave it and keep focus
        if text.hasPrefix(chip.prefix) {
            isFocused = true
            return
        }

        // If empty or exactly matches another chip's prefix, replace
        let otherPrefixes = QuickPromptChip.allChips.map(\.prefix)
        if trimmed.isEmpty || otherPrefixes.contains(text) {
            text = chip.prefix
        } else {
            // Strip any existing chip prefix from beginning before prepending
            var remaining = text
            for p in otherPrefixes where remaining.hasPrefix(p) {
                remaining.removeFirst(p.count)
                break
            }
            text = chip.prefix + remaining
        }

        isFocused = true
    }
}

// MARK: - Feature 17: Today's Productivity Highlights Card

struct ProductivitySummary {
    let dueCount: Int
    let completedCount: Int
    let overdueCount: Int
    let nextReminder: SavedItem?

    init(items: [SavedItem], now: Date = Date(), calendar: Calendar = .current) {
        let startOfDay = calendar.startOfDay(for: now)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            self.dueCount = 0
            self.completedCount = 0
            self.overdueCount = 0
            self.nextReminder = nil
            return
        }

        var due = 0
        var completed = 0
        var overdue = 0
        var upcoming: [SavedItem] = []

        for item in items where item.isReady && item.kind == .reminder {
            if let completedAt = item.completedAt {
                if completedAt >= startOfDay && completedAt < endOfDay {
                    completed += 1
                }
            } else if let dueDate = item.due {
                if dueDate >= startOfDay && dueDate < endOfDay {
                    due += 1
                    if dueDate >= now {
                        upcoming.append(item)
                    }
                } else if dueDate < startOfDay {
                    overdue += 1
                }
            }
        }

        self.dueCount = due
        self.completedCount = completed
        self.overdueCount = overdue
        self.nextReminder = upcoming.sorted(by: { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }).first
    }
}

struct TodayProductivityHighlightsCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let items: [SavedItem]

    private var summary: ProductivitySummary {
        ProductivitySummary(items: items)
    }

    private var statsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        let locale = Theme.locale
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.subheadline)
                    .foregroundStyle(Theme.blue)
                Text("إنجاز اليوم")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                if summary.overdueCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                        Text("\(summary.overdueCount.formatted(.number.locale(locale))) متأخرة")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.warning.opacity(0.14), in: Capsule())
                    .foregroundStyle(Theme.warning)
                }
            }

            // Metric Tiles
            statsLayout {
                // Due Today
                HStack(spacing: 10) {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(Theme.blue)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(Theme.blue.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(summary.dueCount.formatted(.number.locale(locale)))")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        Text("تذكيرات اليوم")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))

                // Completed Today
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(Theme.success.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(summary.completedCount.formatted(.number.locale(locale)))")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        Text("أنجزت اليوم")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
            }

            // Next Reminder Glance
            Divider()

            if let next = summary.nextReminder {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(Theme.blue)
                    Text("القادم:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text(next.title)
                        .font(.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let due = next.due {
                        Text(formatTime(due))
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("التذكير القادم: \(next.title)، الساعة \(next.due.map(formatTime) ?? "")")
            } else if summary.dueCount == 0 && summary.completedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "party.popper.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.success)
                    Text("أنجزت جميع تذكيرات اليوم!")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.success)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "moon.stars")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("لا توجد تذكيرات أخرى مجدولة لليوم")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .musaidiCard()
    }

    private func formatTime(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: Theme.locale, calendar: Calendar(identifier: .gregorian))
        style = style.hour().minute()
        return date.formatted(style)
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

// MARK: - Audio Waveform Visualizer Component

struct AudioWaveformVisualizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    private let explicitIsRecording: Bool

    // 7-bar symmetrical bell curve multipliers
    private static let multipliers: [CGFloat] = [0.38, 0.60, 0.82, 1.00, 0.82, 0.60, 0.38]
    // Non-linear power exponents simulating frequency variance
    private static let exponents: [Double] = [1.20, 1.05, 0.95, 0.85, 0.95, 1.05, 1.20]

    @State private var ambientPhase: CGFloat = 0.0

    private let barWidth: CGFloat = 4.5
    private let barSpacing: CGFloat = 5.5
    private let minHeight: CGFloat = 6.0
    private let maxHeight: CGFloat = 38.0

    init(recorder: AudioRecorder) {
        self.recorder = recorder
        self.explicitLevel = nil
        self.explicitIsRecording = false
    }

    init(level: Float, isRecording: Bool = true) {
        self.recorder = nil
        self.explicitLevel = level
        self.explicitIsRecording = isRecording
    }

    private var level: Float {
        if let explicitLevel { return explicitLevel }
        return recorder?.audioLevel ?? 0.0
    }

    private var isRecording: Bool {
        if explicitLevel != nil { return explicitIsRecording }
        return recorder?.isRecording ?? false
    }

    var body: some View {
        let currentLevel = level
        HStack(spacing: barSpacing) {
            ForEach(0..<7, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(index == 3 ? 1.0 : 0.88))
                    .frame(width: barWidth, height: barHeight(for: index, level: currentLevel))
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.65)
                            .delay(Double(abs(index - 3)) * 0.015),
                        value: currentLevel
                    )
            }
        }
        .frame(height: maxHeight)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                ambientPhase = 1.0
            }
        }
    }

    private func barHeight(for index: Int, level: Float) -> CGFloat {
        guard isRecording else { return minHeight }

        let multiplier = Self.multipliers[index]
        let exponent = Self.exponents[index]

        // Ambient undulating pulse when quiet
        let ambientOffset = (sin(ambientPhase * .pi + CGFloat(index) * 0.8) * 0.12 + 0.12) * multiplier

        // Dynamic level with non-linear power curve
        let dynamicLevel = pow(Double(max(0.0, level)), exponent)
        let combined = max(CGFloat(dynamicLevel) * multiplier, ambientOffset)

        let clamped = min(max(combined, 0.0), 1.0)
        return minHeight + (maxHeight - minHeight) * clamped
    }
}

// MARK: - Hero Breathing Halo Component

struct HeroBreathingHalo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let recorder: AudioRecorder?
    private let explicitLevel: Float?
    @State private var isBreathing = false

    private let baseRed = Color(red: 0.85, green: 0.22, blue: 0.28)

    init(recorder: AudioRecorder) {
        self.recorder = recorder
        self.explicitLevel = nil
    }

    init(level: Float) {
        self.recorder = nil
        self.explicitLevel = level
    }

    private var level: Float {
        if let explicitLevel { return explicitLevel }
        return recorder?.audioLevel ?? 0.0
    }

    var body: some View {
        let currentLevel = CGFloat(level)
        ZStack {
            // Outer wide soft aura
            RoundedRectangle(cornerRadius: 36)
                .fill(baseRed)
                .opacity(0.22 + 0.20 * Double(currentLevel) + (isBreathing ? 0.08 : 0.0))
                .blur(radius: 18 + 8 * currentLevel)
                .scaleEffect(1.03 + 0.04 * currentLevel + (isBreathing ? 0.02 : 0.0))

            // Inner tight bloom
            RoundedRectangle(cornerRadius: 32)
                .fill(baseRed)
                .opacity(0.38 + 0.25 * Double(currentLevel) + (isBreathing ? 0.06 : 0.0))
                .blur(radius: 8 + 4 * currentLevel)
                .scaleEffect(1.01 + 0.02 * currentLevel + (isBreathing ? 0.01 : 0.0))
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
    }
}
