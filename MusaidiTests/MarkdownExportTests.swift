import Foundation
import Testing
import MusaidiCore
@testable import Musaidi

@Suite struct MarkdownExportTests {

    @Test func testSavedItemFormattedMarkdownIncludesAllMetadata() {
        let due = Date(timeIntervalSince1970: 1_700_000_000)
        let item = SavedItem(
            id: UUID(),
            draft: ItemDraft(
                transcript: "تفاصيل الملاحظة الصوتية الكاملة",
                kind: .reminder,
                title: "شراء المستلزمات",
                project: "المنزل",
                due: due
            )
        )
        item.isReady = true

        let md = item.formattedMarkdown
        #expect(md.contains("# شراء المستلزمات"))
        #expect(md.contains("- **النوع:** تذكير"))
        #expect(md.contains("- **المشروع:** المنزل"))
        #expect(md.contains("- **الموعد:**"))
        #expect(md.contains("- **الحالة:** قيد الانتظار"))
        #expect(md.contains("### التفريغ الصوتي الأصلي"))
        #expect(md.contains("تفاصيل الملاحظة الصوتية الكاملة"))
    }

    @Test func testSavedItemCompletedMarkdownReflectsStatus() {
        let completed = Date(timeIntervalSince1970: 1_700_000_500)
        let item = SavedItem(
            id: UUID(),
            draft: ItemDraft(
                transcript: "ملاحظة منجزة",
                kind: .reminder,
                title: "مهمة منجزة",
                project: nil,
                due: nil
            )
        )
        item.completedAt = completed

        let md = item.formattedMarkdown
        #expect(md.contains("# مهمة منجزة"))
        #expect(md.contains("- **الحالة:** مكتمل"))
        #expect(!md.contains("- **المشروع:**"))
    }

    @Test func testItemDraftFormattedMarkdown() {
        let draft = ItemDraft(
            transcript: "فكرة لتطبيق جديد لتنظيم المواعيد",
            kind: .idea,
            title: "تطبيق مواعيد",
            project: "مشاريع برمجية",
            due: nil
        )

        let md = draft.formattedMarkdown
        #expect(md.contains("# تطبيق مواعيد"))
        #expect(md.contains("- **النوع:** فكرة"))
        #expect(md.contains("- **المشروع:** مشاريع برمجية"))
        #expect(md.contains("فكرة لتطبيق جديد لتنظيم المواعيد"))
    }

    @Test func testEmptyTranscriptDoesNotOutputDetailsSection() {
        let draft = ItemDraft(
            transcript: "   ",
            kind: .note,
            title: "ملاحظة سريعة",
            project: nil,
            due: nil
        )

        let md = draft.formattedMarkdown
        #expect(md.contains("# ملاحظة سريعة"))
        #expect(!md.contains("### التفريغ الصوتي الأصلي"))
    }
}
