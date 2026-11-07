import Foundation

/// Canonical Arabic date formatter adhering to Musaidi design standards:
/// Gregorian calendar, `ar_SA@numbers=latn` locale with Western Latin numerals throughout.
public enum MusaidiDateFormatter {
    public static let locale = Locale(identifier: "ar_SA@numbers=latn")
    public static let calendar = Calendar(identifier: .gregorian)

    /// Formats a date using the standard Musaidi presentation style:
    /// full Arabic weekday name, day, full Arabic month name, and Latin hour:minute.
    public static func format(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar)
        style = style.weekday(.wide).day().month(.wide).hour().minute()
        return date.formatted(style)
    }
}

public extension Date {
    /// Returns the date formatted according to the standard Musaidi presentation style.
    var musaidiFormatted: String {
        MusaidiDateFormatter.format(self)
    }
}
