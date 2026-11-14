import Foundation
import Testing
@testable import MusaidiCore

@Suite("Milestone 3 Adversarial Stress & Empirical Verification")
struct M3AdversarialStressTests {

    // MARK: - 1. StructuredNotesExtractor: Boundary & ReDoS Stress

    @Test("ReDoS stress: 1,000 pathological lines do not stall regex engine")
    func testReDoSPathologicalLengths() {
        let longHyphens = String(repeating: "- [ ] مهمة مكررة لفحص الأداء \n", count: 1000)
        let startTime = Date()
        let items = StructuredNotesExtractor.extract(from: longHyphens)
        let elapsed = Date().timeIntervalSince(startTime)

        #expect(items.count == 1000)
        #expect(elapsed < 0.5, "Parsing 1,000 bullets took \(elapsed)s (must be < 500ms)")

        // Pathological repeated delimiters on single long line (50,000 chars)
        let pathologicalDelimiters = String(repeating: "--- * • [ ] 1. 2) : - نص ", count: 2000)
        let pathStart = Date()
        _ = StructuredNotesExtractor.extract(from: pathologicalDelimiters)
        let pathElapsed = Date().timeIntervalSince(pathStart)
        #expect(pathElapsed < 0.5, "Pathological delimiters took \(pathElapsed)s (must be < 500ms)")
    }

    @Test("Boundary length: strictly rejects < 16 chars and accepts >= 16 chars")
    func testBoundaryLengths() {
        // 15 characters exactly:
        let exactly15 = "- بند 1\n- بند 2" // 15 chars
        #expect(exactly15.count == 15)
        #expect(StructuredNotesExtractor.extract(from: exactly15).isEmpty, "Must reject 15 chars")

        // 16 characters exactly:
        let exactly16 = "- بند 1\n- بند 22" // 16 chars
        #expect(exactly16.count == 16)
        let items16 = StructuredNotesExtractor.extract(from: exactly16)
        #expect(items16 == ["بند 1", "بند 22"], "Must accept 16 chars")
    }

    @Test("Empty, whitespace, tabs, and multiline newlines")
    func testWhitespaceAndEmpty() {
        #expect(StructuredNotesExtractor.extract(from: "").isEmpty)
        #expect(StructuredNotesExtractor.extract(from: "   \t\n\r\n   ").isEmpty)
        #expect(StructuredNotesExtractor.extractChecklist(from: "   ") == nil)
    }

    @Test("Long unstructured narrative text (5,000 words) without lists returns empty swiftly")
    func testLongUnstructuredNarrativeReturnsEmpty() {
        let sentence = "هذا تفريغ صوتي عادي يتحدث فيه المتكلم عن ذكرياته ورحلته الطويلة دون أي ترتيب أو نقاط أو تعداد. "
        let longText = String(repeating: sentence, count: 50) // ~5000 chars
        let start = Date()
        let items = StructuredNotesExtractor.extract(from: longText)
        let elapsed = Date().timeIntervalSince(start)

        #expect(items.isEmpty)
        #expect(elapsed < 0.05, "Scanning 5000 chars of unstructured narrative took \(elapsed)s (must be < 50ms)")
    }

    // MARK: - 2. StructuredNotesExtractor: Mixed Markers & Checkboxes

    @Test("Mixed bullet styles across lines including indented bullets")
    func testMixedBulletMarkers() {
        let mixed = """
          - أول مهمة مع مسافة بادئة
        \t* ثاني مهمة مع تاب
        • ثالث مهمة يونيكود
        1. رابع مهمة لاتينية
        ٢) خامس مهمة بأرقام مشرقية
        6- سادس مهمة بشرطة
        """
        let items = StructuredNotesExtractor.extract(from: mixed)
        #expect(items == ["أول مهمة مع مسافة بادئة", "ثاني مهمة مع تاب", "ثالث مهمة يونيكود", "رابع مهمة لاتينية", "خامس مهمة بأرقام مشرقية", "سادس مهمة بشرطة"])
    }

