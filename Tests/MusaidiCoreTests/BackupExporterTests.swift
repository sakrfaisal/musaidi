import Foundation
import Testing
@testable import MusaidiCore

@Suite struct BackupExporterTests {

    @Test func testJSONRoundTripPreservesAllFieldsAndSchemaVersion() throws {
        let exportedAt = Date(timeIntervalSince1970: 1_796_400_000)
        let due1 = Date(timeIntervalSince1970: 1_796_486_400)
        let completedAt = Date(timeIntervalSince1970: 1_796_410_000)

        let item1 = ExportItem(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            createdAt: Date(timeIntervalSince1970: 1_796_390_000),
            kind: .reminder,
            title: "موعد طبيب الأسنان",
            transcript: "ذكرني بموعد طبيب الأسنان غداً الساعة 10 صباحاً",
            notes: "- [ ] إحضار التأمين\n- [x] تأكيد الموعد",
            project: "الصحة",
            due: due1,
            completedAt: nil,
            alertType: .alarm
        )

        let item2 = ExportItem(
            id: UUID(uuidString: "66666666-7777-8888-9999-AAAAAAAAAAAA")!,
            createdAt: Date(timeIntervalSince1970: 1_796_380_000),
            kind: .note,
            title: "أفكار الواجهة",
            transcript: "ملاحظة لتصميم الشاشة الرئيسية",
            notes: nil,
            project: nil,
            due: nil,
            completedAt: completedAt,
            alertType: .notification
        )

        let snapshot = BackupSnapshot(
            exportedAt: exportedAt,
            projects: ["الصحة", "العمل"],
            items: [item1, item2]
        )

        let data = try BackupExporter.encodeJSON(snapshot)
        let jsonText = String(decoding: data, as: UTF8.self)
        #expect(jsonText.contains("موعد طبيب الأسنان"))
        #expect(jsonText.contains("\"schemaVersion\" : 1"))

        let decoded = try BackupExporter.decodeJSON(data)
        #expect(decoded == snapshot)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.projects == ["الصحة", "العمل"])
        #expect(decoded.items.count == 2)
        #expect(decoded.items[0].alertType == .alarm)
    }

