import Foundation
import Testing
@testable import MusaidiCore

@Suite("Adversarial Search Matcher Stress & Oracle Tests")
struct SearchMatcherAdversarialTests {

    // MARK: - 1. Alef Permutations Oracle (121 cross-permutations)

    @Test("All Alef variants pairwise match symmetrically")
    func alefVariantsExhaustivePermutations() {
        let alefVariants = [
            "أ", // U+0623 Hamza above
            "إ", // U+0625 Hamza below
            "آ", // U+0622 Madda above
            "ٱ", // U+0671 Wasla
            "ا", // U+0627 Bare Alef
            "ٲ", // U+0672 Wavy Hamza above
            "ٳ", // U+0673 Wavy Hamza below
            "ٵ", // U+0675 High Hamza
            "\u{0627}\u{0654}", // Decomposed bare Alef + combining Hamza above
            "\u{0627}\u{0655}", // Decomposed bare Alef + combining Hamza below
            "\u{0627}\u{0653}"  // Decomposed bare Alef + combining Madda above
        ]

        for (i, v1) in alefVariants.enumerated() {
            let titleWord = "\(v1)حمد" // e.g. أحمد
            #expect(titleWord.normalizedArabicForSearch() == "احمد", "Failed for variant \(i): \(v1)")

            for (j, v2) in alefVariants.enumerated() {
                let queryWord = "\(v2)حمد"
                let matchedForward = matchesArabicQuery(title: titleWord, query: queryWord)
                let matchedReverse = matchesArabicQuery(title: queryWord, query: titleWord)
                #expect(matchedForward == true, "Mismatch forward between variant [\(i)] \(v1) and [\(j)] \(v2)")
                #expect(matchedReverse == true, "Mismatch reverse between variant [\(j)] \(v2) and [\(i)] \(v1)")
            }
        }
    }

    // MARK: - 2. Teh Marbuta vs Heh

    @Test("Teh Marbuta and Heh match bidirectionally across various words")
    func tehMarbutaAndHehBidirectionalMatching() {
        let wordPairs = [
            ("مدرسة", "مدرسه"),
            ("سيارة", "سياره"),
            ("شركة", "شركه"),
            ("قهوة", "قهوه"),
            ("فكرة", "فكره"),
            ("جميلة", "جميله"),
            ("ساعة", "ساعه"),
            ("مكتبة", "مكتبه"),
            ("حاجة", "حاجه"),
            ("جلسة", "جلسه")
        ]

        for (teh, heh) in wordPairs {
            #expect(teh.normalizedArabicForSearch() == heh.normalizedArabicForSearch())
            #expect(matchesArabicQuery(title: teh, query: heh) == true)
            #expect(matchesArabicQuery(title: heh, query: teh) == true)
            #expect(matchesArabicQuery(title: "شراء \(teh) جديدة", query: heh) == true)
            #expect(matchesArabicQuery(title: "شراء \(heh) جديدة", query: teh) == true)
        }
    }

    // MARK: - 3. Alef Maksura vs Yeh

    @Test("Alef Maksura and Yeh match bidirectionally across various words")
    func alefMaksuraAndYehBidirectionalMatching() {
        let wordPairs = [
            ("مستشفى", "مستشفي"),
            ("على", "علي"),
            ("فتوى", "فتوي"),
            ("ذكرى", "ذكري"),
            ("أقصى", "اقصي"),
            ("أعلى", "اعلي"),
            ("كبرى", "كبري"),
            ("منى", "مني"),
            ("هدى", "هدي"),
            ("دعوى", "دعوي")
        ]

        for (maksura, yeh) in wordPairs {
            #expect(maksura.normalizedArabicForSearch() == yeh.normalizedArabicForSearch())
            #expect(matchesArabicQuery(title: maksura, query: yeh) == true)
            #expect(matchesArabicQuery(title: yeh, query: maksura) == true)
            #expect(matchesArabicQuery(title: "زيارة \(maksura) المركزي", query: yeh) == true)
            #expect(matchesArabicQuery(title: "زيارة \(yeh) المركزي", query: maksura) == true)
        }
    }

    // MARK: - 4. Tashkeel, Harakat, Shadda, Sukun, Tanwin & Dagger Alef

