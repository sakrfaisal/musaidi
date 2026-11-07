# تقرير التحليل الهندسي: توحيد أنماط النوافذ المنبثقة والنماذج في «مساعدي»
# Engineering Analysis: Uniform Sheet & Form Styling in ItemEditor and ProjectsView

**التاريخ:** 1 نوفمبر 2026  
**المرحلة:** Milestone 2: Design System Polish & Universal Accessibility  
**المستكشف:** `teamwork_explorer_m2_2`  
**الملفات المستهدفة:**
- `Musaidi/Views/ItemEditor.swift`
- `Musaidi/Views/ProjectsView.swift`
- `Musaidi/Views/Theme.swift` (دعم `.musaidiSheetStyle()`)

---

## 1. الملخص التنفيذي (Executive Summary)

أظهر الفحص الدقيق لكود واجهات التطبيق تبايناً بصرياً حاداً بين الشاشات الرئيسية (`HomeView.swift` و `RemindersView.swift`) والنوافذ المنبثقة للنماذج (`ItemEditor.swift` و `ProjectsView.swift`):
1. **الخلفيات:** تعتمد الشاشات الرئيسية على لون العلامة المخصص `Theme.background` (`#F0F5F7` في الوضع الفاتح و `#101D24` البترولي الداكن في الوضع الليلي). في المقابل، تترك `ItemEditor` و `ProjectsView` حاوية `Form` بالخلفية الافتراضية لنظام iOS (`systemGroupedBackground`)، مما يسبب وميضاً وتبايناً فجاً في الوضع الليلي (رمادي أو أسود حاد `#000000` يكسر هوية التطبيق البترولية الليلية).
2. **أسطح الحقول والبطاقات:** عناصر القوائم والبطاقات في التطبيق تستخدم `Theme.surface` (`#FFFFFF` فاتح / `#1B2B34` داكن) مع حدود `Theme.border` وزوايا مستديرة ناعمة، بينما تستخدم نماذج الشيتات الصفوف الافتراضية للنظام بدون تعيين `listRowBackground`.
3. **ألوان التفاعل (Tint):** النوافذ المنبثقة لا تعين `.tint(Theme.action)`، فتظهر أدوات منتقي التاريخ (`DatePicker`) والتقويم وأزرار شريط الأدوات باللون الأزرق الافتراضي لآبل (`#007AFF`) بدلاً من هوية التطبيق البترولية/السماوية.
4. **عناوين الأقسام باللغة العربية:** استخدام العناوين النصية الافتراضية لنظام iOS `Section("العنصر")` يعرض النص بخط صغير ورمادي باهت، ويفقد النص العربي أناقته ووضوحه.
5. **حجم أزرار الحذف (Touch Targets):** زر حذف المشاريع في `ProjectsView` يستخدم مساحة نقر ضيقة (~20pt) مما يخالف معيار Apple HIG (الحد الأدنى 44x44pt).

يقدم هذا التقرير تحليلاً هندسياً شاملاً، وصياغة موحدة لمنهجية تصميم الشيتات عبر مغير `.musaidiSheetStyle()`، وحلولاً جاهزة للنسخ واللصق لكل من `ItemEditor.swift` و `ProjectsView.swift`.

---

## 2. جدول مقارنة أنماط التصميم (Current Discrepancy Matrix)

