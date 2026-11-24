import Foundation
import Testing
@testable import MusaidiCore

@Suite struct StructuredNotesExtractorTests {

    // MARK: - Strategy 1: Multiline Bullets & Numbered Lines

    @Test func testMultilineHyphenBullets() {
        let transcript = "- حليب\n- خبز\n- بيض"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["حليب", "خبز", "بيض"])
    }

    @Test func testMultilineAsteriskBullets() {
        let transcript = "* فحص التقرير\n* إرسال الإيميل"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["فحص التقرير", "إرسال الإيميل"])
    }

    @Test func testMultilineUnicodeBullets() {
        let transcript = "• تجهيز الحقيبة\n• حجز التذكرة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["تجهيز الحقيبة", "حجز التذكرة"])
    }

    @Test func testMultilineAsciiNumberedLines() {
        let transcript = "1. الذهاب للطبيب\n2. شراء الدواء"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["الذهاب للطبيب", "شراء الدواء"])
    }

    @Test func testMultilineArabicIndicNumberedLines() {
        let transcript = "١. فحص السيارة\n٢. غسيل السيارة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["فحص السيارة", "غسيل السيارة"])
    }

    @Test func testMultilineNumberedParentheses() {
        let transcript = "1) النقطة الأولى هنا\n2) النقطة الثانية هنا"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["النقطة الأولى هنا", "النقطة الثانية هنا"])
    }

    @Test func testMultilineExistingCheckboxes() {
        let transcript = "- [ ] مراجعة العقد\n- [x] توقيع الأوراق"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["مراجعة العقد", "توقيع الأوراق"])
    }

    @Test func testMultilineIgnoresPreambleAndTrailing() {
        let transcript = "قائمة المهام اليوم:\n- مهمة 1\n- مهمة 2\nيرجى الإنجاز سريعاً"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["مهمة 1", "مهمة 2"])
    }

    // MARK: - Strategy 2: Spoken Arabic Ordinals

    @Test func testArabicOrdinalsStandard() {
        let transcript = "أولاً: حجز فندق ثانياً: استئجار سيارة ثالثاً: شراء تذاكر"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["حجز فندق", "استئجار سيارة", "شراء تذاكر"])
    }

    @Test func testArabicOrdinalsWithoutTanween() {
        let transcript = "اولا مراجعة المعاملة ثانيا تصديق الشهادة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["مراجعة المعاملة", "تصديق الشهادة"])
    }

    @Test func testArabicOrdinalsPhraseMarkers() {
        let transcript = "النقطة الأولى: تجهيز العرض النقطة الثانية: مراجعة الأرقام"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["تجهيز العرض", "مراجعة الأرقام"])
    }

    @Test func testArabicOrdinalsThingMarkers() {
        let transcript = "الشيء الأول: الاتصال بالعميل الشيء الثاني: إرسال الفاتورة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["الاتصال بالعميل", "إرسال الفاتورة"])
    }

    @Test func testArabicOrdinalsStrippingFillerWords() {
        let transcript = "أولاً: أنه نشتري أثاث ثانياً: كمان نصلح الباب ثالثاً: برضه ندهن الغرفة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["نشتري أثاث", "نصلح الباب", "ندهن الغرفة"])
    }

    @Test func testArabicOrdinalsSingleOrdinalWithContent() {
        let transcript = "أولاً: الاتصال بالمهندس المشرف لتحديث المخطط المعماري"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["الاتصال بالمهندس المشرف لتحديث المخطط المعماري"])
    }

    @Test func testArabicOrdinalsUpToTenth() {
        let transcript = "أولاً: 1 ثانياً: 2 ثالثاً: 3 رابعاً: 4 خامساً: 5 سادساً: 6 سابعاً: 7 ثامناً: 8 تاسعاً: 9 عاشراً: 10"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.count == 10)
        #expect(items == ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"])
    }

    // MARK: - Strategy 3: Spoken Inline Digits

    @Test func testInlineDigitsAscii() {
        let transcript = "الطلبات 1 - خضار 2 - فواكه 3 - لحوم"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["خضار", "فواكه", "لحوم"])
    }

    @Test func testInlineDigitsEasternArabic() {
        let transcript = "المهام ١: الذهاب للبنك ٢: تجديد الرخصة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["الذهاب للبنك", "تجديد الرخصة"])
    }

    @Test func testInlineDigitsDoubleDigits() {
        let transcript = "النقاط المهمة 10 - النقطة العاشرة 11 - النقطة الحادية عشرة"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items == ["النقطة العاشرة", "النقطة الحادية عشرة"])
    }

    // MARK: - Guard and Negative Tests

    @Test func testTranscriptTooShortReturnsEmpty() {
        let transcript = "أولاً وثانياً" // 13 characters, below 16
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test func testEmptyAndWhitespaceReturnsEmpty() {
        let transcript = "   \n\t  "
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test func testUnstructuredParagraphReturnsEmpty() {
        let transcript = "هذا نص عادي وتفريغ صوتي طويل يشرح فكرة المشروع دون أي تعداد أو نقاط محددة ولا يحتوي على علامات قوائم على الإطلاق"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test func testSingleBulletReturnsEmpty() {
        let transcript = "ملاحظة عامة للتذكير:\n- فقط نقطة واحدة هنا دون غيرها"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test func testSingleInlineDigitReturnsEmpty() {
        let transcript = "أريد شراء 1 كيلو تفاح من المحل القريب اليوم"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    @Test func testClockTimeDoesNotTriggerDigits() {
        let transcript = "موعد الاجتماع 5:30 مساءً والتاريخ 2026-11-08 يرجى الحضور مبكراً"
        let items = StructuredNotesExtractor.extract(from: transcript)
        #expect(items.isEmpty)
    }

    // MARK: - Markdown Checklist Formatting

    @Test func testExtractChecklistFormatting() {
        let transcript = "- مهمة 1\n- مهمة 2"
        let checklist = StructuredNotesExtractor.extractChecklist(from: transcript)
        #expect(checklist == "- [ ] مهمة 1\n- [ ] مهمة 2")
    }

    @Test func testExtractChecklistNegativeReturnsNil() {
        let transcript = "نص عادي غير مرتب في قائمة"
        let checklist = StructuredNotesExtractor.extractChecklist(from: transcript)
        #expect(checklist == nil)
    }

    @Test func testFormatAsChecklistHelper() {
        let items = ["أ", "ب"]
        let formatted = StructuredNotesExtractor.formatAsChecklist(items)
        #expect(formatted == "- [ ] أ\n- [ ] ب")
    }
}