    @Test("Combining Tashkeel marks and Tanwin are completely stripped")
    func tashkeelAndHarakatPermutations() {
        let harakatScalars: [UnicodeScalar] = [
            UnicodeScalar(0x064B)!, // Tanwin Fath (ً)
            UnicodeScalar(0x064C)!, // Tanwin Damm (ٌ)
            UnicodeScalar(0x064D)!, // Tanwin Kasr (ٍ)
            UnicodeScalar(0x064E)!, // Fatha (َ)
            UnicodeScalar(0x064F)!, // Damma (ُ)
            UnicodeScalar(0x0650)!, // Kasra (ِ)
            UnicodeScalar(0x0651)!, // Shadda (ّ)
            UnicodeScalar(0x0652)!, // Sukun (ْ)
            UnicodeScalar(0x0670)!  // Dagger Alef (ٰ)
        ]

        let baseWord = "تذكير"

        // Inject single harakat at every position
        for harakah in harakatScalars {
            let harakahStr = String(harakah)
            for idx in 0...baseWord.count {
                var chars = Array(baseWord)
                chars.insert(contentsOf: harakahStr, at: idx)
                let voweled = String(chars)
                #expect(voweled.normalizedArabicForSearch() == baseWord, "Failed stripping harakah U+\(String(format: "%04X", harakah.value)) at position \(idx)")
                #expect(matchesArabicQuery(title: voweled, query: baseWord) == true)
                #expect(matchesArabicQuery(title: baseWord, query: voweled) == true)
            }
        }

        // Test heavily voweled sentences with stacked shadda + harakat
        let heavilyVoweled = "تَذْكِيرٌ يَوْمِيٌّ مُهِمٌّ جِدّاً لِمَشْرُوعِ هٰكَذَا"
        let unvoweled = "تذكير يومي مهم جدا لمشروع هكذا"
        #expect(heavilyVoweled.normalizedArabicForSearch() == unvoweled.normalizedArabicForSearch())
        #expect(matchesArabicQuery(title: heavilyVoweled, query: "تذكير يومي") == true)
        #expect(matchesArabicQuery(title: unvoweled, query: "تَذْكِيرٌ") == true)
    }

    // MARK: - 5. Tatweel (Kashida)

    @Test("Tatweel (Kashida) is stripped from all character intervals")
    func tatweelExhaustiveInterspersing() {
        let cleanWord = "مساعدي"
        let tatweelScalars = ["ـ", "ــــ", "ـــــــــــــ"]

        for tatweel in tatweelScalars {
            let interspersed = cleanWord.map { "\($0)\(tatweel)" }.joined()
            #expect(interspersed.normalizedArabicForSearch() == cleanWord)
            #expect(matchesArabicQuery(title: interspersed, query: cleanWord) == true)
            #expect(matchesArabicQuery(title: cleanWord, query: interspersed) == true)
        }
    }

    // MARK: - 6. Eastern & Persian Numerals vs Western 0-9

