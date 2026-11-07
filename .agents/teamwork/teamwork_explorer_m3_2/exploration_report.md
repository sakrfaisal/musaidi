# تقرير الاستكشاف الهندسي: الإجراءات بالسحب واستبعاد المحاولات المرفوضة
# Engineering Exploration Report: Native Swipe Actions & Rejected Captures Dismissal (Milestone 3)

**التاريخ:** 1 نوفمبر 2026  
**المرحلة:** Milestone 3: Fluid Interactions & Productivity Workflows  
**المستكشف:** `teamwork_explorer_m3_2`  
**الملفات المفحوصة والمستهدفة:**
- `Musaidi/Views/RemindersView.swift` (Feature 10: Swipe Actions)
- `Musaidi/Views/LibraryView.swift` (Feature 10: Swipe Actions)
- `Musaidi/Views/ItemRow.swift` (Feature 10: Swipe Actions & Inline Layout)
- `Musaidi/Views/PendingRow.swift` (Feature 12: Dismiss Rejected Captures)
- `Musaidi/Services/AppStore.swift` (Deletion & State Pipeline)
- `Musaidi/Views/Theme.swift` (Design Tokens, Colors & Cards)
- `Musaidi/Services/Haptics.swift` (Multisensory Feedback)

---

## 1. الملخص التنفيذي (Executive Summary)

يتناول هذا التقرير استكشاف وتصميم ميزتين رئيستين من ميزات المرحلة الثالثة (Milestone 3) في تطبيق «مساعدي» (Musaidi):
1. **الميزة 10 (Feature 10): إيماءات السحب الأصلية لنظام iOS (`.swipeActions`) في قائمتي التذكيرات والمكتبة (`RemindersView.swift` و `LibraryView.swift`):**
   - **التحقق من الاتجاه العربي (RTL):** في بيئة اللغة العربية ذات الاتجاه من اليمين إلى اليسار (`.rightToLeft`)، ينعكس التموضع الفيزيائي؛ حيث تقع الحافة القائدة (`.leading`) في **الجانب الأيمن** من الشاشة، وتُسحب من اليمين إلى اليسار، وتُخصص لإجراء **"إتمام"** الأخضر (`Theme.success`) مع تفعيل السحب الكامل (`allowsFullSwipe: true`). بينما تقع الحافة التابعة (`.trailing`) في **الجانب الأيسر** من الشاشة، وتُسحب من اليسار إلى اليمين، وتُخصص لإجراءات **"حذف"** (`role: .destructive`) و **"تأجيل"** البرتقالي (`Theme.warning`) مع منع السحب التلقائي الكامل (`allowsFullSwipe: false`) لتفادي الحذف الخاطئ.
   - **تكامل القوائم والبطاقات (`List` vs `ScrollView`):** تبيّن بالفحص الدقيق أن كلاً من `RemindersView` و `LibraryView` يعتمدان بالفعل على حاوية `List` (وليس `ScrollView + LazyVStack`)، وهو شرط أساسي لعمل `.swipeActions` أصلية بنظام iOS. كما تم تفصيل كيفية الحفاظ على المظهر الجمالي لأسطح البطاقات باستخدام `.listRowBackground(Theme.surface)` وفواصل `.listRowSeparatorTint(Theme.border)` دون تشويه خلفيات أزرار السحب.

2. **الميزة 12 (Feature 12): استبعاد المحاولات المرفوضة بنقرة واحدة في صفوف الانتظار (`PendingRow.swift`):**
   - **تشخيص المشكلة الحالية:** عند رفض المحاولة (بسبب وجود عناصر متعددة `InputError.multipleItems`)، تتحول حالة التسجيل إلى `.rejected` بدون مسوّدة (`draft == nil`). يظل التسجيل عالقاً في قائمة "بانتظار الإتمام" بالصفحة الرئيسية مع أيقونة تعجب حمراء، دون وجود أي زر إجراء رئيسي وواضح للاستبعاد؛ بل يُجبر المستخدم على البحث عن أيقونة سلة المهملات الصغيرة على الطرف، ثم تأكيد الحذف عبر نافذة حوارية منبثقة (`confirmationDialog`) تطلب تأكيد "حذف المحاولة والتسجيل"، مما يضيف احتكاكاً وتعقيداً غير مبرر لمحاولة ملغاة أصلاً.
   - **التصميم المقترح:** توفير زر استبعاد مباشر وأنيق بنقرة واحدة ("استبعاد المحاولة" مع أيقونة `xmark.circle` وزر إغلاق سريع `xmark` في الترويسة)، ينفذ الحذف الفوري عبر `store.deleteCapture(id:)` مع حركة انسيابية ناعمة (`withAnimation`)، واهتزاز لمسي خفيف (`Haptics.playSelection()`)، وإعلان صوتي لـ VoiceOver ("تم استبعاد المحاولة").

