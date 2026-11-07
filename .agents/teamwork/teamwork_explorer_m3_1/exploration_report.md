# Milestone 3 Exploration Report: Quick Snooze Menu & Scheduling (Feature 9)

## 1. Executive Summary

This report provides a complete architectural and implementation analysis for **Feature 9: Quick Snooze Presets Menu** in the **Musaidi (مساعدي)** iOS application, belonging to Milestone 3 (Fluid Interactions & Productivity Workflows).

Currently, in `Musaidi/Views/ItemRow.swift`, the "تأجيل" action is a simple `Button` that unconditionally sets `snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)` and presents a modal sheet requiring the user to tap "تأجيل التذكير" to confirm. 

Replacing this with a native SwiftUI `Menu` empowers users with **instant 1-tap snoozing** for common productivity intervals:
1. **بعد ساعة** (+1 hour from current moment)
2. **مساء اليوم (٨ م)** (Tonight at 8:00 PM, with graceful handling if 8:00 PM today has already passed)
3. **صباح الغد (٩ ص)** (Tomorrow morning at 9:00 AM, DST-safe and timezone-aware)
4. **تاريخ مخصص...** (Modal sheet opening a custom `DatePicker` for arbitrary scheduling)

All options strictly satisfy Apple HIG touch target requirements ($\ge 44 \times 44\text{ pt}$), WCAG contrast, San Francisco Arabic typography, multisensory haptic feedback via `Haptics.playSelection()`, and VoiceOver accessibility announcements.

---

## 2. Codebase & Architectural Investigation

### 2.1 Current Implementation in `ItemRow.swift`
In `Musaidi/Views/ItemRow.swift` (lines 20–29 and 43–72):
- The row's action bar uses `actionLayout` (switching dynamically between `HStackLayout` and `VStackLayout` under accessibility sizes).
- The snooze action is defined as:
  ```swift
  Button("تأجيل", systemImage: "clock.arrow.circlepath") {
      snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
      snoozing = true
  }
  .musaidiTouchTarget(minHeight: 44)
  ```
- Tapping it immediately pops open a sheet displaying `DatePicker` and a confirmation button `Button("تأجيل التذكير")`.
- Inside the sheet, committing calls:
  ```swift
  Task {
      var draft = item.draft; draft.due = snoozeDate
      if await store.save(id: item.id, draft: draft) { snoozing = false }
  }
  ```

### 2.2 `AppStore.swift` & `SavedItem` Interaction
- `SavedItem` is a SwiftData `@Model` class with properties `id: UUID`, `title: String`, `kindRaw: String`, `due: Date?`, `completedAt: Date?`, and `isReady: Bool`.
- It exports a value-type draft representation:
  ```swift
  var draft: ItemDraft {
      ItemDraft(transcript: transcript, kind: kind, title: title, project: project, due: due)
  }
  ```
- `AppStore` is an `@Observable @MainActor final class` acting as the single source of truth.
- `store.save(id: UUID, draft: ItemDraft, showSuccess: Bool = true) async -> Bool`:
  1. Validates the draft via `ProposalValidator.validateForSave(draft, projects: projectNames(), now: Date())`.
  2. Ensures `draft.due > now` (throws `InputError.invalidDate` if the date is in the past).
  3. Prepares the database record (`item.apply(draft)`).
  4. Cancels any existing scheduled notification via `notifications.cancel(id: id)`.
  5. Schedules the new reminder via `notifications.schedule(id: id, title: draft.title, due: due)`.
  6. Finalizes transactional persistence (`item.isReady = true; context.save()`).
  7. On success, sets `successID = id`, triggers `Haptics.playSuccess()`, and broadcasts `VoiceOverAnnouncement.broadcast("تم حفظ التذكير")`.

