import Foundation
import Testing
@testable import MusaidiCore

@Suite struct MusaidiDateFormatterTests {

    @Test func testLocaleUsesArabicWithWesternNumerals() {
        let locale = MusaidiDateFormatter.locale
        #expect(locale.identifier == "ar_SA@numbers=latn")

        // Gregorian calendar format with Latin digits:
        let testDate = Date(timeIntervalSince1970: 1_700_000_000)
        let formatted = MusaidiDateFormatter.format(testDate)
        #expect(!formatted.isEmpty)

        // Ensure numerals 0-9 appear rather than Eastern Arabic digits
        let asciiDigits = CharacterSet(charactersIn: "0123456789")
        #expect(formatted.unicodeScalars.contains { asciiDigits.contains($0) })

        let easternArabicDigits = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩")
        #expect(!formatted.unicodeScalars.contains { easternArabicDigits.contains($0) })
    }

    @Test func testDateExtensionConvenienceMatchesFormatter() {
        let testDate = Date(timeIntervalSince1970: 1_700_000_500)
        #expect(testDate.musaidiFormatted == MusaidiDateFormatter.format(testDate))
    }

    @Test func testGregorianCalendarUsed() {
        #expect(MusaidiDateFormatter.calendar.identifier == .gregorian)
    }

    @Test func testKnownDateFormattingArabicWordsAndLatinDigits() {
        // Wednesday, November 15, 2023 at 22:13:20 UTC
        let fixedDate = Date(timeIntervalSince1970: 1_700_086_400)
        let formatted = MusaidiDateFormatter.format(fixedDate)

        // Should contain Arabic letters for weekday and month
        let arabicLetters = CharacterSet(charactersIn: "ابتثجحخدذرزسشصضطظعغفقكلمنهويالأإآءئؤ")
        #expect(formatted.unicodeScalars.contains { arabicLetters.contains($0) })

        // Digits in output must be purely ASCII Latin
        let asciiDigits = CharacterSet(charactersIn: "0123456789")
        let nonAsciiDigits = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹")
        #expect(formatted.unicodeScalars.contains { asciiDigits.contains($0) })
        #expect(!formatted.unicodeScalars.contains { nonAsciiDigits.contains($0) })
    }
}