---

## 2. التحليل التفصيلي للميزة 10: إيماءات السحب (`.swipeActions`)

### 2.1 التحقق الميكانيكي من اتجاه الشاشات العربية (RTL Layout Direction)

في نظام SwiftUI ونظام iOS، تُعرف الحواف الدلالية بـ `HorizontalEdge.leading` و `HorizontalEdge.trailing`. وتتوافق هذه الحواف دلالياً مع اتجاه القراءة والواجهة:
- **في الواجهات الإنجليزية (LTR):**
  - الحافة القائدة (`leading`) تقع في **اليسار**.
  - الحافة التابعة (`trailing`) تقع في **اليمين**.
- **في الواجهات العربية (RTL):**
  - الحافة القائدة (`leading`) تقع في **اليمين** (بداية سطر القراءة العربي).
  - الحافة التابعة (`trailing`) تقع في **اليسار** (نهاية سطر القراءة العربي).

#### جدول مقارنة سلوك السحب:
| الإجراء | الحافة في الكود (`HorizontalEdge`) | التموضع الفيزيائي في واجهة التطبيق (العربية) | حركة إصبع المستخدم | اللون والنمط | السحب الكامل (`allowsFullSwipe`) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **إتمام التذكير** | `.leading` | **اليمين** (الحافة اليمنى) | سحب من اليمين نحو اليسار | أخضر زمردي `Theme.success` (`checkmark.circle.fill`) | `true` (إتمام مباشر وسريع بالسحب الطويل) |
| **حذف التذكير/العنصر** | `.trailing` | **اليسار** (الحافة اليسرى) | سحب من اليسار نحو اليمين | أحمر تدميري `role: .destructive` (`trash.fill`) | `false` (يتطلب نقراً لمنع الحذف العرضي) |
| **تأجيل التذكير** | `.trailing` | **اليسار** (الحافة اليسرى) | سحب من اليسار نحو اليمين | برتقالي تحذيري `Theme.warning` (`clock.arrow.circlepath`) | `false` (يعرض خيارات التأجيل أو النافذة) |
| **تعديل (في المكتبة)** | `.leading` | **اليمين** (الحافة اليمنى) | سحب من اليمين نحو اليسار | بترولي/سماوي `Theme.action` (`pencil`) | `false` (يفتح شيت التعديل) |

> **المطابقة مع معايير Apple HIG:** هذا التوزيع يطابق تماماً السلوك القياسي لتطبيقي **تذكيرات آبل (Apple Reminders)** و **البريد (Apple Mail)** باللغة العربية على iOS 17 و iOS 18؛ حيث يؤدي السحب من جهة اليمين (جهة بداية النص) إلى إنجاز المهام، بينما يؤدي السحب من جهة اليسار إلى فتح إجراءات الحذف والتأجيل والتصنيف.

---

### 2.2 التمييز بين حالات التذكيرات المنتهية وغير المكتملة في `RemindersView`

تحتوي شاشة التذكيرات على منتقٍ مقسم (`Picker`) للتبديل بين:
1. **التذكيرات غير المكتملة (`finished == false`):**
   - السحب القائد (`.leading` - اليمين): يظهر زر **"إتمام"** الأخضر. يؤدي تفعيله إلى استدعاء `store.complete(item)`، مما يجدول إتمام التذكير، وإلغاء الإشعار المحلي، وتشغيل اهتزاز النجاح `Haptics.playSuccess()`، وإعلان VoiceOver.
   - السحب التابع (`.trailing` - اليسار): يظهر زر **"تأجيل"** وزر **"حذف"**.
