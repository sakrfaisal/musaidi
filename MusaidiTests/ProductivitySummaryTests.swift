import Foundation
import Testing
import MusaidiCore
@testable import Musaidi

@Suite struct ProductivitySummaryTests {

    @Test func testEmptyItemsProducesZeroCounts() {
        let summary = ProductivitySummary(items: [])
        #expect(summary.dueCount == 0)
        #expect(summary.completedCount == 0)
        #expect(summary.overdueCount == 0)
        #expect(summary.nextReminder == nil)
    }

    @Test func testDueTodayAndCompletedTodaySegregation() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12, minute: 0, second: 0))!
        let due1 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 14, minute: 0, second: 0))!
        let due2 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 17, minute: 0, second: 0))!
        let overdueDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 10, minute: 0, second: 0))!
        let completedToday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9, minute: 30, second: 0))!

        // Item 1: due today at 14:00 (upcoming)
        let item1 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "1", kind: .reminder, title: "مهمة 1", project: nil, due: due1))
        item1.isReady = true

        // Item 2: due today at 17:00 (upcoming)
        let item2 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "2", kind: .reminder, title: "مهمة 2", project: nil, due: due2))
        item2.isReady = true

        // Item 3: completed today
        let item3 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "3", kind: .reminder, title: "مهمة 3", project: nil, due: due1))
        item3.isReady = true
        item3.completedAt = completedToday

        // Item 4: overdue (from yesterday)
        let item4 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "4", kind: .reminder, title: "مهمة 4", project: nil, due: overdueDate))
        item4.isReady = true

        // Item 5: note (not reminder)
        let item5 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "5", kind: .note, title: "ملاحظة", project: nil, due: nil))
        item5.isReady = true

        // Item 6: unready item (in progress)
        let item6 = SavedItem(id: UUID(), draft: ItemDraft(transcript: "6", kind: .reminder, title: "غير جاهز", project: nil, due: due1))
        item6.isReady = false

        let items = [item1, item2, item3, item4, item5, item6]
        let summary = ProductivitySummary(items: items, now: now, calendar: calendar)

        #expect(summary.dueCount == 2)
        #expect(summary.completedCount == 1)
        #expect(summary.overdueCount == 1)
        #expect(summary.nextReminder?.id == item1.id)
    }

    @Test func testNextReminderSelectsEarliestUpcoming() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 10, minute: 0, second: 0))!
        let later = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 16, minute: 0, second: 0))!
        let sooner = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 11, minute: 30, second: 0))!

        let itemLater = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Later", kind: .reminder, title: "Later", project: nil, due: later))
        itemLater.isReady = true

        let itemSooner = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Sooner", kind: .reminder, title: "Sooner", project: nil, due: sooner))
        itemSooner.isReady = true

        let summary = ProductivitySummary(items: [itemLater, itemSooner], now: now, calendar: calendar)
        #expect(summary.nextReminder?.id == itemSooner.id)
    }
}
