import Foundation
import Testing
@testable import MusaidiCore

@Suite struct ReminderTimePolicyTests {
    private func date(_ text: String) -> Date { ProposalValidator.parseDate(text)! }
    private func result(_ source: String, due: String = "2026-11-03T10:30:00+03:00") -> AnalysisResult {
        AnalysisResult(transcript: source, items: [Proposal(transcript: source, type: .reminder,
            title: "إحضار الأطفال", notes: "إحضار الأطفال من المدرسة.", project: nil,
            due: due, confidence: 0.99, question: nil)])
    }
    private func resolve(_ source: String, at: String = "2026-11-02T10:14:00+03:00", due: String = "2026-11-03T10:30:00+03:00") -> AnalysisResult {
        ReminderTimePolicy.apply(result(source, due: due), source: source, capturedAt: date(at), timeZoneID: "Asia/Riyadh")
    }
    @Test func reportedSchoolReminderUsesToday() throws {
        let source = "ذكرني أروح أجيب الجهال من المدرسة الساعة 10:30 دقيقة."
        let item = resolve(source).items[0]
        #expect(item.due == "2026-11-02T10:30:00+03:00")
        let assessment = try ProposalValidator.assess(item, projects: [], now: date("2026-11-02T10:14:20+03:00"))
        #expect(assessment.canSaveAutomatically)
        #expect(assessment.draft.transcript == source)
        #expect(assessment.draft.due == date("2026-11-02T10:30:00+03:00"))
    }
    @Test func arabicDigitsAndUTCProposalUseCaptureZone() {
        #expect(resolve("ذكرني الساعة ١٠:٣٠ دقيقة", due: "2026-11-03T07:30:00Z").items[0].due == "2026-11-02T10:30:00+03:00")
        #expect(resolve("ذكرني الساعة 00:30", at: "2026-11-01T21:14:00Z").items[0].due == "2026-11-02T00:30:00+03:00")
    }
    @Test(arguments: ["أمس", "غدًا", "بكرة", "الثلاثاء", "3 نوفمبر", "3/11", "بعد يومين", "كل يوم", "next Tuesday"])
    func explicitDayIsNotOverridden(day: String) {
        #expect(resolve("ذكرني أجيب الجهال \(day) الساعة 10:30").items[0].due == "2026-11-03T10:30:00+03:00")
    }
    @Test func elapsedClockAsksInsteadOfRollingDayOrPeriod() throws {
        let item = resolve("ذكرني الساعة 10:30", at: "2026-11-02T10:39:00+03:00").items[0]
        #expect(item.due == nil); #expect(item.question != nil)
        #expect(!(try ProposalValidator.assess(item, projects: [], now: date("2026-11-02T10:39:00+03:00"))).canSaveAutomatically)
    }
    @Test func delayedProcessingDoesNotMoveOriginalDay() throws {
        let item = resolve("ذكرني الساعة 10:30").items[0]
        #expect(item.due == "2026-11-02T10:30:00+03:00")
        #expect(!(try ProposalValidator.assess(item, projects: [], now: date("2026-11-03T10:00:00+03:00"))).canSaveAutomatically)
    }
    @Test func explicitPeriodsAnd24HourClocks() {
        #expect(resolve("ذكرني الساعة 4:30 مساءً").items[0].due == "2026-11-02T16:30:00+03:00")
        #expect(resolve("ذكرني مساءً الساعة 4:30").items[0].due == "2026-11-02T16:30:00+03:00")
        #expect(resolve("ذكرني الساعة 16:30").items[0].due == "2026-11-02T16:30:00+03:00")
        #expect(resolve("ذكرني الساعة 12:30 صباحًا", at: "2026-11-02T00:14:00+03:00").items[0].due == "2026-11-02T00:30:00+03:00")
    }
    @Test func multipleClocksAndGroupsStayWithSemanticAnalysis() {
        let source = "ذكرني الساعة 10:30 والساعة 11:30"
        #expect(resolve(source).items[0].due == "2026-11-03T10:30:00+03:00")
        let single = result("الساعة 10:30")
        let group = AnalysisResult(transcript: single.transcript, items: single.items + single.items)
        #expect(ReminderTimePolicy.apply(group, source: group.transcript, capturedAt: date("2026-11-02T10:14:00+03:00"), timeZoneID: "Asia/Riyadh") == group)
    }

    @Test func policyPreservesExplicitAlertType() {
        let source = "صحّني الساعة 10:30"
        let alarmInput = AnalysisResult(transcript: source, items: [
            Proposal(transcript: source, type: .reminder, title: "الاستيقاظ", notes: "مهم", project: nil,
                     due: "2026-11-03T10:30:00+03:00", confidence: 0.99, question: nil, alertType: .alarm)
        ])
        let alarmResolved = ReminderTimePolicy.apply(alarmInput, source: source, capturedAt: date("2026-11-02T10:14:00+03:00"), timeZoneID: "Asia/Riyadh")
        #expect(alarmResolved.items[0].alertType == .alarm)

        let notifInput = AnalysisResult(transcript: source, items: [
            Proposal(transcript: source, type: .reminder, title: "مكالمة", notes: "مهم", project: nil,
                     due: "2026-11-03T10:30:00+03:00", confidence: 0.99, question: nil, alertType: .notification)
        ])
        let notifResolved = ReminderTimePolicy.apply(notifInput, source: source, capturedAt: date("2026-11-02T10:14:00+03:00"), timeZoneID: "Asia/Riyadh")
        #expect(notifResolved.items[0].alertType == .notification)
    }
}