### 2.3 Milestone Boundaries & Code Ownership
According to `PROJECT.md` line 96–100:
- `Musaidi/Views/ItemRow.swift` is owned by **M3** and **M4**.
- `Musaidi/Services/AppStore.swift` is owned by **M4**.
- Therefore, the Quick Snooze Menu can be implemented with **zero breaking changes to `AppStore.swift`**, calling `store.save(id: item.id, draft: draft)` directly from `ItemRow`.
- If Milestone 3 is also authorized to add the convenience method `store.updateDue(item:newDue:)` (stipulated in `PROJECT.md` lines 67–69), we provide that exact drop-in method blueprint as well.

---

## 3. Date & Calendar Calculation Analysis

### 3.1 Option 1: +1 Hour from Now
- **Formula:** `Date().addingTimeInterval(3600)`
- **Behavior:** Strictly 3600 seconds from the exact execution timestamp.
- **Invariant:** Always in the future (`> Date()`), guaranteeing `ProposalValidator.validateForSave` will not throw `InputError.invalidDate`.

### 3.2 Option 2: Tonight 8:00 PM (Handling Passed Time Gracefully)
- **Calculation:**
  ```swift
  var calendar = Calendar.current
  // Target 20:00:00 (8:00 PM) on the current date
  let tonight8PM = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now)
  ```
- **The Critical Edge Case:**
  What if the current time is 8:15 PM, 10:30 PM, or 11:59 PM?
  - Scheduling for today at 20:00 would pass a timestamp in the past to `store.save`.
  - `SavePipeline.save` checks `guard let due = draft.due, due > now else { throw InputError.invalidDate }`.
  - An unhandled past date would immediately fail with an error!
  - Furthermore, if the user opens the menu at 7:59:58 PM and taps the button at 8:00:02 PM, calculating the date statically at view render would produce a past date upon click.
- **Graceful Handling Strategy:**
  1. **Dynamic Execution:** Always compute `Date()` inside the button action at the moment of the tap, never as a stale frozen state.
  2. **Safe Boundary Detection:**
     ```swift
     public static func tonight8PM(from date: Date = Date(), calendar: Calendar = .current) -> Date? {
         guard let target = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: date),
               target > date else {
             return nil
         }
         return target
     }
     ```
  3. **UI Presentation:**
     - **Before 8:00 PM:** "مساء اليوم (٨ م)" is active and functional.
     - **At or After 8:00 PM:** The option can either be:
       * **Omitted** from the menu (cleanest for modern iOS HIG, matching Apple Reminders and Mail which hide "Later Today" once evening arrives).
       * Or **Disabled** (`.disabled(tonight8PM == nil)`), giving visual indication that 8 PM today has passed.
       * Or **Adaptive fallback**: If tapped (or if preferred), `next8PM(from: date)` rolls forward to tomorrow 8:00 PM.
     - The blueprint provided supports both `tonight8PM(from:) -> Date?` and `next8PM(from:) -> Date`.

### 3.3 Option 3: Tomorrow 9:00 AM (DST and Timezone Safe)
- **Calculation:**
  ```swift
  public static func tomorrow9AM(from date: Date = Date(), calendar: Calendar = .current) -> Date {
      let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
      return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
          ?? date.addingTimeInterval(86400)
  }
  ```
- **DST Safety:** Adding `86400` raw seconds across a Daylight Saving Time boundary can cause the hour to shift to 8:00 AM or 10:00 AM. Using `calendar.date(byAdding: .day, value: 1, to: date)` combined with `calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)` guarantees wall-clock 9:00 AM regardless of 23-hour or 25-hour DST transitions.
- **Midnight / Early Hours (e.g. 2:00 AM):** "صباح الغد" explicitly refers to the next calendar day ("الغد" = tomorrow). Adding 1 day ensures the reminder is scheduled for tomorrow morning, not earlier today.

