# Handoff Report: Milestone 3 Explorer (Swipe Actions & Rejected Captures Dismissal)

**Agent:** `teamwork_explorer_m3_2`  
**Working Directory:** `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_2`  
**Parent Conversation ID:** `a40d8e0d-3976-4a9f-b9ca-b5736c81d927`  
**Milestone:** Milestone 3 — Feature 10 (Native Swipe Actions) & Feature 12 (Dismiss Rejected Captures)  
**Type:** Hard Handoff  

---

## 1. Observation

1. **Current Layout & Architecture of `RemindersView.swift`:**
   - In `Musaidi/Views/RemindersView.swift` (lines 20-30):
     ```swift
     List {
         Picker("عرض التذكيرات", selection: $finished) {
             Text("غير المكتملة").tag(false); Text("المنتهية").tag(true)
         }.pickerStyle(.segmented).listRowBackground(Color.clear)
         if reminders().isEmpty {
             EmptyState(title: finished ? "لا تذكيرات منتهية" : "ما عندك تذكيرات غير مكتملة",
                 message: "أضف تذكيرًا بصوتك أو بالكتابة من الرئيسية.", symbol: "bell")
                 .listRowBackground(Color.clear)
         }
         ForEach(reminders()) { item in ItemRow(item: item).listRowBackground(Theme.surface) }
     }.scrollContentBackground(.hidden).background(Theme.background)
     ```
   - Observation: `RemindersView` is already implemented using SwiftUI `List`, NOT `ScrollView + LazyVStack`.
   - List rows are styled with `Theme.surface` and screen background is `Theme.background`.

2. **Current Layout & Architecture of `LibraryView.swift`:**
   - In `Musaidi/Views/LibraryView.swift` (lines 12-27):
     ```swift
     List {
         Picker("عرض", selection: $kind) {
             Text("الأفكار").tag(ItemKind.idea); Text("الملاحظات").tag(ItemKind.note)
         }.pickerStyle(.segmented).listRowBackground(Color.clear)
         if filtered.isEmpty { ... }
         if let unassigned = grouped[""] {
             Section("بدون مشروع") { ForEach(unassigned) { ItemRow(item: $0).listRowBackground(Theme.surface) } }
         }
         ForEach(groups, id: \.self) { group in
             Section(group) { ForEach(grouped[group] ?? []) { ItemRow(item: $0).listRowBackground(Theme.surface) } }
         }
     }.scrollContentBackground(.hidden).background(Theme.background).navigationTitle("الأفكار والملاحظات")
     ```
   - Observation: `LibraryView` also uses SwiftUI `List` with grouped sections. Items are `.idea` or `.note`.

3. **Current Handling of Rejected Captures in `PendingRow.swift` and `AppStore.swift`:**
   - In `Musaidi/Services/AppStore.swift` (lines 220-224):
     ```swift
     } catch {
         if (error as? InputError) == .multipleItems {
             capture.state = .rejected; capture.proposalData = nil
             Haptics.playWarning()
         }
     ```
   - In `Musaidi/Views/PendingRow.swift` (lines 13-17, 50-67, 75-78):
     ```swift
     private var draft: ItemDraft? {
         if let item = try? store.item(capture.id) { return item.draft }
         guard let data = capture.proposalData, let proposal = try? Proposal.decode(data) else { return nil }
         return try? ProposalValidator.assess(proposal, projects: store.projectNames(), now: Date()).draft
     }
     ...
     actionLayout {
         if capture.audioFilename != nil { ... }
         // When capture.state == .rejected, draft is nil, so committing/review buttons are skipped!
         Spacer(minLength: 0)
         Button("حذف", systemImage: "trash", role: .destructive) { deleting = true }
             .labelStyle(.iconOnly)
             .musaidiTouchTarget(minSize: 44)
     }
     ...
     .confirmationDialog("حذف هذه المحاولة؟", isPresented: $deleting, titleVisibility: .visible) {
         Button("حذف المحاولة والتسجيل", role: .destructive) { store.deleteCapture(id: capture.id) }
         Button("إلغاء", role: .cancel) {}
     }
     ```
   - Observation: Rejected captures have `draft == nil`. In `PendingRow`, there is NO primary action button for rejected captures. Only a 44pt trash icon is visible at the trailing edge, which opens an action sheet confirmation dialog before executing `store.deleteCapture(id: capture.id)`.

4. **RTL Behavior of SwiftUI `.swipeActions`:**
   - In Right-to-Left (RTL, Arabic locale `ar_SA`):
     - `HorizontalEdge.leading` corresponds to the **Right physical edge** (start of reading line).
     - `HorizontalEdge.trailing` corresponds to the **Left physical edge** (end of reading line).
     - Swiping from Right to Left triggers `.leading` swipe actions.
     - Swiping from Left to Right triggers `.trailing` swipe actions.
   - Matches Apple Reminders and Mail behavior in Arabic.

5. **Test and Build Verification:**
   - `bash scripts/test_core.sh` ran 32 tests in 5 suites: all 32 passed in 0.415 seconds (exit code 0).
   - Booted simulators check (`xcrun simctl list devices booted`): 0 simulators booted (host resources protected).