    @Test func testRenderMarkdownWithItemsAndEmptySnapshot() {
        let exportedAt = Date(timeIntervalSince1970: 1_796_400_000)
        let empty = BackupSnapshot(exportedAt: exportedAt, projects: [], items: [])
        let emptyMD = BackupExporter.renderMarkdown(empty)
        #expect(emptyMD.contains("# نسخة احتياطية — مساعدي"))
        #expect(emptyMD.contains("- **عدد العناصر:** 0"))
        #expect(emptyMD.contains("- **المشاريع:** لا توجد"))
        #expect(emptyMD.contains("لا توجد عناصر محفوظة بعد."))

        let alarmReminder = ExportItem(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_796_395_000),
            kind: .reminder,
            title: "اجتماع الصباح",
            transcript: "تذكير باجتماع الصباح",
            notes: nil,
            project: "العمل",
            due: Date(timeIntervalSince1970: 1_796_420_000),
            completedAt: nil,
            alertType: .alarm
        )
        let completedReminder = ExportItem(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_796_390_000),
            kind: .reminder,
            title: "شراء الحليب",
            transcript: "اشتر الحليب",
            notes: nil,
            project: nil,
            due: Date(timeIntervalSince1970: 1_796_391_000),
            completedAt: Date(timeIntervalSince1970: 1_796_392_000),
            alertType: .notification
        )
        let noteItem = ExportItem(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_796_385_000),
            kind: .note,
            title: "قائمة السفر",
            transcript: "تأكد من الجواز والشاحن",
            notes: "- [ ] جواز السفر\n- [x] الشاحن",
            project: "سفر",
            due: nil,
            completedAt: nil,
            alertType: .notification
        )

        let full = BackupSnapshot(
            exportedAt: exportedAt,
            projects: ["العمل", "سفر"],
            items: [noteItem, alarmReminder, completedReminder]
        )
        let md = BackupExporter.renderMarkdown(full)
        #expect(md.contains("- **عدد العناصر:** 3"))
        #expect(md.contains("- **المشاريع:** العمل، سفر"))
        #expect(md.contains("## اجتماع الصباح"))
        #expect(md.contains("- **النوع:** منبّه"))
        #expect(md.contains("- **المشروع:** العمل"))
        #expect(md.contains("- **الحالة:** قيد الانتظار"))
        #expect(md.contains("## شراء الحليب"))
        #expect(md.contains("- **الحالة:** مكتمل ("))
        #expect(md.contains("### المحتوى المرتّب\n- [ ] جواز السفر"))
        #expect(md.contains("### التفريغ الصوتي الأصلي\nتأكد من الجواز والشاحن"))
        #expect(md.contains("---"))

        // Verify descending sort order (most recent first: اجتماع الصباح -> شراء الحليب -> قائمة السفر)
        let firstIdx = md.range(of: "## اجتماع الصباح")?.lowerBound
        let secondIdx = md.range(of: "## شراء الحليب")?.lowerBound
        let thirdIdx = md.range(of: "## قائمة السفر")?.lowerBound
        #expect(firstIdx != nil && secondIdx != nil && thirdIdx != nil)
        if let firstIdx, let secondIdx, let thirdIdx {
            #expect(firstIdx < secondIdx)
            #expect(secondIdx < thirdIdx)
        }
    }

    @Test func testSuggestedFilenameUsesGregorianDateAndWesternDigits() {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = 2026
        components.month = 12
        components.day = 5
        components.hour = 10
        let fixedDate = components.date!

        let jsonName = BackupExporter.suggestedFilename(for: .json, date: fixedDate)
        let mdName = BackupExporter.suggestedFilename(for: .markdown, date: fixedDate)
        #expect(jsonName.hasPrefix("musaidi-backup-2026-12-"))
        #expect(jsonName.hasSuffix(".json"))
        #expect(mdName.hasPrefix("musaidi-backup-2026-12-"))
        #expect(mdName.hasSuffix(".md"))
    }

    @Test func testFormatDurationHandlesNormalAndEdgeValues() {
        #expect(BackupExporter.formatDuration(0) == "00:00")
        #expect(BackupExporter.formatDuration(5) == "00:05")
        #expect(BackupExporter.formatDuration(65) == "01:05")
        #expect(BackupExporter.formatDuration(125.9) == "02:05")
        #expect(BackupExporter.formatDuration(-12) == "00:00")
        #expect(BackupExporter.formatDuration(.nan) == "00:00")
        #expect(BackupExporter.formatDuration(.infinity) == "00:00")
    }

    @Test func testDecodeAndValidateAcceptsValidSnapshotAndNormalizesProjects() throws {
        let item = ExportItem(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_796_400_000),
            kind: .reminder,
            title: "  مراجعة التقرير  ",
            transcript: "راجع التقرير",
            notes: "   ",
            project: " العمل ",
            due: Date(timeIntervalSince1970: 1_800_000_000),
            completedAt: nil,
            alertType: .alarm
        )
        let snapshot = BackupSnapshot(
            schemaVersion: 1,
            exportedAt: Date(timeIntervalSince1970: 1_796_400_000),
            projects: [" الصحة ", "الصحة"],
            items: [item]
        )
        let data = try BackupExporter.encodeJSON(snapshot)
        let validated = try BackupExporter.decodeAndValidate(data)
        #expect(validated.projects == ["الصحة", "العمل"])
        #expect(validated.items[0].title == "مراجعة التقرير")
        #expect(validated.items[0].notes == nil)
        #expect(validated.items[0].project == "العمل")
        #expect(validated.items[0].alertType == .alarm)
    }

    @Test func testDecodeAndValidateRejectsUnsupportedAndMalformedBackups() throws {
        #expect(throws: BackupImportError.invalidFile) {
            try BackupExporter.decodeAndValidate(Data("not json".utf8))
        }

        let futureVersion = BackupSnapshot(schemaVersion: 99, projects: [], items: [])
        #expect(throws: BackupImportError.unsupportedSchemaVersion(99)) {
            try BackupExporter.decodeAndValidate(try BackupExporter.encodeJSON(futureVersion))
        }

        let nonReminderWithDue = BackupSnapshot(
            projects: [],
            items: [ExportItem(
                id: UUID(),
                createdAt: Date(),
                kind: .note,
                title: "ملاحظة بموعد",
                transcript: "نص",
                due: Date()
            )]
        )
        #expect(throws: BackupImportError.self) {
            try BackupExporter.decodeAndValidate(try BackupExporter.encodeJSON(nonReminderWithDue))
        }

        let emptyTitle = BackupSnapshot(
            projects: [],
            items: [ExportItem(
                id: UUID(),
                createdAt: Date(),
                kind: .idea,
                title: "   ",
                transcript: "فكرة"
            )]
        )
        #expect(throws: BackupImportError.self) {
            try BackupExporter.decodeAndValidate(try BackupExporter.encodeJSON(emptyTitle))
        }
    }
}
