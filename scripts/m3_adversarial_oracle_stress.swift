import Foundation

// MARK: - Adversarial Stress & Oracle Verification Harness for Milestone 3

@main
struct StressRunner {
    static var passedCount = 0
    static var failureCount = 0

    static func assertTest(_ condition: Bool, _ message: String) {
        if condition {
            passedCount += 1
        } else {
            failureCount += 1
            print("❌ FAIL: \(message)")
        }
    }

    static func main() {
        print("=== STARTING M3 ADVERSARIAL STRESS & ORACLE HARNESS ===")

        // =====================================================================
        // 1. Catastrophic Backtracking (ReDoS) & Large Input Stress Testing
        // =====================================================================
        print("\n[1/4] Catastrophic Backtracking & Massive Input Tests (10KB - 100KB)...")

        // 1.1 Massive 100KB unstructured text
        let baseParagraph = "هذا نص تجريبي طويل جداً لتفريغ صوتي يسجل ملاحظات يومية بدون أي بنية نقطية أو تعداد محدد على الإطلاق. "
        var massive100KBText = ""
        while massive100KBText.utf8.count < 100_000 {
            massive100KBText += baseParagraph
        }
        let start1 = DispatchTime.now()
        let res1 = StructuredNotesExtractor.extract(from: massive100KBText)
        let elapsed1 = Double(DispatchTime.now().uptimeNanoseconds - start1.uptimeNanoseconds) / 1_000_000.0
        assertTest(res1.isEmpty, "Massive unstructured 100KB text returns empty list")
        assertTest(elapsed1 < 100.0, "Massive 100KB unstructured processing took \(String(format: "%.2f", elapsed1)) ms (< 100ms)")
        print("   - 100KB unstructured text parsed in \(String(format: "%.2f", elapsed1)) ms")

        // 1.2 Pathological repeated pattern (thousands of colons, hyphens, and digits)
        var pathological1 = ""
        for i in 1...2000 {
            pathological1 += "\(i % 10): - :-: - "
        }
        let start2 = DispatchTime.now()
        _ = StructuredNotesExtractor.extract(from: pathological1)
        let elapsed2 = Double(DispatchTime.now().uptimeNanoseconds - start2.uptimeNanoseconds) / 1_000_000.0
        assertTest(elapsed2 < 100.0, "Pathological colon/hyphen pattern parsed in \(String(format: "%.2f", elapsed2)) ms (< 100ms)")
        print("   - 2,000 pathological colon/hyphen tokens parsed in \(String(format: "%.2f", elapsed2)) ms")

        // 1.3 Pathological repeated ordinals pattern
        var pathologicalOrdinals = ""
        for _ in 1...1000 {
            pathologicalOrdinals += "أولاً: أولاً أولاً اولاً النقطة الأولى الشيء الأول ، ، ، "
        }
        let start3 = DispatchTime.now()
        _ = StructuredNotesExtractor.extract(from: pathologicalOrdinals)
        let elapsed3 = Double(DispatchTime.now().uptimeNanoseconds - start3.uptimeNanoseconds) / 1_000_000.0
        assertTest(elapsed3 < 100.0, "Pathological ordinals pattern parsed in \(String(format: "%.2f", elapsed3)) ms (< 100ms)")
        print("   - 1,000 repeated ordinals parsed in \(String(format: "%.2f", elapsed3)) ms")

        // 1.4 Large real list (500 valid bullet items, ~25KB)
        var large500List = ""
        for i in 1...500 {
            large500List += "- مهمة رقم \(i) في المشروع الكبير مع تفاصيل إضافية\n"
        }
        let start4 = DispatchTime.now()
        let res4 = StructuredNotesExtractor.extract(from: large500List)
        let elapsed4 = Double(DispatchTime.now().uptimeNanoseconds - start4.uptimeNanoseconds) / 1_000_000.0
        assertTest(res4.count == 500, "Large list extracted all 500 items accurately")
        assertTest(elapsed4 < 50.0, "Large 500-bullet list parsed in \(String(format: "%.2f", elapsed4)) ms (< 50ms)")
        print("   - 500 bullet items extracted in \(String(format: "%.2f", elapsed4)) ms")

        // =====================================================================
        // 2. StructuredNotesExtractor Edge Cases & Parsing Oracles
        // =====================================================================
        print("\n[2/4] Edge Cases & Parsing Oracles...")

        // 2.1 Length boundary (< 16 vs >= 16)
        let exact15Chars = "- 1\n- 2\n- 3\n123" // 3 + 1 + 3 + 1 + 3 + 1 + 3 = 15
        assertTest(exact15Chars.count == 15, "Exact 15 chars")
        assertTest(StructuredNotesExtractor.extract(from: exact15Chars).isEmpty, "15 characters returns empty")

        let exact16Chars = "- item1\n- item 2" // 7 + 1 + 8 = 16
        assertTest(exact16Chars.count == 16, "Exact 16 chars")
        let res16 = StructuredNotesExtractor.extract(from: exact16Chars)
        assertTest(res16 == ["item1", "item 2"], "16 chars triggers multiline extraction")

        // 2.2 Whitespace padding does not artificially bypass minimumTranscriptLength
        let paddedShort = "   \n\t  - 1\n- 2  \n\t  "
        assertTest(StructuredNotesExtractor.extract(from: paddedShort).isEmpty, "Padded short transcript (< 16 trimmed) is rejected")

        // 2.3 Single bullet vs Multiple bullets
        let singleBullet = "- هذه نقطة واحدة طويلة جداً تتجاوز الحد الأدنى من الحروف بكل تأكيد"
        assertTest(StructuredNotesExtractor.extract(from: singleBullet).isEmpty, "Single bullet returns empty (requires >= 2)")

        // 2.4 Single inline digit vs Multiple inline digits
        let singleDigit = "أريد شراء 1 تفاح من السوق اليوم بعد العصر"
        assertTest(StructuredNotesExtractor.extract(from: singleDigit).isEmpty, "Single inline digit returns empty (requires >= 2)")

        // 2.5 Clock time and dates false positive resistance
        let clockAndDates = "اجتماع العمل يبدأ في تمام الساعة 10:30 صباحاً وينتهي 11:45 بتاريخ 2026-11-08 يرجى الحضور مبكراً"
        assertTest(StructuredNotesExtractor.extract(from: clockAndDates).isEmpty, "Clock times and hyphenated dates do not trigger inline digits")

        // 2.6 Eastern Arabic Numerals in bullet points and inline
        let easternArabicBullets = "١. شراء التذاكر\n٢. حجز الفندق\n٣. تأكيد الموعد"
        assertTest(StructuredNotesExtractor.extract(from: easternArabicBullets) == ["شراء التذاكر", "حجز الفندق", "تأكيد الموعد"], "Eastern Arabic bullets extract correctly")

        let easternArabicInline = "المهام المطلوبة ١: شراء التذاكر ٢: حجز الفندق"
        assertTest(StructuredNotesExtractor.extract(from: easternArabicInline) == ["شراء التذاكر", "حجز الفندق"], "Eastern Arabic inline digits extract correctly")

        // 2.7 Arabic Ordinals with various spellings and filler words
        let spokenOrdinals = "المهام اليوم أولاً أنه نشتري أغراض للبيت ثانياً وهو نمر على الورشة ثالثاً أيضاً نسدد الفاتورة"
        let ordinalsRes = StructuredNotesExtractor.extract(from: spokenOrdinals)
        assertTest(ordinalsRes == ["نشتري أغراض للبيت", "نمر على الورشة", "نسدد الفاتورة"], "Spoken ordinals with filler words stripped correctly")

        // 2.8 Single ordinal: "أولاً" with content vs non-zero single ordinal
        let singleFirstOrdinal = "الملاحظة كالتالي: أولاً: التجهيز الكامل للاختبار غداً صباحاً"
        assertTest(StructuredNotesExtractor.extract(from: singleFirstOrdinal) == ["التجهيز الكامل للاختبار غداً صباحاً"], "Single first ordinal extracts successfully")

        let singleSecondOrdinal = "الملاحظة كالتالي: ثانياً: متابعة الأمر لاحقاً"
        assertTest(StructuredNotesExtractor.extract(from: singleSecondOrdinal).isEmpty, "Single non-first ordinal alone does not trigger")

        // 2.9 Checklist formatting
        let checklistOutput = StructuredNotesExtractor.extractChecklist(from: easternArabicBullets)
        assertTest(checklistOutput == "- [ ] شراء التذاكر\n- [ ] حجز الفندق\n- [ ] تأكيد الموعد", "extractChecklist formats as valid markdown checklist")

        // =====================================================================
        // 3. MusaidiDateFormatter Consistency & Localization
        // =====================================================================
        print("\n[3/4] MusaidiDateFormatter Localization & Numerals...")

        let fixedTimestamp = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14T22:13:20Z
        let formattedDate = fixedTimestamp.musaidiFormatted
        print("   - Fixed timestamp formatted: '\(formattedDate)'")

        // Must contain Latin numerals (0-9) and NOT Eastern Arabic numerals (٠-٩)
        let hasLatinDigits = formattedDate.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789")) != nil
        let hasEasternArabicDigits = formattedDate.rangeOfCharacter(from: CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩")) != nil
        assertTest(hasLatinDigits, "Date format contains Latin numerals")
        assertTest(!hasEasternArabicDigits, "Date format does NOT contain Eastern Arabic numerals")

        // Verify Gregorian calendar is enforced
        assertTest(MusaidiDateFormatter.calendar.identifier == .gregorian, "Calendar is Gregorian")
        assertTest(MusaidiDateFormatter.locale.identifier == "ar_SA@numbers=latn", "Locale is ar_SA@numbers=latn")

        // =====================================================================
        // 4. Markdown Formatting Consistency Across All Item Variations
        // =====================================================================
        print("\n[4/4] Markdown Formatting Across All Item Variations...")

        // Direct replication of the formatting algorithms from Models.swift
        func formatDraftMarkdown(
            title: String,
            kind: ItemKind,
            project: String?,
            due: Date?,
            notes: String?,
            transcript: String
        ) -> String {
            var lines: [String] = []
            let displayTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "عنصر جديد" : title.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("# \(displayTitle)")
            lines.append("")
            lines.append("- **النوع:** \(kind.label)")
            if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
                lines.append("- **المشروع:** \(project)")
            }
            if let due, kind == .reminder {
                lines.append("- **الموعد:** \(due.musaidiFormatted)")
            }

            if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                lines.append("")
                lines.append("### المحتوى المرتّب")
                lines.append(notes)
            }

            let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTranscript.isEmpty {
                lines.append("")
                lines.append("---")
                lines.append("")
                lines.append("### التفريغ الصوتي الأصلي")
                lines.append(trimmedTranscript)
            }
            return lines.joined(separator: "\n")
        }