---

## 2. Logic Chain

1. **RTL Alignment Logic (From Observation 4):**
   - In Arabic layout (`.rightToLeft`), leading edge starts on the right.
   - For reminders, marking complete is the primary positive action, which Apple HIG and iOS native Reminders locate at the leading edge.
   - Therefore, `.swipeActions(edge: .leading, allowsFullSwipe: true)` maps to "إتمام" (Complete) with `Theme.success` tint and checkmark icon.
   - Trailing edge (left side) is reserved for secondary and destructive actions.
   - Therefore, `.swipeActions(edge: .trailing, allowsFullSwipe: false)` maps to "تأجيل" (Snooze) with `Theme.warning` and "حذف" (Delete) with `role: .destructive`.
   - Setting `allowsFullSwipe: false` on trailing prevents accidental deletion upon casual swipe.

2. **List vs ScrollView Integration Logic (From Observations 1 & 2):**
   - SwiftUI's `.swipeActions` is natively supported only on rows within `List` or `Form`.
   - Because `RemindersView` and `LibraryView` already use `List`, native `.swipeActions` works out of the box with zero custom gesture tracking or scroll interference.
   - To preserve clean card visuals without breaking swipe action clipping, rows should keep `.listRowBackground(Theme.surface)` and `.listRowSeparatorTint(Theme.border)` rather than placing `.musaidiCard()` inside list cells (which causes rectangular color bleeds across transparent cell margins).

3. **Rejected Capture Dismissal Logic (From Observation 3):**
   - A `.rejected` capture cannot be saved into a draft because it represents an invalid capture (multiple items).
   - It currently clutters the "بانتظار الإتمام" list on `HomeView` with an exclamation badge.
   - Requiring a confirmation dialog to delete an already-invalid capture introduces unnecessary user friction.
   - Adding a dedicated, prominent one-tap "استبعاد المحاولة" (`xmark.circle`) button in `actionLayout` plus an `xmark` dismiss button in the card header allows immediate clearing via `store.deleteCapture(id: capture.id)`.
   - Animating removal via `withAnimation`, playing `Haptics.playSelection()`, and announcing via `VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")` provides seamless multisensory completion.

---

## 3. Caveats

1. **`HomeView` Recent Items List:**
   - `HomeView.swift` renders its recent items in a `ScrollView`, not a `List`.
   - `.swipeActions` will not execute inside `ScrollView`. This is intentional and compliant with `PROJECT.md` Feature 10, which scopes native swipe actions specifically to `RemindersView` and `LibraryView`. `HomeView` relies on inline action buttons ("إكمال", "تأجيل", "تعديل", "حذف").
2. **Snooze Menu inside Swipe Actions:**
   - SwiftUI iOS 17 does not support embedded `Menu` views directly inside `.swipeActions`. Tapping "تأجيل" from swipe actions must trigger a presentation state (`snoozingItem = item`) which opens the snooze preset sheet.

---

## 4. Conclusion

1. **Feature 10:** Both `RemindersView` and `LibraryView` are fully primed for native `.swipeActions`.
   - In `RemindersView`:
     - Leading edge (Right in RTL): "إتمام" (`checkmark.circle.fill`, `Theme.success`, `allowsFullSwipe: true`).
     - Trailing edge (Left in RTL): "حذف" (`trash.fill`, destructive) and "تأجيل" (`clock.arrow.circlepath`, `Theme.warning`, `allowsFullSwipe: false`).
     - Completed tab (`finished == true`): Only trailing "حذف" is shown.
   - In `LibraryView`:
     - Leading edge (Right in RTL): "تعديل" (`pencil`, `Theme.action`).
     - Trailing edge (Left in RTL): "حذف" (`trash.fill`, destructive).
2. **Feature 12:** `PendingRow` for `.rejected` captures should be enhanced with:
   - One-tap "استبعاد المحاولة" button (`.buttonStyle(.bordered)`, `.tint(.secondary)`, 44pt touch target).
   - Header quick `xmark` dismiss button.
   - Immediate animated removal via `store.deleteCapture(id:)`, `Haptics.playSelection()`, and VoiceOver announcement.
   - Enabled text selection (`.textSelection(.enabled)`) for copying rejected text.
3. Full production-ready Swift implementations are documented in `exploration_report.md`.

---

## 5. Verification Method

1. **Core Domain Test Verification:**
   ```bash
   bash scripts/test_core.sh
   ```
   *Expected outcome:* 32/32 tests pass with exit code 0.
2. **Project Regeneration Verification:**
   ```bash
   python3 scripts/generate_project.py
   ```
   *Expected outcome:* Successfully rebuilds `Musaidi.xcodeproj` with updated source files.
3. **Inspection of Deliverable:**
   View `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_2/exploration_report.md`.
4. **Invalidation Conditions:**
   - Any modification that places `.musaidiCard()` inside a `List` cell (causes swipe action clipping artifacts).
   - Inverting `.leading` and `.trailing` in RTL (would place "إتمام" on the left and "حذف" on the right, violating Apple HIG for Arabic).
   - Adding a confirmation dialog to the one-tap dismissal of rejected captures (defeats the friction-free design of Feature 12).
