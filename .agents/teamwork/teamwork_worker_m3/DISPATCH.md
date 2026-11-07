## 2026-11-01T13:42:42Z

You are a Worker agent implementing Milestone 3: Fluid Interactions & Productivity Workflows in Musaidi (مساعدي) iOS app.

Working Directory: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_worker_m3/
Project Root: /Users/sakhr/projects/ai_voice_assistant
Original Request: /Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/ORIGINAL_REQUEST.md
Project Scope: /Users/sakhr/projects/ai_voice_assistant/PROJECT.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Context & Blueprints from Explorers:
- Explorer 1 (Quick Snooze): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_1/exploration_report.md`
- Explorer 2 (Swipe Actions & Dismissal): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_2/exploration_report.md`
- Explorer 3 (Search & Filter): `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_3/exploration_report.md`

Your Exclusive File Write Ownership:
- `Sources/MusaidiCore/SearchMatcher.swift` (create new)
- `Musaidi/Services/QuickSnooze.swift` (create new)
- `Musaidi/Views/FilterChip.swift` (create new)
- `Musaidi/Views/ItemRow.swift` (modify)
- `Musaidi/Views/RemindersView.swift` (modify)
- `Musaidi/Views/LibraryView.swift` (modify)
- `Musaidi/Views/PendingRow.swift` (modify)
- `Tests/MusaidiCoreTests/ArabicSearchMatcherTests.swift` (create new)
- `MusaidiTests/QuickSnoozeTests.swift` (create new)

Implementation Requirements:

1. Feature 9: Quick Snooze Menu & Scheduling
   - Implement `Musaidi/Services/QuickSnooze.swift`:
     - Calendar math: `plusOneHour(from:)`, `tonight8PM(from:)` (safely handling past 8:00 PM: if current time is past 8:00 PM, return next day 8:00 PM or handle smoothly without producing past dates), `tomorrow9AM(from:)` (DST-safe calendar day addition).
   - In `Musaidi/Views/ItemRow.swift`:
     - Replace the single "تأجيل" button with a native SwiftUI `Menu("تأجيل", systemImage: "clock.arrow.circlepath")` offering:
       - "بعد ساعة"
       - "مساء اليوم (٨ م)" (or "مساء الغد (٨ م)" if past 8pm)
       - "صباح الغد (٩ ص)"
       - Divider()
       - "تاريخ مخصص..." -> opens sheet with DatePicker and `.musaidiSheetStyle()`
     - Each option triggers `Haptics.playSelection()`, sets `draft.due`, and calls `store.save(id: item.id, draft: draft)`.
     - Ensure minimum 44x44pt touch targets (`.musaidiTouchTarget(minHeight: 44)`).

2. Feature 10: Native Swipe Actions (`.swipeActions`)
   - In `Musaidi/Views/RemindersView.swift`:
     - Leading edge (Right side in Arabic RTL): "إتمام" (`checkmark.circle.fill`, `Theme.success`, `allowsFullSwipe: true`, calling `store.complete(item)`).
     - Trailing edge (Left side in Arabic RTL): "حذف" (`trash.fill`, `role: .destructive`, calling `store.deleteCapture(id: item.id)`) and "تأجيل" (`clock.arrow.circlepath`, `Theme.warning`, `allowsFullSwipe: false`, opening snooze sheet for the swiped item).
     - In completed tab (`finished == true`), trailing edge only has "حذف".
   - In `Musaidi/Views/LibraryView.swift`:
     - Leading edge (Right side in Arabic RTL): "تعديل" (`pencil`, `Theme.action`).
     - Trailing edge (Left side in Arabic RTL): "حذف" (`trash.fill`, `role: .destructive`).
   - Preserve clean card visuals (`.listRowBackground(Theme.surface)`, `.listRowSeparatorTint(Theme.border)`).

3. Feature 11: Instant Search & Filter
   - Implement `Sources/MusaidiCore/SearchMatcher.swift`:
     - `String.normalizedArabicForSearch() -> String` (7-step normalizer: Latin case/diacritic folding, Tashkeel/combining marks removal, Tatweel removal, Alef variations normalization أ/إ/آ/ٱ -> ا, Teh Marbuta ة -> ه, Alef Maksura ى -> ي, Eastern ٠-٩ & Persian ۰-۹ numerals to Latin 0-9).
     - Multi-token search matching logic `matchesArabicQuery(title:transcript:project:kindLabel:query:) -> Bool`.
   - Implement `Musaidi/Views/FilterChip.swift`:
     - Horizontal capsule chips meeting 44pt touch targets (`.musaidiTouchTarget(minHeight: 44)`).
   - In `Musaidi/Views/RemindersView.swift` & `Musaidi/Views/LibraryView.swift`:
     - Add `@State private var searchText = ""` and `@State private var selectedProject: String? = nil`.
     - Add `.searchable(text: $searchText, prompt: ...)` in Arabic ("ابحث في التذكيرات..." and "ابحث في الملاحظات والمكتبة...").
     - Add horizontal project filter chips when projects exist.
     - Add empty state for no search results ("لم يتم العثور على نتائج تطابق '\(searchText)'").

4. Feature 12: Dismiss Rejected Captures
   - In `Musaidi/Views/PendingRow.swift`:
     - When `capture.state == .rejected`, add a prominent one-tap "استبعاد المحاولة" button (`xmark.circle`) in `actionLayout` and an `xmark` header button.
     - Direct deletion via `store.deleteCapture(id: capture.id)` with animation, `Haptics.playSelection()`, and `VoiceOverAnnouncement.broadcast("تم استبعاد المحاولة")`.
     - Enable `.textSelection(.enabled)` for copying rejected text.

5. Unit Tests:
   - Create `Tests/MusaidiCoreTests/ArabicSearchMatcherTests.swift` testing the 14 normalization cases and multi-field queries.
   - Create `MusaidiTests/QuickSnoozeTests.swift` testing calendar calculations.

Verification steps required before submitting:
1. Run `python3 scripts/generate_project.py` to regenerate the project with new files.
2. Run `bash scripts/test_core.sh` to ensure all tests pass.
3. Build the Xcode project sequentially:
   `xcodebuild -project Musaidi.xcodeproj -scheme Musaidi -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -jobs 1 build`
4. Confirm zero booted simulators (`xcrun simctl list devices booted`).