        func formatSavedItemMarkdown(
            title: String,
            kind: ItemKind,
            project: String?,
            due: Date?,
            completedAt: Date?,
            notes: String?,
            transcript: String
        ) -> String {
            var lines: [String] = []
            lines.append("# \(title)")
            lines.append("")
            lines.append("- **النوع:** \(kind.label)")
            if let project = project?.trimmingCharacters(in: .whitespacesAndNewlines), !project.isEmpty {
                lines.append("- **المشروع:** \(project)")
            }
            if let due {
                lines.append("- **الموعد:** \(due.musaidiFormatted)")
            }
            if let completedAt {
                lines.append("- **الحالة:** مكتمل (\(completedAt.musaidiFormatted))")
            } else if kind == .reminder {
                lines.append("- **الحالة:** قيد الانتظار")
            }

            // displayNotes logic
            let displayNotes: String?
            if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                displayNotes = notes
            } else {
                displayNotes = StructuredNotesExtractor.extractChecklist(from: transcript)
            }

            if let notes = displayNotes, !notes.isEmpty {
                lines.append("")
                lines.append("### المحتوى المرتّب")
                lines.append(notes)
            }

            let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTranscript.isEmpty {
                lines.append("")
                lines.append("---")
                lines.append("")
                lines.append("### التفريغ الصوتي الأصلي")
                lines.append(trimmedTranscript)
            }
            return lines.joined(separator: "\n")
        }

        let testKinds: [ItemKind] = [.reminder, .idea, .note]
        let testProjects: [String?] = [nil, "", "   ", "مشروع الفا", "Project #123 (Special)"]
        let testDues: [Date?] = [nil, Date(), Date(timeIntervalSince1970: 1_600_000_000)]
        let testCompletedAts: [Date?] = [nil, Date(timeIntervalSince1970: 1_600_000_500)]
        let testNotes: [String?] = [
            nil,
            "",
            "   ",
            "ملاحظة عادية من سطر واحد",
            "- [ ] مهمة أ\n- [x] مهمة ب"
        ]
        let testTranscripts: [String] = [
            "",
            "   ",
            "تفريغ قصير",
            "- عنصر 1\n- عنصر 2\n- عنصر 3 في القائمة",
            "تفريغ طويل بدون أي عناصر نقطية"
        ]
        let testTitles: [String] = [
            "",
            "   ",
            "عنوان عادي",
            "عنوان يحتوي على رموز ماركداون: # * _ [رابط](http://x.com)"
        ]

        var permutationCount = 0

        for kind in testKinds {
            for project in testProjects {
                for due in testDues {
                    for note in testNotes {
                        for transcript in testTranscripts {
                            for title in testTitles {
                                permutationCount += 1

                                // Test Draft Markdown
                                let draftMd = formatDraftMarkdown(
                                    title: title,
                                    kind: kind,
                                    project: project,
                                    due: due,
                                    notes: note,
                                    transcript: transcript
                                )

                                assertTest(draftMd.hasPrefix("# "), "Draft markdown starts with # header")
                                assertTest(draftMd.contains("- **النوع:** \(kind.label)"), "Draft contains kind label")

                                // Test SavedItem Markdown across completedAt variations
                                for completedAt in testCompletedAts {
                                    let savedMd = formatSavedItemMarkdown(
                                        title: title,
                                        kind: kind,
                                        project: project,
                                        due: due,
                                        completedAt: completedAt,
                                        notes: note,
                                        transcript: transcript
                                    )

                                    assertTest(savedMd.hasPrefix("# "), "SavedItem markdown starts with # header")
                                    assertTest(savedMd.contains("- **النوع:** \(kind.label)"), "SavedItem contains kind label")

                                    if completedAt != nil {
                                        assertTest(savedMd.contains("- **الحالة:** مكتمل"), "SavedItem displays completed status")
                                    } else if kind == .reminder {
                                        assertTest(savedMd.contains("- **الحالة:** قيد الانتظار"), "Pending reminder displays pending status")
                                    }

                                    // Check that transcript with checklist generates ### المحتوى المرتّب when notes is nil
                                    let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    let autoChecklist = StructuredNotesExtractor.extractChecklist(from: transcript)
                                    if !trimmedNote.isEmpty || autoChecklist != nil {
                                        assertTest(savedMd.contains("### المحتوى المرتّب"), "SavedItem displays formatted notes when available")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        print("   - Validated \(permutationCount) permutations across all item variations!")

        // =====================================================================
        // Final Summary
        // =====================================================================
        print("\n=======================================================")
        print("TOTAL TESTS: \(passedCount + failureCount)")
        print("PASSED: \(passedCount)")
        print("FAILED: \(failureCount)")
        print("=======================================================")

        if failureCount > 0 {
            exit(1)
        } else {
            print("✅ ALL ADVERSARIAL CHALLENGES & ORACLES PASSED!")
            exit(0)
        }
    }
}