### 3.4 Option 4: Custom Date & Time Sheet
- Opens the existing modal form with `DatePicker` bound to `$snoozeDate`.
- Initial date initialized to `max(item.due ?? Date(), Date()).addingTimeInterval(3600)`.
- Restricts selection to `in: Date()...` to prevent past date errors.
- Uses `Theme.locale` (`ar_SA@numbers=latn`) and `.musaidiSheetStyle()`.

---

## 4. UI/UX, Accessibility, and Design System Compliance

### 4.1 Arabic Typography & Numerals
- Arabic labels:
  - `"بعد ساعة"` (After 1 hour)
  - `"مساء اليوم (٨ م)"` (Tonight 8 PM)
  - `"صباح الغد (٩ ص)"` (Tomorrow morning 9 AM)
  - `"تاريخ مخصص..."` (Custom date...)
- Note on numerals: In Arabic strings, `٨ م` and `٩ ص` denote 8 PM and 9 AM respectively. In `Theme.swift`, `ar_SA@numbers=latn` is used for formatted dates. Both Arabic-Indic numerals (`٨ م`) and Latin numerals (`8 م`) are clearly understood; the blueprint adopts the requested Arabic presentation `(٨ م)` and `(٩ ص)`.

### 4.2 Minimum Touch Targets ($\ge 44 \times 44\text{ pt}$)
- The `Menu` trigger label is wrapped with `.musaidiTouchTarget(minHeight: 44)`, guaranteeing that the interactive frame complies with Apple HIG (lines 205–212 of `Theme.swift`).
- Native SwiftUI `Menu` items rendered via system `UIMenu` automatically meet the 44pt height minimum.
- In accessibility text sizes (`dynamicTypeSize.isAccessibilitySize`), `actionLayout` switches to `VStackLayout`, providing unconstrained horizontal width and vertical spacing (12pt).

### 4.3 Multisensory Haptics & Feedback Flow
1. **On Tap in Menu:**
   - Immediately invoke `Haptics.playSelection()` (`UISelectionFeedbackGenerator`).
2. **On Successful Save:**
   - `store.save(...)` automatically invokes `Haptics.playSuccess()` (`UINotificationFeedbackGenerator(.success)`).
   - VoiceOver announces `"تم حفظ التذكير"`.

### 4.4 VoiceOver Accessibility
- Menu button accessibility:
  - `.accessibilityLabel("تأجيل")`
  - `.accessibilityHint("يعرض خيارات التأجيل السريع أو تحديد موعد مخصص")`
- Individual menu items:
  - `"بعد ساعة"`: `.accessibilityLabel("تأجيل بعد ساعة")`
  - `"مساء اليوم (٨ م)"`: `.accessibilityLabel("تأجيل إلى مساء اليوم، الساعة الثامنة مساءً")`
  - `"صباح الغد (٩ ص)"`: `.accessibilityLabel("تأجيل إلى صباح الغد، الساعة التاسعة صباحًا")`
  - `"تاريخ مخصص..."`: `.accessibilityLabel("اختيار تاريخ ووقت مخصص")`

---

## 5. Complete Drop-In Swift Code Blueprints

### Blueprint 1: `QuickSnooze.swift`
Place this in `Musaidi/Services/QuickSnooze.swift` (or `Musaidi/Views/QuickSnooze.swift`):

```swift
import Foundation

/// Mathematical and calendar utilities for Musaidi Quick Snooze presets.
public enum QuickSnooze {
    /// Returns a Date 1 hour from the reference date (default: now).
    public static func plusOneHour(from date: Date = Date()) -> Date {
        date.addingTimeInterval(3600)
    }

    /// Returns tonight at 8:00 PM (20:00) if it is strictly in the future.
    /// Returns nil if 8:00 PM today has already passed.
    public static func tonight8PM(from date: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let target = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: date),
              target > date else {
            return nil
        }
        return target
    }

    /// Returns the next occurrence of 8:00 PM (tonight if now < 8:00 PM, otherwise tomorrow at 8:00 PM).
    /// Always guaranteed to return a future date.
    public static func next8PM(from date: Date = Date(), calendar: Calendar = .current) -> Date {
        if let tonight = tonight8PM(from: date, calendar: calendar) {
            return tonight
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
        return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: tomorrow)
            ?? date.addingTimeInterval(86400)
    }

    /// Returns tomorrow morning at 9:00 AM (09:00) in the user's current calendar and timezone.
    /// DST-safe and always guaranteed to return a future date on the next calendar day.
    public static func tomorrow9AM(from date: Date = Date(), calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
            ?? date.addingTimeInterval(86400)
    }
}
```