| العنصر التصميمي | الشاشات الرئيسية (`HomeView` / `RemindersView`) | النماذج المنبثقة الحالية (`ItemEditor` / `ProjectsView`) | الحل المقترح الموحد |
| :--- | :--- | :--- | :--- |
| **خلفية الشيت / الصفحة** | `Theme.background` (`#F0F5F7` / `#101D24`) | الافتراضي لنظام iOS (`systemGroupedBackground`) | `.scrollContentBackground(.hidden)` + `.background(Theme.background)` |
| **خلفية الأقسام والصفوف** | `Theme.surface` (`#FFFFFF` / `#1B2B34`) | الافتراضي للنظام (`secondarySystemGroupedBackground`) | `.listRowBackground(Theme.surface)` لكل قسم |
| **فواصل الصفوف (Separators)** | حدود `Theme.border` (`#D9E5EA` / `#344A57`) | فواصل النظام الرمادية الافتراضية | `.listRowSeparatorTint(Theme.border)` |
| **لون التفاعل (Tint)** | `Theme.action` / `Theme.blue` (بترولي / سماوي) | أزرق iOS الافتراضي (`#007AFF`) في النوافذ المنبثقة | `.tint(Theme.action)` على مستوى الشيت كاملاً |
| **عناوين الأقسام (Headers)** | خطوط عريضة `Theme.ink` بتباين عالٍ | خطوط رمادية باهتة صغيرة مع تحويل أحرف إنجليزي | `formSectionHeader`: خط `subheadline.semibold` بلون `Theme.ink` و `textCase(nil)` |
| **محرر النص (`TextEditor`)** | بطاقة مخصصة بخلفية نظيفة | خلفية بيضاء معتمة افتراضية تكسر الوضع الليلي | `.scrollContentBackground(.hidden)` مع `Theme.ink` |
| **منتقي التاريخ (`DatePicker`)** | أرقام لاتينية وتنسيق عربي محكم | إعدادات النظام الإقليمية التلقائية | `.environment(\.locale, Theme.locale)` مع `.tint(Theme.action)` |
| **زر الحفظ الرئيسي (Commit)** | زر رئيسي بارز ملون بلون الإجراء | صف عادي بنص أزرق باهت | زر عريض ممتد بزوايا مستديرة وخلفية `Theme.action` ومؤشر حفظ |
| **مساحات اللمس (Touch Targets)** | بطاقات مريحة ومتباعدة | زر سلة المحذوفات أصغر من 24pt | `.frame(width: 44, height: 44).contentShape(Rectangle())` |

---

## 3. منهجية التصميم الموحدة (Design System Specification)

### 3.1 معالجة خلفية الشيت وتدرج الألوان
في SwiftUI لنظام iOS 17، ترث حاوية `Form` نمط `UICollectionView` المجمع داخلياً. لإزالة الخلفية الافتراضية وتطبيق هوية «مساعدي»:
```swift
Form {
    // محتوى النموذج
}
.scrollContentBackground(.hidden)
.background(Theme.background.ignoresSafeArea())
.listRowSeparatorTint(Theme.border)
```
يضمن هذا التوافق التام مع الوضعين الفاتح والداكن:
- **الوضع الفاتح:** خلفية ناعمة باردة `#F0F5F7`، مع بطاقات ناصعة البياض `#FFFFFF`، وحدود فاصلة هادئة `#D9E5EA`.
- **الوضع الداكن:** خلفية بترولية داكنة فاخرة `#101D24`، مع بطاقات بلون الفحم البترولي `#1B2B34`، وفواصل بلون صخري هادئ `#344A57`.

### 3.2 توحيد لون التفاعل وعناصر التحكم (Accent Tint)
تطبيق `.tint(Theme.action)` على مستوى `NavigationStack` أو الشيت المنبثق يجعل كل من:
- أزرار شريط الأدوات ("إغلاق"، "تم")
- خيارات التاريخ في التقويم المنبثق لـ `DatePicker`
- علامات الاختيار في القوائم المنسدلة `Picker`
- مؤشر الكتابة وتحديد النصوص في `TextField` و `TextEditor`
تتألق جميعها بلون الهوية الموحد (`Theme.action`) دون أي أثر للون أزرق النظام الافتراضي.