2. **التذكيرات المنتهية (`finished == true`):**
   - السحب القائد (`.leading`): **لا يظهر** زر إتمام (لأن التذكير منجز بالفعل `item.completedAt != nil`).
   - السحب التابع (`.trailing`): يظهر زر **"حذف"** فقط (لحذف التذكير المنتهي وسجله).

---

### 2.3 سلوك إيماءات السحب في شاشة المكتبة `LibraryView`

عناصر شاشة المكتبة هي **أفكار (`.idea`)** و **ملاحظات (`.note`)**. هذه العناصر لا تمتلك تواريخ استحقاق (`due == nil`) وليست قابلة للإكمال أو التأجيل:
- السحب القائد (`.leading` - اليمين): يظهر زر **"تعديل"** بلون الهوية `Theme.action` لفتح محرر العنصر `ItemEditor`.
- السحب التابع (`.trailing` - اليسار): يظهر زر **"حذف"** (`role: .destructive`) لحذف الفكرة أو الملاحظة.

---

## 3. دراسة تفاعل `.swipeActions` مع القوائم والبطاقات (`ScrollView` vs `List`)

### 3.1 واقع البنية الحالية
أظهر الفحص الدقيق لشاشات التطبيق:
1. `RemindersView.swift`: تستخدم حاوية `List` مع `.scrollContentBackground(.hidden).background(Theme.background)`.
2. `LibraryView.swift`: تستخدم حاوية `List` مع `.scrollContentBackground(.hidden).background(Theme.background)`.
3. `HomeView.swift`: تستخدم حاوية `ScrollView` لوجود زر التسجيل البطل (`HeroRecordButton`) والموجات الصوتية وحقل الإدخال.

### 3.2 قيود SwiftUI التقنية في إيماءات السحب
- معدّل `.swipeActions` في SwiftUI مدعوم **حصرياً** داخل خلايا حاوية `List` أو `Form` (المبنية داخلياً على `UICollectionView` في iOS 17+).
- إذا وُضع `.swipeActions` على عنصر داخل `ScrollView` أو `LazyVStack`، فإن SwiftUI يتجاهله بصمت ولا يعمل على الإطلاق.
- لذلك، فإن توظيف `.swipeActions` في `RemindersView` و `LibraryView` متوافق تماماً ومثالي.

### 3.3 جماليات البطاقات وألوان الخلفية (Preserving Card Styling)
تعتمد هوية «مساعدي» على تباين لوني دقيق:
- خلفية الشاشة العامة: `Theme.background` (`#F0F5F7` فاتح / `#101D24` داكن).
- خلفية صفوف القائمة: `Theme.surface` (`#FFFFFF` فاتح / `#1B2B34` داكن).
- فواصل الصفوف: `Theme.border` (`#D9E5EA` فاتح / `#344A57` داكن).

**محاذير بصرية هامة (Visual Pitfalls & Anti-Patterns):**
- **الخطأ:** محاولة وضع مغير البطاقة المخصص `.musaidiCard()` على العنصر داخل صف الـ `List` مع جعل خلفية الصف شفافة `.listRowBackground(Color.clear)`.
  - **النتيجة الكارثية:** عند السحب، تمتد خلفية زر السحب (الحمراء أو الخضراء) عبر كامل عرض خلية القائمة من الحافة إلى الحافة، قاطعةً الهوامش الشفافة ومخرّبةً الزوايا المستديرة والظلال للبطاقة!
- **الحل الصحيح المعتمد:**
  - استخدام نمط القائمة المجمعة المضمنة الافتراضي لنظام iOS (`.listStyle(.insetGrouped)`) أو النمط البسيط (`.plain`).
  - تعيين `.listRowBackground(Theme.surface)`.
  - تعيين فواصل الصفوف عبر `.listRowSeparatorTint(Theme.border)`.
  - إخفاء خلفية القائمة الأصلية عبر `.scrollContentBackground(.hidden)`.
  - وبذلك تنزلق أزرار السحب بنعومة داخل حدود الصف تماماً كما في تطبيقات النظام القياسية، دون أي تشويه بصري.

---

## 4. التحليل التفصيلي للميزة 12: استبعاد المحاولات المرفوضة في `PendingRow.swift`

