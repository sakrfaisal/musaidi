import Foundation

/// Mathematical and calendar utilities for Musaidi Quick Snooze presets.
public enum QuickSnooze {
    /// Returns a Date exactly 1 hour (3600 seconds) from the reference date (default: now).
    public static func plusOneHour(from date: Date = Date()) -> Date {
        date.addingTimeInterval(3600)
    }

    /// Returns tonight at 8:00 PM (20:00:00) if it is strictly in the future.
    /// Returns nil if 8:00 PM today has already arrived or passed.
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

    /// Returns tomorrow morning at 9:00 AM (09:00:00) in the given calendar and timezone.
    /// DST-safe and always guaranteed to return a future date on the next calendar day.
    public static func tomorrow9AM(from date: Date = Date(), calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
            ?? date.addingTimeInterval(86400)
    }
}