### 3.3 جماليات الخط العربي وتنسيق الأرقام (Arabic Aesthetic & Typography)
لضمان أقصى درجات المقروءة والجمال البصري للغة العربية:
1. **عناوين الأقسام:** استبدال العنوان النصي الافتراضي بـ Header مخصص:
   ```swift
   private func formSectionHeader(_ title: String) -> some View {
       Text(title)
           .font(.subheadline.weight(.semibold))
           .foregroundStyle(Theme.ink)
           .textCase(nil)
   }
   ```
   - يمنع `textCase(nil)` أي معالجة خاطئة لحالات الأحرف.
   - يعطي `Theme.ink` حضوراً كوفياً/نسخياً واضحاً للحروف العربية بحسب الوضع الفاتح أو الداكن.
2. **الأرقام اللاتينية (`0-9`) في التواريخ:** إرفاق `.environment(\.locale, Theme.locale)` مع `DatePicker` ليضمن استخدام الأرقام اللاتينية الغربية مع أسماء الشهور العربية بدقة طبقاً لعقد المشروع (`PROJECT.md`).

### 3.4 زر الحفظ الرئيسي في `ItemEditor` (Primary Hero Commit Button)
زر المراجعة والحفظ يمثل الإجراء النهائي والحاسم في تجربة إدخال الملاحظة أو التذكير. في التصميم السابق كان مجرد صف عادي غير مميز. في التصميم المطور:
```swift
Section {
    Button {
        // إجراء الحفظ
    } label: {
        HStack(spacing: 8) {
            Spacer()
            if store.isSaving {
                ProgressView().tint(.white).padding(.trailing, 4)
            }
            Text(store.isSaving ? "جارٍ الحفظ…" : "حفظ بعد المراجعة")
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
        }
        .frame(minHeight: 50)
        .background(canSave ? Theme.action : Theme.border, in: RoundedRectangle(cornerRadius: 16))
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
```
يمتد هذا الزر بكامل عرض بطاقة النموذج بنعومة، بلون `Theme.action` الأنيق ونص أبيض، مع مؤشر تحميل مدمج، ويعطي انطباعاً واضحاً بالجاهزية.

### 3.5 مغير النمط العام للشيتات `musaidiSheetStyle()` في `Theme.swift`
توافقاً مع عقد المشروع (`PROJECT.md` سطر 62)، يتم تعريف مغير الشيت الموحد لإعادة استخدامه في كامل التطبيق:
```swift
struct MusaidiSheetModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .tint(Theme.action)
    }
}

extension View {
    func musaidiSheetStyle() -> some View {
        modifier(MusaidiSheetModifier())
    }
}
```

---

## 4. الكود البرمجي المقترح والجاهز للنسخ والتطبيق (Copy-Paste Ready Code)

### 4.1 الكود الكامل لملف `Musaidi/Views/ItemEditor.swift`

```swift
import SwiftUI
import SwiftData
import MusaidiCore

struct ItemEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Project.name) private var projects: [Project]
    let id: UUID
    let questions: String?
    let suggestedProject: String?
    private let initialDraft: ItemDraft
    @State private var title: String
    @State private var transcript: String
    @State private var kind: ItemKind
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
            due: kind == .reminder ? due : nil
        )
    }

    private var hasChanges: Bool { currentDraft != initialDraft }

    private var canSave: Bool {
        !(store.isBusy || title.trimmed.isEmpty || transcript.trimmed.isEmpty ||
            (kind == .reminder && (!dateConfirmed || due <= Date())) ||
            (!project.isEmpty && !projects.contains { $0.name == project }))
    }

    init(id: UUID, draft: ItemDraft, questions: String? = nil) {
        self.id = id
        self.questions = questions
        self.suggestedProject = draft.project
        _title = State(initialValue: draft.title)
        _transcript = State(initialValue: draft.transcript)
        _kind = State(initialValue: draft.kind)
        _project = State(initialValue: draft.project ?? "")
        let futureDue = draft.due.flatMap { $0 > Date() ? $0 : nil }
        let initialDue = futureDue ?? Date().addingTimeInterval(3600)
        _due = State(initialValue: initialDue)
        initialDraft = ItemDraft(
            transcript: draft.transcript,
            kind: draft.kind,
            title: draft.title,
            project: draft.project,
            due: draft.kind == .reminder ? initialDue : nil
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
                        DatePicker("الموعد", selection: $due, in: Date()..., displayedComponents: [.date, .hourAndMinute])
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
                    TextEditor(text: $transcript)
                        .frame(minHeight: 110)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .scrollContentBackground(.hidden)
                } header: {
                    formSectionHeader("النص الأصلي")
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
                                due: kind == .reminder ? due : nil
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
                                    .tint(.white)
                                    .padding(.trailing, 4)
                            }
                            Text(store.isSaving ? "جارٍ الحفظ…" : "حفظ بعد المراجعة")
                                .font(.headline)
                                .foregroundStyle(.white)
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
            .interactiveDismissDisabled(store.isSaving || hasChanges)
        }
        .tint(Theme.action)
    }

    private func formSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .textCase(nil)
    }
}
```

