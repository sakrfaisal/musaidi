import SwiftUI
import SwiftData
import MusaidiCore

struct ItemEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Project.name) private var projects: [Project]
    let id: UUID
    private let onClose: (() -> Void)?
    @State private var questions: String?
    @State private var answer = ""
    let suggestedProject: String?
    @State private var entryReview: ReviewSnapshot?
    @State private var initialDraft: ItemDraft
    @State private var title: String
    @State private var transcript: String
    @State private var notes: String
    @State private var kind: ItemKind
    @State private var alertType: AlertType
    @State private var project: String
    @State private var due: Date
    @State private var dateConfirmed: Bool
    @State private var editorError: String?
    @State private var creatingProject = false
    @State private var addingProject = false
    @State private var newProjectName = ""
    @State private var confirmingDiscard = false
    @State private var confirmingDelete = false
    @State private var editingContent = false
    @State private var showingDate = false
    @State private var showingDetails = false
    @State private var showingSource = false
    @State private var showingClarification = false
    @FocusState private var contentFocused: Bool
    private var currentDraft: ItemDraft {
        ItemDraft(
            transcript: transcript,
            kind: kind,
            title: title,
            project: project.isEmpty ? nil : project,
            due: kind == .reminder && dateConfirmed ? due : nil,
            notes: notes.trimmed.isEmpty ? nil : notes.trimmed,
            alertType: kind == .reminder ? alertType : .notification
        )
    }
    private var hasChanges: Bool {
        if currentDraft != initialDraft { return true }
        guard let entryReview, let capture = try? store.capture(id) else { return false }
        return entryReview != ReviewSnapshot(capture)
    }
    private var isSavedItem: Bool {
        (try? store.capture(id))?.state == .saved || (try? store.item(id))?.isReady == true
    }
    private var isCompleted: Bool { (try? store.item(id))?.completedAt != nil }
    private var needsDate: Bool { kind == .reminder && !isCompleted && (!dateConfirmed || due <= Date()) }
    private var missingProject: Bool { !project.isEmpty && !projects.contains { $0.name == project } }
    private var alarmPermission: NotificationService.AlarmPermission { NotificationService.alarmPermission }
    private var alarmSupported: Bool { alarmPermission != .unsupported }
    private var activeAlarmNeedsAttention: Bool {
        kind == .reminder && !isCompleted && alertType == .alarm
            && (alarmPermission == .unsupported || alarmPermission == .denied)
    }
    private var datePickerRange: PartialRangeFrom<Date> {
        isCompleted ? Date.distantPast... : min(due, Date())...
    }

    private var saveHint: String? {
        if title.trimmed.isEmpty { return "أضف عنواناً للعنصر." }
        if transcript.trimmed.isEmpty { return "النص الأصلي فارغ. أضف توضيحاً لمساعدي قبل الحفظ." }
        if needsDate { return "حدد موعد التذكير." }
        if kind == .reminder, !isCompleted, alertType == .alarm, alarmPermission == .unsupported {
            return "المنبّه يتطلب iOS 26 أو أحدث. اختر إشعارًا للحفظ على هذا النظام."
        }
        if kind == .reminder, !isCompleted, alertType == .alarm, alarmPermission == .denied {
            return "إذن المنبّهات غير ممنوح. فعّله من الإعدادات أو اختر إشعارًا."
        }
        if missingProject { return "أنشئ المشروع المقترح أو اختر مشروعاً موجوداً." }
        return nil
    }

    private func closeEditor() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var saveFooter: some View {
        VStack(spacing: 8) {
            if let editorError {
                Label(editorError, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                if store.errorOffersSettings {
                    Button("فتح الإعدادات") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }.musaidiTouchTarget()
                }
            } else if let saveHint, !store.isBusy {
                Text(saveHint).font(.caption).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                saveItem()
            } label: {
                HStack(spacing: 8) {
                    if store.isSaving { ProgressView().tint(Theme.onAction) }
                    Text(store.isSaving ? "جارٍ إتمام الحفظ…" : isSavedItem ? "حفظ التعديلات" : "حفظ \(kind.label)")
                }
            }.buttonStyle(MusaidiPrimaryButtonStyle()).disabled(!canSave)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20).padding(.vertical, 12).background(Theme.background)
    }

    private func saveItem() {
        guard canSave else { return }
        contentFocused = false
        Task {
            let draft = ItemDraft(
                transcript: transcript.trimmed, kind: kind, title: title.trimmed,
                project: project.isEmpty ? nil : project,
                due: kind == .reminder && dateConfirmed ? due : nil,
                notes: notes.trimmed.isEmpty ? nil : notes.trimmed,
                alertType: kind == .reminder ? alertType : .notification
            )
            if await store.save(id: id, draft: draft) { closeEditor() }
            else { editorError = store.errorMessage }
        }
    }

    private var canSave: Bool {
        !(store.isBusy || title.trimmed.isEmpty || transcript.trimmed.isEmpty ||
            (kind == .reminder && !isCompleted && (!dateConfirmed || due <= Date())) ||
            activeAlarmNeedsAttention ||
            (!project.isEmpty && !projects.contains { $0.name == project }))
    }

    init(id: UUID, draft: ItemDraft, questions: String? = nil, onClose: (() -> Void)? = nil) {
        self.onClose = onClose
        self.id = id; _questions = State(initialValue: questions); self.suggestedProject = draft.project
        _title = State(initialValue: draft.title); _transcript = State(initialValue: draft.transcript)
        _notes = State(initialValue: draft.notes ?? "")
        _kind = State(initialValue: draft.kind); _alertType = State(initialValue: draft.alertType)
        _project = State(initialValue: draft.project ?? "")
        // Keep an existing past due date so completed reminders can be edited
        // without inventing a new date. Active overdue reminders still require
        // a future date through `needsDate`.
        let initialDue = draft.due ?? Date().addingTimeInterval(3600)
        _due = State(initialValue: initialDue)
        _initialDraft = State(initialValue: ItemDraft(
            transcript: draft.transcript,
            kind: draft.kind,
            title: draft.title,
            project: draft.project,
            due: draft.kind == .reminder ? draft.due : nil,
            notes: draft.notes,
            alertType: draft.alertType
        ))
        _dateConfirmed = State(initialValue: draft.due != nil)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    contentSection
                    if kind == .reminder { scheduleSection }
                    if let questions, !questions.isEmpty { clarificationSection(questions) }
                    if missingProject { missingProjectSection }
                    VStack(spacing: 0) {
                        Divider().overlay(Theme.border)
                        detailsSection.padding(.vertical, 16)
                        Divider().overlay(Theme.border)
                        sourceSection.padding(.vertical, 16)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { saveFooter }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(isSavedItem ? "تعديل العنصر" : "مراجعة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        if hasChanges {
                            confirmingDiscard = true
                        } else {
                            closeEditor()
                        }
                    }
                    .disabled(store.isSaving || store.isAssisting)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !isSavedItem {
                        Menu {
                            ShareLink(
                                item: currentDraft.formattedMarkdown,
                                subject: Text(title.trimmed.isEmpty ? "ملاحظة" : title.trimmed),
                                message: Text(title.trimmed.isEmpty ? "ملاحظة" : title.trimmed)
                            ) {
                                Label("مشاركة", systemImage: "square.and.arrow.up")
                            }
                            .disabled(title.trimmed.isEmpty && transcript.trimmed.isEmpty)

                            Divider()

                            Button(role: .destructive) {
                                confirmingDelete = true
                            } label: {
                                Label("حذف المراجعة", systemImage: "trash")
                            }
                            .disabled(store.isBusy)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                                .foregroundStyle(Theme.action)
                                .musaidiTouchTarget(minSize: 44)
                        }
                        .accessibilityLabel("خيارات المراجعة")
                    } else {
                        ShareLink(
                            item: currentDraft.formattedMarkdown,
                            subject: Text(title.trimmed.isEmpty ? "ملاحظة" : title.trimmed),
                            message: Text(title.trimmed.isEmpty ? "ملاحظة" : title.trimmed)
                        ) {
                            Label("مشاركة", systemImage: "square.and.arrow.up")
                        }
                        .disabled(title.trimmed.isEmpty && transcript.trimmed.isEmpty)
                        .musaidiTouchTarget(minSize: 44)
                        .accessibilityLabel("مشاركة العنصر")
                        .accessibilityHint("مشاركة المسودة الحالية بصيغة Markdown")
                    }
                }
            }
            .confirmationDialog("إنشاء مشروع «\(suggestedProject ?? "")»؟", isPresented: $creatingProject, titleVisibility: .visible) {
                Button("إنشاء المشروع") {
                    do {
                        if let suggestedProject {
                            try store.addProject(suggestedProject)
                            project = suggestedProject
                        }
                    } catch {
                        editorError = error.localizedDescription
                    }
                }
                Button("إلغاء", role: .cancel) {}
            }
            .alert("إنشاء مشروع جديد", isPresented: $addingProject) {
                TextField("اسم المشروع", text: $newProjectName)
                Button("إنشاء") {
                    do {
                        try store.addProject(newProjectName)
                        project = newProjectName.trimmed
                    } catch {
                        editorError = error.localizedDescription
                    }
                }
                Button("إلغاء", role: .cancel) {}
            }
            .confirmationDialog("هل تريد إغلاق التعديل؟", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                if entryReview != nil {
                    Button("الاحتفاظ بالمسودة") {
                        if store.rememberReview(id: id, draft: currentDraft) { closeEditor() }
                        else { editorError = store.errorMessage }
                    }
                }
                Button("تجاهل تعديلات هذه الجلسة", role: .destructive) {
                    do {
                        if let entryReview { try store.restoreReview(id: id, snapshot: entryReview) }
                        closeEditor()
                    } catch { editorError = error.localizedDescription }
                }
                Button("متابعة التعديل", role: .cancel) {}
            }
            .confirmationDialog("حذف هذه المراجعة؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("حذف المراجعة وتسجيلها", role: .destructive) {
                    if store.playback.isPlaying(id: id) {
                        store.playback.stop()
                    }
                    _ = store.deleteCapture(id: id)
                    closeEditor()
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("يُحذف التسجيل عند حذف آخر عنصر مرتبط به. لا يمكن التراجع.")
            }
            .interactiveDismissDisabled(store.isBusy || hasChanges)
            .onAppear {
                if entryReview == nil, let capture = try? store.capture(id),
                   capture.state == .review || capture.state == .committing {
                    entryReview = ReviewSnapshot(capture)
                }
            }
            .onChange(of: currentDraft) { _, draft in
                if entryReview != nil { store.rememberReview(id: id, draft: draft) }
            }
        }
        .tint(Theme.action)
    }

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("عنوان العنصر", text: $title, axis: .vertical)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("عنوان العنصر")
                .accessibilityHint("يمكنك تعديل العنوان مباشرة")

            if editingContent {
                TextEditor(text: $notes)
                    .font(.body).foregroundStyle(Theme.ink)
                    .frame(minHeight: 160)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                    .focused($contentFocused)
                    .accessibilityLabel("المحتوى المرتّب")
            } else if !notes.trimmed.isEmpty {
                MarkdownContent(notes: notes)
                    .font(.body).foregroundStyle(Theme.ink)
            }

            Button {
                editingContent.toggle()
                contentFocused = editingContent
            } label: {
                Label(editingContent ? "تم تعديل النص" : notes.trimmed.isEmpty ? "إضافة تفاصيل" : "تعديل النص",
                      systemImage: editingContent ? "checkmark" : "pencil")
                    .font(.subheadline)
            }
            .musaidiTouchTarget()
            .disabled(store.isBusy)
        }
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                contentFocused = false
                showingDate.toggle()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: needsDate ? "calendar.badge.exclamationmark" : "calendar")
                        .font(.title3).foregroundStyle(needsDate ? Theme.warning : Theme.action)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(needsDate ? "حدد موعد التذكير" : Theme.relativeDate(due))
                            .font(.headline).foregroundStyle(Theme.ink)
                        if needsDate {
                            Text("لم يُحدد موعد بعد").font(.caption).foregroundStyle(Theme.secondaryInk)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: showingDate ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .accessibilityHint("اختيار تاريخ ووقت التذكير")
            .accessibilityValue(needsDate ? "لم يُحدد موعد بعد" : Theme.date(due))

            if needsDate && !showingDate {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { quickDateChoices }
                    VStack(alignment: .leading, spacing: 4) { quickDateChoices }
                }
            }

            if showingDate {
                DatePicker("الموعد", selection: $due, in: datePickerRange, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.compact)
                    .environment(\.locale, Theme.locale)
                    .onChange(of: due) { _, _ in dateConfirmed = true; editorError = nil }
                if needsDate {
                    Button("اعتماد الموعد المحدد") { dateConfirmed = true; showingDate = false; editorError = nil }
                        .musaidiTouchTarget()
                }
            }

            if !isCompleted {
                Divider().overlay(Theme.border)
                alertSection
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .disabled(store.isBusy)
    }

    @ViewBuilder private var alertSection: some View {
        if alarmSupported {
            Picker("التنبيه", selection: $alertType) {
                Label("إشعار", systemImage: "bell").tag(AlertType.notification)
                Label("منبّه", systemImage: "alarm").tag(AlertType.alarm)
            }
            .pickerStyle(.menu)
            .foregroundStyle(Theme.secondaryInk)

            if alertType == .alarm && alarmPermission == .denied {
                VStack(alignment: .leading, spacing: 8) {
                    Label("إذن المنبّهات غير ممنوح. لن يُحفظ التذكير كمنبّه حتى تسمح به.", systemImage: "bell.slash")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 16) {
                        Button("فتح الإعدادات") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .musaidiTouchTarget()
                        Button("استخدم إشعارًا") {
                            alertType = .notification
                            editorError = nil
                        }
                        .musaidiTouchTarget()
                    }
                    .font(.subheadline)
                }
            }
        } else {
            HStack {
                Text("التنبيه").foregroundStyle(Theme.secondaryInk)
                Spacer(minLength: 8)
                Text("إشعار").foregroundStyle(Theme.ink)
            }
            Text("المنبّه يتطلب iOS 26 أو أحدث. يمكنك حفظ هذا التذكير بإشعار.")
                .font(.caption)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            if alertType == .alarm {
                Label("هذا العنصر مضبوط على منبّه غير مدعوم على هذا النظام.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Button("استخدم إشعارًا") {
                    alertType = .notification
                    editorError = nil
                }
                .musaidiTouchTarget()
            }
        }
    }

    @ViewBuilder private var quickDateChoices: some View {
        Button("بعد ساعة") { chooseDate(.now.addingTimeInterval(3600)) }
            .musaidiTouchTarget()
        Button("غداً، 9 صباحاً") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now),
               let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) {
                chooseDate(morning)
            }
        }.musaidiTouchTarget()
    }

    private func chooseDate(_ date: Date) {
        due = date; dateConfirmed = true; showingDate = false; editorError = nil
    }

    private func clarificationSection(_ question: String) -> some View {
        DisclosureGroup(isExpanded: $showingClarification) {
            VStack(alignment: .leading, spacing: 12) {
                Text(question).font(.subheadline).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("اكتب توضيحك", text: $answer, axis: .vertical)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("توضيح لمساعدي")
                Button {
                    sendAnswer()
                } label: {
                    HStack(spacing: 8) {
                        if store.isBusy { ProgressView() }
                        Label("إرسال التوضيح", systemImage: "arrow.up")
                    }
                }
                .musaidiTouchTarget()
                .disabled(answer.trimmed.isEmpty || store.isBusy)
                if !store.reviewTurns(id: id).isEmpty {
                    Button("إعادة محاولة آخر إجابة") { sendAnswer(retry: true) }
                        .musaidiTouchTarget().disabled(store.isBusy)
                    DisclosureGroup("التوضيحات السابقة") {
                        ForEach(Array(store.reviewTurns(id: id).enumerated()), id: \.offset) { _, turn in
                            Text(turn.answer).font(.footnote).foregroundStyle(Theme.secondaryInk)
                        }
                    }
                }
            }.padding(.top, 12)
        } label: {
            Label(needsDate ? "أو وضّح لمساعدي" : "سؤال من مساعدي", systemImage: "text.bubble")
                .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                .frame(minHeight: 44)
        }
        .onAppear { if !needsDate { showingClarification = true } }
    }

    private var missingProjectSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("المشروع «\(project)» غير موجود", systemImage: "folder.badge.questionmark")
                .font(.subheadline).foregroundStyle(Theme.warning)
            Button("إنشاء المشروع «\(project)»") {
                newProjectName = project
                addingProject = true
            }.musaidiTouchTarget()
            Button("المتابعة بدون مشروع") { project = ""; editorError = nil }
                .musaidiTouchTarget()
        }.disabled(store.isBusy)
    }

    private var detailsSection: some View {
        DisclosureGroup(isExpanded: $showingDetails) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("النوع", selection: $kind) {
                    ForEach(ItemKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.menu)
                Picker("المشروع", selection: $project) {
                    Text("بدون مشروع").tag("")
                    ForEach(projects) { Text($0.name).tag($0.name) }
                    if missingProject { Text("\(project) (غير موجود)").tag(project) }
                }.pickerStyle(.menu)
                if let suggestedProject, !projects.contains(where: { $0.name == suggestedProject }), project != suggestedProject {
                    Button("إنشاء مشروع «\(suggestedProject)»") { creatingProject = true }
                        .musaidiTouchTarget()
                }
                Button {
                    newProjectName = ""; addingProject = true
                } label: {
                    Label("إنشاء مشروع جديد", systemImage: "folder.badge.plus")
                }.musaidiTouchTarget()
            }.padding(.top, 8).disabled(store.isBusy)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("تفاصيل العنصر").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Text("\(kind.label) · \(project.isEmpty ? "بدون مشروع" : project)")
                    .font(.caption).foregroundStyle(Theme.secondaryInk)
            }.frame(minHeight: 44, alignment: .leading)
        }
    }

    private var sourceSection: some View {
        DisclosureGroup(isExpanded: $showingSource) {
            VStack(alignment: .leading, spacing: 12) {
                Text(transcript).textSelection(.enabled)
                    .font(.body).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let capture = try? store.capture(id), capture.state != .saved {
                    CaptureSourceTools(capture: capture, onDelete: closeEditor)
                }
            }.padding(.top, 12)
        } label: {
            Label("المصدر الأصلي", systemImage: "waveform")
                .font(.subheadline).foregroundStyle(Theme.secondaryInk)
                .frame(minHeight: 44)
        }
    }

    private func sendAnswer(retry: Bool = false) {
        var draft = currentDraft
        if kind == .reminder && !dateConfirmed { draft.due = nil }
        Task {
            if let updated = await store.answerReview(id: id, draft: draft, answer: answer, retry: retry) {
                title = updated.title; notes = updated.notes ?? ""; kind = updated.kind
                alertType = updated.alertType
                project = updated.project ?? ""
                if let date = updated.due { due = date; dateConfirmed = true }
                else { dateConfirmed = false }
                questions = (try? store.capture(id))?.message
                answer = ""; editorError = nil
            } else { editorError = store.errorMessage }
        }
    }

}