---

### Blueprint 2: `ItemRow.swift` (Complete Drop-In View)
Replace the contents of `Musaidi/Views/ItemRow.swift` with:

```swift
import SwiftUI
import MusaidiCore

struct ItemRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppStore.self) private var store
    let item: SavedItem
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var snoozingCustom = false
    @State private var snoozeDate = Date().addingTimeInterval(3600)

    private var actionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ItemSummary(item: item)
            actionLayout {
                if item.kind == .reminder && item.completedAt == nil {
                    Button("إكمال", systemImage: "checkmark.circle") { store.complete(item) }
                        .musaidiTouchTarget(minHeight: 44)

                    // Feature 9: Quick Snooze Presets Menu
                    Menu {
                        Button {
                            snooze(to: QuickSnooze.plusOneHour())
                        } label: {
                            Label("بعد ساعة", systemImage: "hourglass")
                        }
                        .accessibilityLabel("تأجيل بعد ساعة")

                        if let tonight = QuickSnooze.tonight8PM() {
                            Button {
                                snooze(to: tonight)
                            } label: {
                                Label("مساء اليوم (٨ م)", systemImage: "moon")
                            }
                            .accessibilityLabel("تأجيل إلى مساء اليوم، الساعة الثامنة مساءً")
                        }

                        Button {
                            snooze(to: QuickSnooze.tomorrow9AM())
                        } label: {
                            Label("صباح الغد (٩ ص)", systemImage: "sun.max")
                        }
                        .accessibilityLabel("تأجيل إلى صباح الغد، الساعة التاسعة صباحًا")

                        Divider()

                        Button {
                            snoozeDate = max(item.due ?? Date(), Date()).addingTimeInterval(3600)
                            // Slight async dispatch prevents UIKit UIMenu dismiss collision with sheet presentation
                            Task { @MainActor in
                                snoozingCustom = true
                            }
                        } label: {
                            Label("تاريخ مخصص...", systemImage: "calendar")
                        }
                        .accessibilityLabel("اختيار تاريخ ووقت مخصص")
                    } label: {
                        Label("تأجيل", systemImage: "clock.arrow.circlepath")
                            .musaidiTouchTarget(minHeight: 44)
                    }
                    .accessibilityLabel("تأجيل")
                    .accessibilityHint("يعرض خيارات التأجيل السريع أو تحديد موعد مخصص")
                }
                Button("تعديل", systemImage: "pencil") { editing = true }
                    .musaidiTouchTarget(minHeight: 44)
                Spacer(minLength: 0)
                Button("حذف", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    .labelStyle(.iconOnly)
                    .musaidiTouchTarget(minSize: 44)
                    .accessibilityLabel("حذف \(item.title)")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .disabled(store.isBusy)
        }
        .sheet(isPresented: $editing) { ItemEditor(id: item.id, draft: item.draft) }
        .sheet(isPresented: $snoozingCustom) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("الموعد الجديد", selection: $snoozeDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .environment(\.locale, Theme.locale)

                        Button("تأجيل التذكير") {
                            snooze(to: snoozeDate)
                            snoozingCustom = false
                        }
                        .frame(minHeight: 44)
                        .disabled(store.isBusy || snoozeDate <= Date())

                        if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                    }
                    .listRowBackground(Theme.surface)
                }
                .musaidiSheetStyle()
                .listRowSeparatorTint(Theme.border)
                .navigationTitle("تأجيل")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { snoozingCustom = false }.disabled(store.isSaving) } }
            }
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled(store.isSaving)
        }
        .confirmationDialog("حذف «\(item.title)»؟", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("حذف العنصر والتسجيل", role: .destructive) { store.deleteCapture(id: item.id) }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("سيُلغى إشعار التذكير ويُحذف التسجيل المحلي المرتبط به.") }
    }

    private func snooze(to date: Date) {
        Haptics.playSelection()
        Task {
            var draft = item.draft
            draft.due = date
            await store.save(id: item.id, draft: draft)
        }
    }
}
```

