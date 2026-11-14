import SwiftUI
import SwiftData
import MusaidiCore

struct ItemEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Project.name) private var projects: [Project]
    let id: UUID
    @State private var questions: String?
    @State private var answer = ""
    let suggestedProject: String?
    private let initialDraft: ItemDraft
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
    private var hasChanges: Bool { currentDraft != initialDraft }

    private var canSave: Bool {
        !(store.isBusy || title.trimmed.isEmpty || transcript.trimmed.isEmpty ||
            (kind == .reminder && (!dateConfirmed || due <= Date())) ||
            (!project.isEmpty && !projects.contains { $0.name == project }))
    }

    init(id: UUID, draft: ItemDraft, questions: String? = nil) {
        self.id = id; _questions = State(initialValue: questions); self.suggestedProject = draft.project
        _title = State(initialValue: draft.title); _transcript = State(initialValue: draft.transcript)
        _notes = State(initialValue: draft.notes ?? "")
        _kind = State(initialValue: draft.kind); _alertType = State(initialValue: draft.alertType)
        _project = State(initialValue: draft.project ?? "")
        let futureDue = draft.due.flatMap { $0 > Date() ? $0 : nil }
        let initialDue = futureDue ?? Date().addingTimeInterval(3600)
        _due = State(initialValue: initialDue)
        initialDraft = ItemDraft(
            transcript: draft.transcript,
            kind: draft.kind,
            title: draft.title,
            project: draft.project,
            due: draft.kind == .reminder ? futureDue : nil,
            notes: draft.notes,
            alertType: draft.alertType
        )
        _dateConfirmed = State(initialValue: futureDue != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let questions, !questions.isEmpty {
                    Section {
                        Text(questions)
                            .font(.body)
                            .foregroundStyle(Theme.ink.opacity(0.85))
                        TextField("اكتب ردك", text: $answer, axis: .vertical)
                        if kind == .reminder && !dateConfirmed {
                            Button("غدًا الساعة 9 صباحًا") { answer = "غدًا الساعة 9 صباحًا"; sendAnswer() }
                                .disabled(store.isBusy)
                        }
                        Button("إرسال الإجابة") { sendAnswer() }
                            .disabled(answer.trimmed.isEmpty || store.isBusy)
                        if !store.reviewTurns(id: id).isEmpty {
                            Button("إعادة محاولة آخر إجابة") { sendAnswer(retry: true) }
                                .disabled(store.isBusy)
                        }
                        ForEach(Array(store.reviewTurns(id: id).enumerated()), id: \.offset) { _, turn in
                            Text(turn.answer).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        formSectionHeader("قبل الحفظ")
                    }
                    .listRowBackground(Theme.surface)
                }

                Section {
                    TextField("العنوان", text: $title, axis: .vertical)
                        .font(.body)
                        .foregroundStyle(Theme.ink)

                    Picker("النوع", selection: $kind) {
                        ForEach(ItemKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                } header: {
                    formSectionHeader("العنصر")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Picker("ضمن مشروع", selection: $project) {
                        Text("بدون مشروع").tag("")
                        ForEach(projects) { Text($0.name).tag($0.name) }
                        if !project.isEmpty && !projects.contains(where: { $0.name == project }) {
                            Text("\(project) (غير موجود)").tag(project)
                        }
                    }

                    if let suggestedProject, !projects.contains(where: { $0.name == suggestedProject }) {
                        Button {
                            creatingProject = true
                        } label: {
                            Label("إنشاء مشروع «\(suggestedProject)»", systemImage: "folder.badge.plus")
                                .foregroundStyle(Theme.action)
                        }

                        Button("حفظ بدون مشروع") {
                            project = ""
                        }
                        .foregroundStyle(.secondary)
                    }

                    Button {
                        newProjectName = ""
                        addingProject = true
                    } label: {
                        Label("إنشاء مشروع جديد", systemImage: "folder.badge.plus")
                            .foregroundStyle(Theme.action)
                    }
                } header: {
                    formSectionHeader("المشروع")
                }
                .listRowBackground(Theme.surface)

                if kind == .reminder {
                    Section {
                        Picker("طريقة التنبيه", selection: $alertType) {
                            Label("منبّه", systemImage: "alarm").tag(AlertType.alarm)
                            Label("إشعار", systemImage: "bell").tag(AlertType.notification)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

                        DatePicker("الموعد", selection: $due, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("موعد التذكير")
                            .environment(\.locale, Theme.locale)
                            .onChange(of: due) { _, _ in dateConfirmed = true }

                        if !dateConfirmed {
                            Button {
                                dateConfirmed = true
                            } label: {
                                Label("اعتماد هذا الموعد", systemImage: "checkmark.circle")
                                    .foregroundStyle(Theme.action)
                            }
                        }

                        Text(Theme.date(due))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        formSectionHeader("متى أذكّرك؟")
                    }
                    .listRowBackground(Theme.surface)
                }

                Section {
                    TextEditor(text: $notes)
                        .frame(minHeight: 120)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .scrollContentBackground(.hidden)
                } header: {
                    formSectionHeader("المحتوى المرتّب")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Text(transcript).textSelection(.enabled)
                        .frame(minHeight: 80)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .scrollContentBackground(.hidden)
                } header: {
                    formSectionHeader("النص الأصلي المنطوق")
                }
                .listRowBackground(Theme.surface)

                if let editorError {
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(editorError)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                        }
                        if store.errorOffersSettings {
                            Button("فتح الإعدادات") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }

                Section {
                    Button {
                        Task {
                            let draft = ItemDraft(
                                transcript: transcript.trimmed,
                                kind: kind,
                                title: title.trimmed,
                                project: project.isEmpty ? nil : project,
                                due: kind == .reminder ? due : nil,
                                notes: notes.trimmed.isEmpty ? nil : notes.trimmed,
                                alertType: kind == .reminder ? alertType : .notification
                            )
                            if await store.save(id: id, draft: draft) {
                                dismiss()
                            } else {
                                editorError = store.errorMessage
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Spacer()
                            if store.isSaving {
                                ProgressView()
                                    .tint(canSave ? Theme.onAction : Color.secondary)
                                    .padding(.trailing, 4)
                            }
                            Text(store.isSaving ? "جارٍ الحفظ…" : "حفظ بعد المراجعة")
                                .font(.headline)
                                .foregroundStyle(canSave ? Theme.onAction : Color.secondary)
                            Spacer()
                        }
                        .frame(minHeight: 50)
                        .background(
                            canSave ? Theme.action : Theme.border,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                    }
                    .disabled(!canSave)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                } footer: {
                    Text("لن يظهر نجاح التذكير حتى يُحفظ ويُجدول إشعاره.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("مراجعة العنصر")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        if hasChanges {
                            confirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(store.isSaving)
                }
                ToolbarItem(placement: .topBarTrailing) {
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
            .confirmationDialog("تجاهل التعديلات غير المحفوظة؟", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("تجاهل التعديلات", role: .destructive) { dismiss() }
                Button("متابعة التعديل", role: .cancel) {}
            }
            .interactiveDismissDisabled(store.isBusy || hasChanges)
            .onChange(of: currentDraft) { _, draft in store.rememberReview(id: id, draft: draft) }
        }
        .tint(Theme.action)
    }

    private func sendAnswer(retry: Bool = false) {
        var draft = currentDraft
        if kind == .reminder && !dateConfirmed { draft.due = nil }
        Task {
            if let updated = await store.answerReview(id: id, draft: draft, answer: answer, retry: retry) {
                title = updated.title; notes = updated.notes ?? ""; kind = updated.kind
                project = updated.project ?? ""
                if let date = updated.due { due = date; dateConfirmed = true }
                else { dateConfirmed = false }
                questions = (try? store.capture(id))?.message
                answer = ""; editorError = nil
            } else { editorError = store.errorMessage }
        }
    }

    private func formSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .textCase(nil)
    }
}