    @Test("Checkbox variants: upper, lower, empty, and internal brackets")
    func testCheckboxVariations() {
        let transcript = """
        - [ ] مهمة غير منجزة
        - [x] مهمة مكتملة صغيرة
        - [X] مهمة مكتملة كبيرة
        - مهمة مع [ملاحظات بين أقواس] بداخلها
        * [x] مهمة بنجمة ومربع اختيار
        """
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.count == 5)
        #expect(items[0] == "مهمة غير منجزة")
        #expect(items[1] == "مهمة مكتملة صغيرة")
        #expect(items[2] == "مهمة مكتملة كبيرة")
        #expect(items[3] == "مهمة مع [ملاحظات بين أقواس] بداخلها")
        #expect(items[4] == "مهمة بنجمة ومربع اختيار")
    }

    @Test("Emojis in bullet points and line content")
    func testEmojisInItems() {
        let transcript = """
        - 🚀 إطلاق الميزة الجديدة للمساعد
        - 📦 تجهيز الشحنة والتغليف
        - 🍎 شراء تفاح وبرتقال 🍊
        """
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.count == 3)
        #expect(items[0] == "🚀 إطلاق الميزة الجديدة للمساعد")
        #expect(items[1] == "📦 تجهيز الشحنة والتغليف")
        #expect(items[2] == "🍎 شراء تفاح وبرتقال 🍊")
    }

    // MARK: - 3. StructuredNotesExtractor: Arabic Dialect & Ordinals

    @Test("Ordinal variations: Teh Marbuta vs Heh in phrases")
    func testOrdinalPhrasesTehMarbutaAndHeh() {
        let transcript = "النقطه الاولى: مراجعه التقرير النقطه الثانيه: اعتماد الميزانيه"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["مراجعه التقرير", "اعتماد الميزانيه"])
    }

    @Test("Dialect ordinal variants: الشيء الأول والشيء الثاني")
    func testDialectOrdinalsAlSheyAlAwal() {
        let transcript = "الشيء الأول: تجديد اشتراك الإنترنت الشيء الثاني: دفع فاتورة الكهرباء"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["تجديد اشتراك الإنترنت", "دفع فاتورة الكهرباء"])
    }

    @Test("Spoken ordinals with Egyptian / Levantine / Gulf filler words")
    func testFillerWordsStripping() {
        let transcript = "أولاً: أنه نروح البنك ثانياً: برضه نجيب الفلوس ثالثاً: كمان نسدد الرسوم"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["نروح البنك", "نجيب الفلوس", "نسدد الرسوم"])
    }

    @Test("Single ordinal behavior: أولاً succeeds alone; ثانياً alone returns empty")
    func testSingleOrdinalBehavior() {
        let awalanOnly = "أولاً: الاتصال بالمهندس لطلب تعديل المخطط الإنشائي للمبنى"
        let awalanItems = StructuredNotesExtractor.extract(from: awalanOnly)
        #expect(awalanItems == ["الاتصال بالمهندس لطلب تعديل المخطط الإنشائي للمبنى"])

        let thaniyanOnly = "ثانياً: الاتصال بالمهندس لطلب تعديل المخطط الإنشائي للمبنى"
        let thaniyanItems = StructuredNotesExtractor.extract(from: thaniyanOnly)
        #expect(thaniyanItems.isEmpty, "Only ثانياً without أولاً must be rejected to prevent false positives")
    }

    @Test("Ordinals appearing out of order are extracted in text order")
    func testOutOrOrderOrdinals() {
        let transcript = "ثانياً: خطوة التنفيذ أولاً: خطوة التخطيط الأولي"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["خطوة التنفيذ", "خطوة التخطيط الأولي"])
    }

    // MARK: - 4. StructuredNotesExtractor: Inline Digits & False Positive Immunity

    @Test("Clock times, dates, and phone numbers are NOT misidentified as lists")
    func testClockTimesAndDatesImmunity() {
        let transcript = "الساعة 5:30 موعدنا، والتاريخ 2026-11-08، ورقم الهاتف 050-1234567 للتنسيق"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test("Eastern Arabic inline digits (١: و ٢:)")
    func testEasternArabicInlineDigits() {
        let transcript = "قائمتنا ١: إنهاء التقرير السنوي ٢: إرسال النسخة للمدير"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["إنهاء التقرير السنوي", "إرسال النسخة للمدير"])
    }

    // MARK: - 5. MusaidiDateFormatter: Calendar & Locale Rigor

    @Test("Locale is exactly ar_SA@numbers=latn with Gregorian calendar")
    func testLocaleAndCalendarConfiguration() {
        #expect(MusaidiDateFormatter.locale.identifier == "ar_SA@numbers=latn")
        #expect(MusaidiDateFormatter.calendar.identifier == .gregorian)
    }

    @Test("Gregorian Leap Years: Feb 29 2024 and Feb 29 2000")
    func testLeapYearDates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        // 2024-02-29 14:30:00 UTC
        var comps2024 = DateComponents()
        comps2024.year = 2024
        comps2024.month = 2
        comps2024.day = 29
        comps2024.hour = 14
        comps2024.minute = 30
        let date2024 = calendar.date(from: comps2024)!
        let formatted2024 = MusaidiDateFormatter.format(date2024)

        #expect(formatted2024.contains("فبراير"))
        #expect(formatted2024.contains("29"))
        #expect(!formatted2024.contains("٢٩"))

        // 2000-02-29 09:15:00 UTC (Century leap year)
        var comps2000 = DateComponents()
        comps2000.year = 2000
        comps2000.month = 2
        comps2000.day = 29
        comps2000.hour = 9
        comps2000.minute = 15
        let date2000 = calendar.date(from: comps2000)!
        let formatted2000 = MusaidiDateFormatter.format(date2000)

        #expect(formatted2000.contains("فبراير"))
        #expect(formatted2000.contains("29"))
        #expect(!formatted2000.contains("٢٩"))
    }

    @Test("Midnight and Year Boundaries")
    func testMidnightAndYearBoundaries() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!

        // New Year Midnight: 2026-01-01 00:00:00
        var compsNewYear = DateComponents()
        compsNewYear.year = 2026
        compsNewYear.month = 1
        compsNewYear.day = 1
        compsNewYear.hour = 0
        compsNewYear.minute = 0
        compsNewYear.second = 0
        let newYear = calendar.date(from: compsNewYear)!
        let formattedNewYear = MusaidiDateFormatter.format(newYear)

        #expect(formattedNewYear.contains("يناير"))
        #expect(formattedNewYear.contains("1"))
        #expect(!formattedNewYear.contains("١"))

        // Year End 23:59:59
        var compsEndYear = DateComponents()
        compsEndYear.year = 2025
        compsEndYear.month = 12
        compsEndYear.day = 31
        compsEndYear.hour = 23
        compsEndYear.minute = 59
        let endYear = calendar.date(from: compsEndYear)!
        let formattedEndYear = MusaidiDateFormatter.format(endYear)

        #expect(formattedEndYear.contains("ديسمبر"))
        #expect(formattedEndYear.contains("31"))
    }

    @Test("All 12 Gregorian months format with Arabic month names")
    func testAllTwelveGregorianMonths() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        let expectedMonthTokens = [
            "يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو",
            "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"
        ]

        for month in 1...12 {
            var comps = DateComponents()
            comps.year = 2026
            comps.month = month
            comps.day = 15
            comps.hour = 12
            comps.minute = 0
            let date = calendar.date(from: comps)!
            let formatted = MusaidiDateFormatter.format(date)
            let expectedToken = expectedMonthTokens[month - 1]
            #expect(formatted.contains(expectedToken), "Month \(month) must contain '\(expectedToken)', was: \(formatted)")
        }
    }

    @Test("All 7 Arabic weekdays appear correctly")
    func testAllSevenArabicWeekdays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        // 2026-11-08 is Sunday (الأحد)
        let expectedDays = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
        for dayOffset in 0..<7 {
            var comps = DateComponents()
            comps.year = 2026
            comps.month = 11
            comps.day = 8 + dayOffset
            comps.hour = 12
            comps.minute = 0
            let date = calendar.date(from: comps)!
            let formatted = MusaidiDateFormatter.format(date)
            let expectedDay = expectedDays[dayOffset]
            #expect(formatted.contains(expectedDay), "Day offset \(dayOffset) must contain '\(expectedDay)', was: \(formatted)")
        }
    }

    @Test("Y2038 32-bit boundary timestamp safety")
    func testY2038Boundary() {
        // 2038-01-19 03:14:07 UTC (2^31 - 1)
        let y2038Date = Date(timeIntervalSince1970: 2_147_483_647)
        let formatted = MusaidiDateFormatter.format(y2038Date)

        #expect(!formatted.isEmpty)
        #expect(formatted.contains("يناير"))
        #expect(formatted.contains("19"))
    }

    @Test("Strict Latin numeral oracle across 100 random dates")
    func testStrictLatinNumeralsOracle() {
        let asciiDigits = CharacterSet(charactersIn: "0123456789")
        let easternArabicDigits = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹")

        var timestamp: TimeInterval = 1_500_000_000 // 2017
        for _ in 0..<100 {
            timestamp += 86_400 * 23.5 // step forward ~23 days
            let date = Date(timeIntervalSince1970: timestamp)
            let formatted = MusaidiDateFormatter.format(date)

            #expect(formatted.unicodeScalars.contains { asciiDigits.contains($0) })
            #expect(!formatted.unicodeScalars.contains { easternArabicDigits.contains($0) },
                    "Found Eastern Arabic digit in: \(formatted)")
        }
    }

    // MARK: - 6. Performance & Benchmark

    @Test("Sub-millisecond benchmark: 1000 extractions and 1000 date formats")
    func testSubMillisecondBenchmark() {
        let transcript = """
        قائمة مهام العمل:
        - مراجعة الكود البرمجي
        - فحص تقارير الأداء
        - كتابة وثيقة التسليم
        """
        let extractStart = Date()
        for _ in 0..<1000 {
            _ = StructuredNotesExtractor.extract(from: transcript)
        }
        let extractElapsed = Date().timeIntervalSince(extractStart)
        let avgExtractMs = (extractElapsed / 1000.0) * 1000.0
        #expect(avgExtractMs < 1.0, "Average extract latency must be < 1ms; was \(avgExtractMs)ms")

        let now = Date()
        let dateStart = Date()
        for _ in 0..<1000 {
            _ = MusaidiDateFormatter.format(now)
        }
        let dateElapsed = Date().timeIntervalSince(dateStart)
        let avgDateMs = (dateElapsed / 1000.0) * 1000.0
        #expect(avgDateMs < 1.0, "Average format latency must be < 1ms; was \(avgDateMs)ms")
    }
}
