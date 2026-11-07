# Handoff Report: Quick Snooze Menu & Scheduling Exploration (Milestone 3)

## 1. Observation
- **`Musaidi/Views/ItemRow.swift:24-28`**: Currently implements snooze via a standard button:
  ```swift
  Button("تأجيل", systemImage: "clock.arrow.circlepath") {
      snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
      snoozing = true
  }
  .musaidiTouchTarget(minHeight: 44)
  ```
  This presents `.sheet(isPresented: $snoozing)` containing a `DatePicker` and `Button("تأجيل التذكير")` (lines 43–72). There are no preset choices.
- **`Musaidi/Views/ItemRow.swift:50-55`**: Snooze commit updates `draft.due` and calls:
  ```swift
  var draft = item.draft; draft.due = snoozeDate
  if await store.save(id: item.id, draft: draft) { snoozing = false }
  ```
- **`Musaidi/Services/AppStore.swift:271-302`**: `store.save(id:draft:)` executes `SavePipeline.save(...)`, triggers `Haptics.playSuccess()`, and broadcasts `VoiceOverAnnouncement.broadcast("تم حفظ التذكير")`.
- **`Sources/MusaidiCore/Proposal.swift:121-124`**: `ProposalValidator.validateForSave` enforces `guard let due = draft.due, due > now else { throw InputError.invalidDate }`. Any snooze calculation returning a date $\le$ current moment throws `InputError.invalidDate`.
- **`Musaidi/Services/NotificationService.swift:20, 40-42`**: Verifies `due > Date()` and schedules a `UNCalendarNotificationTrigger` with automatic cancellation of previously scheduled triggers.
- **`Musaidi/Services/Haptics.swift:116-127`**: `Haptics.playSelection()` is already implemented specifically for selection events (`UISelectionFeedbackGenerator`).
- **`Musaidi/Views/Theme.swift:205-217`**: Defines `.musaidiTouchTarget(minHeight: 44)` and `.musaidiSheetStyle()`.
- **`PROJECT.md:21, 64-70, 96-100`**: Defines Feature 9 ("Quick Snooze Presets Menu"), specifies presets (+1 hour, tonight 8pm, tomorrow 9am, custom date picker), notes `ItemRow.swift` is owned by M3/M4, and `AppStore.swift` is owned by M4.

## 2. Logic Chain
1. *From Observation in `ItemRow.swift:24-28` & `PROJECT.md:21`*: Replacing the current `Button("تأجيل", ...)` with a native SwiftUI `Menu` provides immediate 1-tap snoozing without disrupting the existing row layout.
2. *From Observation in `Proposal.swift:121-124`*: In `SavePipeline.save`, `due > now` is strictly validated. A static calculation of "Tonight 8:00 PM" when the current time is past 8:00 PM (e.g. 8:30 PM or 11:00 PM) would produce a date in the past, throwing `InputError.invalidDate`.
3. *From Logic Step 2*: "Tonight 8:00 PM" must be calculated dynamically at tap time via a safe calendar helper (`QuickSnooze.tonight8PM(from:) -> Date?`). When 8:00 PM today has passed, the option must be omitted or disabled, or roll forward to tomorrow 8:00 PM (`QuickSnooze.next8PM(from:) -> Date`).
4. *From Observation in `NotificationService.swift:36-41`*: "Tomorrow 9:00 AM" must use `Calendar.date(byAdding: .day, value: 1, to: date)` and `calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)` rather than raw seconds (`+86400`) to guarantee DST transitions (23h or 25h days) land squarely on wall-clock 9:00 AM.
5. *From Observation in `Haptics.swift:116-127`*: Invoking `Haptics.playSelection()` on preset tap provides tactile feedback, while `store.save` provides completion feedback (`Haptics.playSuccess()`).
6. *From Observation in `Theme.swift:205-217`*: Applying `.musaidiTouchTarget(minHeight: 44)` to the `Menu` label guarantees $\ge 44 \times 44\text{ pt}$ hit testing, and the custom sheet should adopt `.musaidiSheetStyle()`.
7. *From Observation in `ItemRow.swift:50-55` & `PROJECT.md:96-100`*: Calling `store.save(id: item.id, draft: draft)` directly inside `ItemRow` achieves complete functionality without modifying `AppStore.swift`, respecting milestone code ownership.

## 3. Caveats
- `Menu` dismissal animation in iOS 17 can occasionally conflict with immediate sheet modal presentation if both occur synchronously on the exact same runloop tick. The blueprint resolves this by dispatching the sheet presentation flag via `Task { @MainActor in snoozingCustom = true }`.
- In `RemindersView`, items are sorted by `\SavedItem.due`. Snoozing an item immediately repositions it in the list. This is standard SwiftUI / SwiftData behavior.
- No source files were modified during this exploration.

## 4. Conclusion
Feature 9 (Quick Snooze Menu & Scheduling) is fully specified and ready for implementation.
The solution consists of:
1. `QuickSnooze.swift`: A standalone, zero-dependency calendar utility calculating `plusOneHour`, `tonight8PM` (with safe past-time detection), `next8PM`, and `tomorrow9AM`.
2. `ItemRow.swift`: A drop-in replacement replacing the single snooze button with a native SwiftUI `Menu` offering the 3 quick presets, a divider, and the custom date picker sheet.
3. Full Arabic localization (`"بعد ساعة"`, `"مساء اليوم (٨ م)"`, `"صباح الغد (٩ ص)"`, `"تاريخ مخصص..."`), 44pt touch targets, and selection haptics.
4. Comprehensive test blueprint in `QuickSnoozeTests.swift`.

Detailed code blueprints are documented in `/Users/sakhr/projects/ai_voice_assistant/.agents/teamwork/teamwork_explorer_m3_1/exploration_report.md`.

## 5. Verification Method
1. **Unit Testing:**
   Add `MusaidiTests/QuickSnoozeTests.swift` (from Blueprint 4 in `exploration_report.md`) and run:
   ```bash
   xcodebuild test -scheme Musaidi -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest' -only-testing:MusaidiTests/QuickSnoozeTests
   ```
2. **Visual & Interactive Inspection:**
   - Tap "تأجيل" on an active reminder row in `RemindersView`: verify native `UIMenu` popover appears with the 4 options.
   - Verify minimum touch target is $\ge 44\text{ pt}$ and VoiceOver announces "تأجيل" with accessibility hint.
   - Tap "بعد ساعة": verify item due date increments by 1 hour, `Haptics.playSelection()` fires, and notification is updated.
   - Test after 8:00 PM: verify "مساء اليوم (٨ م)" handles the passed time gracefully (omitted/disabled, no past date errors).
   - Tap "تاريخ مخصص...": verify custom sheet opens with `.musaidiSheetStyle()`, Arabic calendar, and Latin numerals.