### 4.1 دورة حياة المحاولة المرفوضة في «مساعدي»
1. يُدخل المستخدم صوتاً أو نصاً يحتوي على مهام متعددة (مثال: "اشتر حليب ونظف المكتب").
2. يكتشف `GeminiClient` أو `Proposal.decode()` وجود عناصر متعددة ويرمي الخطأ `InputError.multipleItems`.
3. في `AppStore.swift` (الأسطر 220-224):
   ```swift
   if (error as? InputError) == .multipleItems {
       capture.state = .rejected
       capture.proposalData = nil
       Haptics.playWarning()
   }
   ```
4. تصبح حالة التسجيل `.rejected`، ورسالته: `"فيه أكثر من عنصر، سجّل كل واحد لحاله"`.

### 4.2 تحليل تجربة المستخدم الحالية (Pain Points)
- مسودة العنصر منعدمة (`draft == nil`)؛ فلا يمكن تحريره أو حفظه مباشرة.
- في واجهة `PendingRow.swift`:
  - تظهر بطاقة حمراء بعنوان `"سجّل كل عنصر لحاله"`.
  - لا توجد أي أزرار للإجراء، باستثناء زر الاستماع بالصوت (إن وُجد) وزر سلة المهملات الصغير على أقصى اليسار.
  - نقر زر سلة المهملات يفتح نافذة تأكيد سفلية (`confirmationDialog`) بعنوان "حذف هذه المحاولة؟"، تتطلب نقرة ثانية على "حذف المحاولة والتسجيل".
- هذا السلوك يفرض عبئاً ذهنياً ونقرات مضاعفة على المستخدم لمجرد إغلاق تنبيه إرشادي لا يحتوي على بيانات قابلة للحفظ!

### 4.3 الحل المقترح للميزة 12 (One-Tap Dismissal Design)
1. **زر إجراء رئيسي بارز وواضح:**
   - إضافة زر "استبعاد المحاولة" بنمط حدودي ناعم (`.buttonStyle(.bordered)` و `.tint(.secondary)`) داخل صف الإجراءات.
   - مساحة لمس آمنة بارتفاع 44pt على الأقل (`.musaidiTouchTarget(minHeight: 44)`).
   - يحمل أيقونة `xmark.circle` ونصاً عربياً صريحاً: "استبعاد المحاولة".
2. **زر إغلاق سريع في الترويسة:**
   - إضافة زر `xmark` صغير في الزاوية العلوية بجانب الشارة، مما يتيح إغلاق البطاقة بنقرة واحدة سريعة كالإشعارات القياسية.
3. **تنفيذ الحذف الفوري بدون نافذة تأكيد معقدة:**
   - المحاولة المرفوضة لا يمكن حفظها وتعتبر محاولة غير مكتملة، لذا فإن نقر "استبعاد" يحذفها مباشرة عبر `store.deleteCapture(id: capture.id)` دون إزعاج المستخدم بنافذة تأكيد.
4. **تغذية حسية متعددة (Multisensory Feedback):**
   - حركة انسيابية ناعمة لحذف البطاقة من الواجهة: `withAnimation(.spring(response: 0.35, dampingFraction: 0.8))`.
   - اهتزاز لمسي تأكيدي: `Haptics.playSelection()`.
   - إعلان صوتي لـ VoiceOver: `VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")`.
5. **إمكانية نسخ النص المرفوض:**
   - إضافة `.textSelection(.enabled)` على نص المحاولة، ليتمكن المستخدم من نسخ أجزاء من النص لإعادة تسجيله كعناصر منفصلة إن رغب.

---

## 5. التصاميم الهندسية المقترحة للكود (Code Blueprints)