    @Test("Eastern Arabic and Persian digits map seamlessly to Western ASCII digits")
    func numeralsCrossMappingPermutations() {
        let eastern = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        let persian = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]
        let western = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]

        for i in 0..<10 {
            let eDigit = eastern[i]
            let pDigit = persian[i]
            let wDigit = western[i]

            #expect(eDigit.normalizedArabicForSearch() == wDigit)
            #expect(pDigit.normalizedArabicForSearch() == wDigit)
            #expect(wDigit.normalizedArabicForSearch() == wDigit)

            // Bidirectional queries
            #expect(matchesArabicQuery(title: "البند رقم \(eDigit)", query: wDigit) == true)
            #expect(matchesArabicQuery(title: "البند رقم \(pDigit)", query: wDigit) == true)
            #expect(matchesArabicQuery(title: "البند رقم \(wDigit)", query: eDigit) == true)
            #expect(matchesArabicQuery(title: "البند رقم \(wDigit)", query: pDigit) == true)
            #expect(matchesArabicQuery(title: "البند رقم \(eDigit)", query: pDigit) == true)
            #expect(matchesArabicQuery(title: "البند رقم \(pDigit)", query: eDigit) == true)
        }

        // Multi-digit numbers and timestamps
        let easternTime = "الساعة ١٠:٣٠ صباحاً في تاريخ ٢٠٢٦/١١/٠١"
        let persianTime = "الساعة ۱۰:۳۰ صباحا في تاريخ ۲۰۲۶/۱۱/۰۱"
        let westernTime = "الساعة 10:30 صباحا في تاريخ 2026/11/01"

        #expect(easternTime.normalizedArabicForSearch() == westernTime.normalizedArabicForSearch())
        #expect(persianTime.normalizedArabicForSearch() == westernTime.normalizedArabicForSearch())
        #expect(matchesArabicQuery(title: easternTime, query: "10:30") == true)
        #expect(matchesArabicQuery(title: westernTime, query: "١٠:٣٠") == true)
        #expect(matchesArabicQuery(title: easternTime, query: "۲۰۲۶") == true)
    }

    // MARK: - 7. Mixed Arabic and English Queries

    @Test("Mixed Arabic and English queries handle case-folding and diacritics")
    func mixedLanguageQueries() {
        let title = "ملاحظة: مؤتمر WWDC لـ Apple و iPhone 16 Pro Max"
        let transcript = "مناقشة تحديثات iOS و Gemini AI في الرياض"

        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "iphone") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "IPHONE") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "apple") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "gemini") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "ملاحظة iphone") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "ملاحظه IPHONE") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "مؤتمر apple 16") == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "تحديثات ios الرياض") == true)

        // Negative check: missing English keyword
        #expect(matchesArabicQuery(title: title, transcript: transcript, query: "Android") == false)
    }

    // MARK: - 8. Multi-Token Disjoint Matching

    @Test("Multi-token search resolves across distinct fields in arbitrary token order")
    func multiTokenDisjointMatchingAcrossFields() {
        let title = "عقد الشراكة السنوي"
        let transcript = "اجتماع مفصل مع الأستاذ أحمد لمراجعة البنود"
        let project = "مشروع لمسة"
        let kindLabel = "تذكير"

        // Tokens distributed across 4 distinct fields:
        // "عقد" (title), "احمد" (transcript), "لمسه" (project), "تذكير" (kindLabel)
        let queryTokensOrder1 = "عقد احمد لمسه تذكير"
        let queryTokensOrder2 = "تذكير لمسة أحمد عقد"
        let queryTokensOrder3 = "أحمد عقد"

        #expect(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kindLabel, query: queryTokensOrder1) == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kindLabel, query: queryTokensOrder2) == true)
        #expect(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kindLabel, query: queryTokensOrder3) == true)

        // If any single token is absent, conjunction fails
        let queryWithOneMissing = "عقد احمد لمسة سيارة"
        #expect(matchesArabicQuery(title: title, transcript: transcript, project: project, kindLabel: kindLabel, query: queryWithOneMissing) == false)
    }

    // MARK: - 9. Punctuation, Whitespace, Empty Strings & Emojis

    @Test("Resilient behavior with emojis, punctuation, symbols, and irregular whitespace")
    func punctuationWhitespaceAndEmojis() {
        let title = "🚀 إطلاق النسخة التجريبية (الإصدار 1.0) — مهم جداً!"

        // Empty & pure whitespace queries match everything
        #expect(matchesArabicQuery(title: title, query: "") == true)
        #expect(matchesArabicQuery(title: title, query: "   \t\n  \r ") == true)

        // Pure noise queries (only tatweels or harakat) normalize to empty tokens -> match everything
        #expect(matchesArabicQuery(title: title, query: "ـــــــــــ") == true)
        #expect(matchesArabicQuery(title: title, query: "ًَُِّْ") == true)

        // Emoji queries
        #expect(matchesArabicQuery(title: title, query: "🚀") == true)
        #expect(matchesArabicQuery(title: title, query: "🚀 اطلاق") == true)
        #expect(matchesArabicQuery(title: title, query: "اطلاق 1.0") == true)

        // Multiple spaces between query tokens
        #expect(matchesArabicQuery(title: title, query: "  اطلاق     النسخه      مهم   ") == true)
    }

    // MARK: - 10. Sub-millisecond Performance Benchmark

    @Test("Sub-millisecond execution time per item across 1000 searches")
    func performanceBenchmarkSubMillisecond() {
        let sampleItems = [
            ("مراجعة العقد السنوي مع أحمد", "تفاصيل الاجتماع بخصوص ميزانية ٢٠٢٦ وقسم التطوير", "مشروع لمسة", "تذكير"),
            ("شراء أغراض المنزل", "حليب وخبز وجبن وعصير برتقال طازج", nil, "ملاحظة"),
            ("موعد عيادة الأسنان", "الدكتور إبراهيم في مستشفى الملك خالد الساعة ٤:٣٠ م", "الصحة", "تذكير"),
            ("فكرة تطبيق صوتي ذكي", "تسجيل صوتي وتحويله إلى مهام وملاحظات باستخدام Gemini", "مساعدي", "ملاحظة"),
            ("سداد فاتورة الكهرباء", "المبلغ ٥٤٠ ريال قبل تاريخ ١٥ من الشهر الحالي", "فواتير", "تذكير")
        ]

        let sampleQueries = [
            "احمد",
            "عقد",
            "لمسه",
            "مستشفي",
            "ابراهيم",
            "2026",
            "Gemini",
            "مساعدي",
            "حليب",
            "فاتوره 540"
        ]

        // Warm up
        for item in sampleItems {
            for q in sampleQueries {
                _ = matchesArabicQuery(title: item.0, transcript: item.1, project: item.2, kindLabel: item.3, query: q)
            }
        }

        // Benchmark 1000 iterations
        let iterations = 1000
        let startTime = DispatchTime.now()

        for _ in 0..<iterations {
            let item = sampleItems[0]
            _ = matchesArabicQuery(title: item.0, transcript: item.1, project: item.2, kindLabel: item.3, query: "احمد ميزانيه 2026")
        }

        let endTime = DispatchTime.now()
        let elapsedNanoseconds = endTime.uptimeNanoseconds - startTime.uptimeNanoseconds
        let totalMilliseconds = Double(elapsedNanoseconds) / 1_000_000.0
        let averageMillisecondsPerItem = totalMilliseconds / Double(iterations)

        print("Total for \(iterations) items: \(totalMilliseconds) ms")
        print("Average per item: \(averageMillisecondsPerItem) ms (\(averageMillisecondsPerItem * 1000) microseconds)")

        // Must be well under 1.0 ms (sub-millisecond)
        #expect(averageMillisecondsPerItem < 1.0, "Average time per item \(averageMillisecondsPerItem) ms exceeded 1.0 ms threshold")
        // Aspirational target: ideally under 0.2 ms on Apple M1 (may vary under system load)
        #expect(averageMillisecondsPerItem < 0.2, "Average time per item \(averageMillisecondsPerItem) ms exceeded 0.2 ms target")
    }
}