---

### 4.2 الكود الكامل لملف `Musaidi/Views/ProjectsView.swift`

```swift
import SwiftUI
import SwiftData
import MusaidiCore

struct ProjectsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Project.name) private var projects: [Project]
    @State private var name = ""
    @State private var deleting: Project?
    @State private var showingDelete = false
    @State private var message: String?

    private var canAddProject: Bool {
        !name.trimmed.isEmpty && !store.isBusy
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("اسم المشروع، مثل لمسة", text: $name)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .onSubmit {
                            addProject()
                        }

                    Button {
                        addProject()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                            Text("إضافة المشروع")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(canAddProject ? Theme.action : Color.secondary)
                    }
                    .disabled(!canAddProject)

                    if let message {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.red)
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                } header: {
                    formSectionHeader("مشروع جديد")
                }
                .listRowBackground(Theme.surface)

                Section {
                    if projects.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.title3)
                                .foregroundStyle(Theme.blue.opacity(0.8))
                            Text("أضف أسماء مشاريعك هنا. لن ننشئ مشاريع تلقائيًا.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    }

                    ForEach(projects) { project in
                        HStack(spacing: 12) {
                            Image(systemName: "folder")
                                .font(.headline)
                                .foregroundStyle(Theme.blue)

                            Text(project.name)
                                .font(.body)
                                .foregroundStyle(Theme.ink)

                            Spacer()

                            Button(role: .destructive) {
                                deleting = project
                                showingDelete = true
                            } label: {
                                Image(systemName: "trash")
                                    .font(.body)
                                    .foregroundStyle(store.isBusy ? Color.secondary : Color.red)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("حذف مشروع \(project.name)")
                            .disabled(store.isBusy)
                        }
                    }
                } header: {
                    formSectionHeader("مشاريعي")
                } footer: {
                    Text("حذف اسم المشروع يُبقي عناصره تحت «بدون مشروع».")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("المشاريع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("تم") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("حذف مشروع «\(deleting?.name ?? "")»؟", isPresented: $showingDelete, titleVisibility: .visible) {
                Button("حذف اسم المشروع", role: .destructive) {
                    if let deleting {
                        store.deleteProject(deleting)
                    }
                    deleting = nil
                }
                Button("إلغاء", role: .cancel) {
                    deleting = nil
                }
            }
        }
        .tint(Theme.action)
    }

    private func addProject() {
        guard canAddProject else { return }
        do {
            try store.addProject(name)
            name = ""
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func formSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .textCase(nil)
    }
}
```

---

## 5. تحليل الفروقات التفصيلي (Side-by-Side Diff Analysis)

### 5.1 فروقات `ItemEditor.swift`
1. **الخلفية والألوان:**
   - تم استبدال الحاوية الافتراضية بـ `.scrollContentBackground(.hidden)` و `.background(Theme.background.ignoresSafeArea())`.
   - تم تعيين `.listRowSeparatorTint(Theme.border)` على مستوى `Form`.
   - تم تعيين `.listRowBackground(Theme.surface)` لكل قسم (`Section`).
