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
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 14, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let tonight = QuickSnooze.tonight8PM(from: now, calendar: calendar)
        #expect(tonight != nil)

        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: tonight!)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 1)
        #expect(targetComponents.hour == 20)
        #expect(targetComponents.minute == 0)
        #expect(targetComponents.second == 0)
    }

    @Test func tonight8PMAfter8PMReturnsNil() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 20:30:00 (8:30 PM)
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 20, minute: 30, second: 0)
        let now = calendar.date(from: components)!

        let tonight = QuickSnooze.tonight8PM(from: now, calendar: calendar)
        #expect(tonight == nil)
    }

    @Test func tonight8PMAtExact8PMReturnsNil() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 20:00:00 (8:00:00 PM)
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 20, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let tonight = QuickSnooze.tonight8PM(from: now, calendar: calendar)
        #expect(tonight == nil)
    }

    @Test func next8PMBefore8PMReturnsTonight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 15:00:00 (3:00 PM)
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 15, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let next = QuickSnooze.next8PM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 1)
        #expect(targetComponents.hour == 20)
        #expect(targetComponents.minute == 0)
    }

    @Test func next8PMAfter8PMRollsToTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 21:00:00 (9:00 PM)
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 21, minute: 0, second: 0)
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
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 45, second: 0)
        let now = calendar.date(from: components)!

        let result = QuickSnooze.tomorrow9AM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 2)
        #expect(targetComponents.hour == 9)
        #expect(targetComponents.minute == 0)
    }

    @Test func tomorrow9AMFromEarlyMorningSchedulesNextDayAt9() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-11-01 02:30:00 (2:30 AM)
        let components = DateComponents(year: 2026, month: 11, day: 1, hour: 2, minute: 30, second: 0)
        let now = calendar.date(from: components)!

        let result = QuickSnooze.tomorrow9AM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        #expect(targetComponents.year == 2026)
        #expect(targetComponents.month == 11)
        #expect(targetComponents.day == 2)
        #expect(targetComponents.hour == 9)
        #expect(targetComponents.minute == 0)
    }

    @Test func tomorrow9AMAcrossYearBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Reference: 2026-12-31 18:00:00
        let components = DateComponents(year: 2026, month: 12, day: 31, hour: 18, minute: 0, second: 0)
        let now = calendar.date(from: components)!

        let result = QuickSnooze.tomorrow9AM(from: now, calendar: calendar)
        let targetComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: result)
        #expect(targetComponents.year == 2027)
        #expect(targetComponents.month == 1)
        #expect(targetComponents.day == 1)
        #expect(targetComponents.hour == 9)
        #expect(targetComponents.minute == 0)
    }
}