### 5.1 مقترح `Musaidi/Views/RemindersView.swift`
```swift
import SwiftUI
import SwiftData

struct RemindersView: View {
    @Environment(AppStore.self) private var store
    @Query(sort: \SavedItem.due) private var items: [SavedItem]
    @State private var finished = false
    @State private var itemToDelete: SavedItem?
    @State private var confirmingDelete = false
    @State private var snoozingItem: SavedItem?
    @State private var snoozeDate = Date().addingTimeInterval(3600)

    private func reminders() -> [SavedItem] {
        items.filter { item in
            guard item.isReady, item.kind == .reminder, item.due != nil else { return false }
            let ended = item.completedAt != nil
            return ended == finished
        }
    }

    var body: some View {
        let now = Date()
        let updates = [now] + items.filter { $0.isReady && $0.kind == .reminder && $0.completedAt == nil }
            .compactMap(\.due).filter { $0 > now }.sorted()
        TimelineView(.explicit(updates)) { _ in
            List {
                Picker("عرض التذكيرات", selection: $finished) {
                    Text("غير المكتملة").tag(false); Text("المنتهية").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if reminders().isEmpty {
                    EmptyState(title: finished ? "لا تذكيرات منتهية" : "ما عندك تذكيرات غير مكتملة",
                        message: "أضف تذكيرًا بصوتك أو بالكتابة من الرئيسية.", symbol: "bell")
                        .listRowBackground(Color.clear)
                }

                ForEach(reminders()) { item in
                    ItemRow(item: item)
                        .listRowBackground(Theme.surface)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if item.completedAt == nil {
                                Button {
                                    withAnimation { store.complete(item) }
                                } label: {
                                    Label("إتمام", systemImage: "checkmark.circle.fill")
                                }
                                .tint(Theme.success)
                                .accessibilityLabel("إتمام \(item.title)")
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                itemToDelete = item
                                confirmingDelete = true
                            } label: {
                                Label("حذف", systemImage: "trash.fill")
                            }
                            .accessibilityLabel("حذف \(item.title)")

                            if item.completedAt == nil {
                                Button {
                                    snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
                                    snoozingItem = item
                                } label: {
                                    Label("تأجيل", systemImage: "clock.arrow.circlepath")
                                }
                                .tint(Theme.warning)
                                .accessibilityLabel("تأجيل \(item.title)")
                            }
                        }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .listRowSeparatorTint(Theme.border)
        }
        .navigationTitle("التذكيرات")
        .confirmationDialog("حذف «\(itemToDelete?.title ?? "")»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if let itemToDelete { store.deleteCapture(id: itemToDelete.id) }
                itemToDelete = nil
            }
            Button("إلغاء", role: .cancel) { itemToDelete = nil }
        } message: {
            Text("سيُلغى إشعار التذكير ويُحذف التسجيل المحلي المرتبط به.")
        }
        .sheet(item: $snoozingItem) { item in
            snoozeSheet(for: item)
        }
    }

    @ViewBuilder
    private func snoozeSheet(for item: SavedItem) -> some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Theme.locale)

                    Button("تأجيل التذكير") {
                        Task {
                            var draft = item.draft
                            draft.due = snoozeDate
                            if await store.save(id: item.id, draft: draft) {
                                snoozingItem = nil
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(store.isBusy || snoozeDate <= Date())

                    if let error = store.errorMessage {
                        Text(error).foregroundStyle(.red)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("تأجيل")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { snoozingItem = nil }
                        .disabled(store.isSaving)
                }
            }
        }
        .tint(Theme.action)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(store.isSaving)
    }
}
```

---