2. **رأس الأقسام والنصوص العربية:**
   - تحويل `Section("العنصر")` إلى `Section { ... } header: { formSectionHeader("العنصر") }`.
   - منع تشويه الخطوط العربية عبر `textCase(nil)` وتطبيق لون الخط الحبري المتباين `Theme.ink`.
3. **أدوات الإدخال:**
   - إضافة `.scrollContentBackground(.hidden)` لـ `TextEditor` لمنع ظهور خلفية بيضاء شاذة في الوضع الداكن.
   - إسناد `Theme.locale` إلى `DatePicker` لضمان ظهور الأرقام اللاتينية الغربية `0-9` والشهر الهجري/الميلادي العربي.
   - ربط `.tint(Theme.action)` على الحاوية مما يلون تقويم DatePicker ومنتقيات الخيارات بلون الهوية الموحد.
4. **زر الحفظ:**
   - ترقية الزر من نص افتراضي باهت إلى زر Call-to-Action ممتد بكامل العرض بزوايا 16pt وخلفية `Theme.action` ومؤشر نشاط مدمج.

### 5.2 فروقات `ProjectsView.swift`
1. **الخلفية والألوان:**
   - تطبيق `Theme.background` و `Theme.surface` و `Theme.border` تماماً مثل `ItemEditor`.
   - تطبيق `.tint(Theme.action)` لجعل أزرار شريط الأدوات وإضافة المشاريع تتطابق مع الهوية.
2. **تجربة إدخال المشروع:**
   - دعم زر الإدخال من لوحة المفاتيح عبر `.onSubmit { addProject() }`.
   - تحويل زر الإضافة إلى زر مرئي يحمل أيقونة `plus.circle.fill` ولون تفاعلي واضح.
   - معالجة رسائل الخطأ بأيقونة تحذير حمراء متناسقة.
3. **قائمة المشاريع ومساحة اللمس:**
   - إضافة أيقونة مجلد ملونة بـ `Theme.blue` لكل مشروع.
   - توسيع مساحة نقر زر الحذف (سلة المهملات) إلى `44x44pt` عبر `.frame(width: 44, height: 44).contentShape(Rectangle())` واستخدام `.buttonStyle(.borderless)` لمنع التداخل مع نقرات الصف.
   - إضافة حالة فارغة أنيقة توضح للمستخدم آلية عمل المشاريع عند عدم وجود أي مشروع.

---

## 6. التكامل مع مهام المستكشفين في المرحلة الثانية (Cross-Agent Coordination)

1. **مع `teamwork_explorer_m2_1` (رمز `Theme.action` المتكيف والبطاقات):**
   - سيتغذى كود الشيتات المقترح تلقائياً من تعريف `Theme.action` المتكيف فور دمجه (البترولي الغني في الوضع الفاتح والسماوي الناصع في الوضع الداكن).
   - يتوافق تطبيق `Theme.surface` و `Theme.border` على صفوف النماذج مع درجات ألوان البطاقات المقترحة.
2. **مع `teamwork_explorer_m2_3` (إمكانية الوصول ومساحات اللمس 44pt):**
   - زر الحذف في `ProjectsView` يحقق استيفاء معيار 44x44pt بالكامل.
   - تدعم جميع عناصر التحكم التكبير الديناميكي للنصوص (Dynamic Type) وتتكيف الحقول عمودياً عبر `axis: .vertical` في العناوين.
3. **ضمان عدم وجود أي انكسار أو تراجع (Zero-Regression):**
   - تم الحفاظ على كافة الروابط المنطقية لـ SwiftData (`@Query`، `AppStore`، تدفق التحقق الثنائي `two-phase commit`، وحوارات التأكيد الإلزامية قبل الحذف أو التراجع).

---