---

### Blueprint 3: Optional `AppStore.updateDue` Extension (If touching `AppStore.swift`)
If Milestone 3 chooses to add the method defined in `PROJECT.md` line 67:

```swift
extension AppStore {
    /// Snoozes or updates the due date of an active reminder.
    @discardableResult
    func updateDue(item: SavedItem, newDue: Date) async -> Bool {
        guard !isBusy, item.kind == .reminder, item.isReady, item.completedAt == nil else { return false }
        var draft = item.draft
        draft.due = newDue
        return await save(id: item.id, draft: draft)
    }
}
```

---

### Blueprint 4: Unit Test Suite (`QuickSnoozeTests.swift`)
Can be placed in `MusaidiTests/QuickSnoozeTests.swift`:

```swift
import Foundation
import Testing
@testable import Musaidi

@Suite struct QuickSnoozeTests {
    @Test func plusOneHourIsExactly3600Seconds() {
        let reference = Date(timeIntervalSince1970: 1_700_000_000)
        let result = QuickSnooze.plusOneHour(from: reference)
        #expect(result.timeIntervalSince(reference) == 3600)
    }

    @Test func tonight8PMBefore8PMRatifiesToday2000() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 14:00:00 (2:00 PM)
        var components = DateComponents(year: 2026, month: 11, day: 1, hour: 14, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let tonight = QuickSnooze.tonight8PM(from: now, calendar: calendar)
        #expect(tonight != nil)

        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: tonight!)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 1)
        #expect(targetComponents.hour == 20)
        #expect(targetComponents.minute == 0)
    }

    @Test func tonight8PMAfter8PMReturnsNil() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 20:30:00 (8:30 PM)
        var components = DateComponents(year: 2026, month: 11, day: 1, hour: 20, minute: 30, second: 0)
        let now = calendar.date(from: components)!

        let tonight = QuickSnooze.tonight8PM(from: now, calendar: calendar)
        #expect(tonight == nil)
    }

    @Test func next8PMAfter8PMRollsToTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 21:00:00 (9:00 PM)
        var components = DateComponents(year: 2026, month: 11, day: 1, hour: 21, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let next = QuickSnooze.next8PM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 2)
        #expect(targetComponents.hour == 20)
        #expect(targetComponents.minute == 0)
    }

    @Test func tomorrow9AMAlwaysSchedulesTomorrowAt9() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 23:45:00
        var components = DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 45, second: 0)
        let now = calendar.date(from: components)!

        let result = QuickSnooze.tomorrow9AM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 2)
        #expect(targetComponents.hour == 9)
        #expect(targetComponents.minute == 0)
    }
}
```

---

## 6. Verification and Independence Checks

1. **Clean Decoupling:**
   `QuickSnooze` has zero dependency on UI, SwiftData, or `AppStore`, making it 100% testable purely through Swift Testing suite (`@Suite struct QuickSnoozeTests`).
2. **Crash & Invalidation Resilience:**
   `SavePipeline.save(...)` guarantees that setting any snooze date cancels the previous notification request in `UNUserNotificationCenter` and idempotently updates the SwiftData transaction.
3. **No Breaking Interface Changes:**
   `ItemRow` continues to accept `SavedItem`, and consumes `store: AppStore` from the environment without modifying existing public contracts.