### 5.2 مقترح `Musaidi/Views/LibraryView.swift`
```swift
import SwiftUI
import SwiftData
import MusaidiCore

struct LibraryView: View {
    @Environment(AppStore.self) private var store
    @Query(sort: \SavedItem.createdAt, order: .reverse) private var items: [SavedItem]
    @State private var kind: ItemKind = .idea
    @State private var itemToDelete: SavedItem?
    @State private var confirmingDelete = false
    @State private var editingItem: SavedItem?

    private var filtered: [SavedItem] { items.filter { $0.isReady && $0.kind == kind } }

    var body: some View {
        let grouped = Dictionary(grouping: filtered, by: { $0.project ?? "" })
        let groups = grouped.keys.filter { !$0.isEmpty }.sorted()
        List {
            Picker("عرض", selection: $kind) {
                Text("الأفكار").tag(ItemKind.idea); Text("الملاحظات").tag(ItemKind.note)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            if filtered.isEmpty {
                EmptyState(title: kind == .idea ? "مساحة لأفكارك" : "ملاحظاتك في مكان واحد",
                    message: "أضف عنصرًا من الرئيسية، ثم اربطه بمشروع إذا أحببت.", symbol: kind.symbol)
                    .listRowBackground(Color.clear)
            }
            if let unassigned = grouped[""] {
                Section("بدون مشروع") {
                    ForEach(unassigned) { item in
                        libraryRow(for: item)
                    }
                }
            }
            ForEach(groups, id: \.self) { group in
                Section(group) {
                    ForEach(grouped[group] ?? []) { item in
                        libraryRow(for: item)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .listRowSeparatorTint(Theme.border)
        .navigationTitle("الأفكار والملاحظات")
        .confirmationDialog("حذف «\(itemToDelete?.title ?? "")»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) {
                if let itemToDelete { store.deleteCapture(id: itemToDelete.id) }
                itemToDelete = nil
            }
            Button("إلغاء", role: .cancel) { itemToDelete = nil }
        } message: {
            Text("سيُحذف العنصر نهائيًا والتسجيل المحلي المرتبط به.")
        }
        .sheet(item: $editingItem) { item in
            ItemEditor(id: item.id, draft: item.draft)
        }
    }

    @ViewBuilder
    private func libraryRow(for item: SavedItem) -> some View {
        ItemRow(item: item)
            .listRowBackground(Theme.surface)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button {
                    editingItem = item
                } label: {
                    Label("تعديل", systemImage: "pencil")
                }
                .tint(Theme.action)
                .accessibilityLabel("تعديل \(item.title)")
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    itemToDelete = item
                    confirmingDelete = true
                } label: {
                    Label("حذف", systemImage: "trash.fill")
                }
                .accessibilityLabel("حذف \(item.title)")
            }
    }
}
```

---

### 5.3 مقترح `Musaidi/Views/PendingRow.swift` (استبعاد المحاولات المرفوضة)
```swift
import SwiftUI
import AVFoundation
import MusaidiCore

struct PendingRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let capture: Capture
    @State private var editing = false
    @State private var deleting = false
    @State private var playbackError: String?

    private var draft: ItemDraft? {
        if let item = try? store.item(capture.id) { return item.draft }
        guard let data = capture.proposalData, let proposal = try? Proposal.decode(data) else { return nil }
        return try? ProposalValidator.assess(proposal, projects: store.projectNames(), now: Date()).draft
    }

    private var actionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if capture.state == .processing || capture.state == .recording {
                    ProgressView()
                } else {
                    Image(systemName: capture.state == .rejected ? "exclamationmark.bubble" : "clock")
                }
                Text(capture.state.label).font(.headline)
                Spacer()

                // زر استبعاد سريع في رأس البطاقة للمحاولات المرفوضة
                if capture.state == .rejected {
                    Button {
                        dismissRejectedCapture()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .musaidiTouchTarget(minSize: 44)
                    }
                    .accessibilityLabel("استبعاد المحاولة المرفوضة")
                }
            }
            .foregroundStyle(capture.state == .rejected ? Color.red : Theme.blue)

            Text(capture.text ?? "تسجيل صوتي · \(Theme.date(capture.createdAt))")
                .font(.subheadline)
                .lineLimit(3)
                .textSelection(.enabled) // يتيح للمستخدم نسخ الكلمات

            if let message = capture.message, !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let playbackError {
                Text(playbackError).font(.footnote).foregroundStyle(.red)
            }

            actionLayout {
                if capture.audioFilename != nil {
                    Button(store.playback.captureID == capture.id ? "إيقاف الصوت" : "استماع", systemImage: "play.circle") {
                        do {
                            playbackError = nil
                            if store.playback.captureID == capture.id { store.playback.stop() }
                            else if let filename = capture.audioFilename {
                                try store.playback.play(id: capture.id, url: AudioFiles.url(for: filename))
                            }
                        } catch {
                            playbackError = "تعذّر تشغيل التسجيل: \(error.localizedDescription)"
                        }
                    }
                    .musaidiTouchTarget(minHeight: 44)
                }

                if capture.state == .rejected {
                    // الميزة 12: زر استبعاد صريح وواضح بنقرة واحدة
                    Button {
                        dismissRejectedCapture()
                    } label: {
                        Label("استبعاد المحاولة", systemImage: "xmark.circle")
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                    .musaidiTouchTarget(minHeight: 44)
                    .accessibilityHint("يحذف هذه المحاولة المرفوضة من القائمة")
                } else if capture.state == .committing, let draft {
                    Button("إتمام الحفظ") { Task { await store.save(id: capture.id, draft: draft) } }
                        .musaidiTouchTarget(minHeight: 44)
                    Button("تعديل") { editing = true }
                        .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .review, draft != nil {
                    Button("مراجعة وإجابة") { editing = true }
                        .musaidiTouchTarget(minHeight: 44)
                } else if capture.state == .queued || capture.state == .review {
                    Button("إعادة المعالجة") { store.retry(capture) }
                        .musaidiTouchTarget(minHeight: 44)
                }

                Spacer(minLength: 0)

                // زر الحذف التقليدي يبقى للحالات الأخرى غير المرفوضة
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
            Button("حذف المحاولة والتسجيل", role: .destructive) { store.deleteCapture(id: capture.id) }
            Button("إلغاء", role: .cancel) {}
        }
        .onDisappear { if store.playback.captureID == capture.id { store.playback.stop() } }
    }

    private func dismissRejectedCapture() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            store.deleteCapture(id: capture.id)
        }
        Haptics.playSelection()
        VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")
    }
}
```

---

## 6. التحقق من إمكانية الوصول والتغذية الحسية (Accessibility & Haptics)

1. **دعم قارئ الشاشة VoiceOver:**
   - يدمج SwiftUI إيماءات `.swipeActions` تلقائياً مع محور إجراءات VoiceOver (Rotor Actions). يستطيع الكفيف التمرير بإصبع واحد رأسياً للاستماع لخيارات "إتمام"، "تأجيل"، "حذف" والنقر المزدوج للتنفيذ.
   - زُوّدت الأزرار بوسوم دلالية صريحة (`.accessibilityLabel("إتمام \(item.title)")`).
   - عند النقر على "استبعاد المحاولة" المرفوضة، يُبث إعلان فوري: `VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")`.
2. **محرك الاهتزازات اللمسية (`Haptics`):**
   - السحب لإتمام التذكير: يُطلق `Haptics.playSuccess()` (نجاح خفيف عبر `UINotificationFeedbackGenerator`).
   - استبعاد المحاولة المرفوضة: يُطلق `Haptics.playSelection()` (نقرة اختيار واضحة عبر `UISelectionFeedbackGenerator`).
   - تنبيه الحذف: يُطلق `Haptics.playWarning()`.
3. **أحجام النصوص الديناميكية (Dynamic Type):**
   - استمرار الاعتماد على `actionLayout` للتكيف التلقائي بين `HStack` في الأحجام القياسية و `VStack` عند تفعيل أحجام الوصول الكبيرة (`isAccessibilitySize`).
   - ضمان مساحات اللمس القياسية (44x44pt) لجميع أزرار السحب وأزرار الاستبعاد عبر `.musaidiTouchTarget()`.

---

## 7. خطة التنفيذ المقترحة للمطور (Worker Execution Plan)

1. **المرحلة 1: تحديث `PendingRow.swift` (الميزة 12):**
   - إضافة دالة `dismissRejectedCapture()`.
   - إضافة زر "استبعاد المحاولة" في `actionLayout` عند `capture.state == .rejected`.
   - إضافة زر `xmark` في رأس البطاقة.
   - تفعيل `.textSelection(.enabled)` على نص المحاولة.
2. **المرحلة 2: إضافة `.swipeActions` في `RemindersView.swift` (الميزة 10):**
   - إضافة حافة `.leading` لإتمام التذكير مع `allowsFullSwipe: true`.
   - إضافة حافة `.trailing` للحذف والتأجيل مع `allowsFullSwipe: false`.
   - إدارة حالة `itemToDelete` و `snoozingItem`.
3. **المرحلة 3: إضافة `.swipeActions` في `LibraryView.swift` (الميزة 10):**
   - إضافة حافة `.trailing` للحذف.
   - إضافة حافة `.leading` للتعديل.
4. **المرحلة 4: التحقق والاختبار (Verification):**
   - تشغيل `bash scripts/test_core.sh` والتأكد من نجاح 32/32 اختباراً.
   - تشغيل `python3 scripts/generate_project.py`.
   - كتابة اختبارات وحدة جديدة لـ `PendingRow` و `SwipeActions` في `MusaidiTests`.
