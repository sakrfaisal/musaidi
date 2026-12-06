import Foundation
import Testing
@testable import MusaidiCore

@Suite struct ProposalTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func json(_ overrides: [String: Any] = [:]) throws -> Data {
        var value: [String: Any] = ["transcript": "ذكرني أراجع البيلد", "type": "reminder", "title": "مراجعة البيلد",
            "project": "لمسة", "due": "2030-01-04T17:00:00+03:00", "confidence": 0.94, "question": NSNull()]
        value.merge(overrides) { _, new in new }
        return try JSONSerialization.data(withJSONObject: value)
    }
    @Test func testHighConfidenceFutureReminderCanSave() throws {
        let proposal = try Proposal.decode(json())
        let assessment = try ProposalValidator.assess(proposal, projects: ["لمسة"], now: now)
        #expect(assessment.canSaveAutomatically)
        #expect(assessment.draft.kind == .reminder)
        #expect(assessment.draft.due == ProposalValidator.parseDate("2030-01-04T14:00:00Z"))
    }
    @Test func testMultipleItemsMarkerAndArrayAreAlwaysRejected() throws {
        for data in [try json(["question": "MULTIPLE_ITEMS", "confidence": 1]),
                     try json(["question": " \nMULTIPLE_ITEMS\t", "confidence": 1]),
                     try json(["question": Proposal.multipleMessage]),
                     try json(["question": " \(Proposal.multipleMessage)\n"]),
                     Data("[]".utf8), Data(#"{"items": [{}, {}]}"#.utf8)] {
            #expect(throws: InputError.multipleItems) { try Proposal.decode(data) }
        }
    }
    @Test func testAssessmentCannotTurnPaddedMultipleMarkerIntoManualReview() {
        let proposal = Proposal(transcript: "عنصران", type: .note, title: "عنصران", project: nil,
                                due: nil, confidence: 1, question: " MULTIPLE_ITEMS ")
        #expect(throws: InputError.multipleItems) {
            try ProposalValidator.assess(proposal, projects: [], now: now)
        }
    }
    @Test func testStrictBoundaryRejectsMissingUnknownMalformedAndWrongTypes() throws {
        var missing = try JSONSerialization.jsonObject(with: json()) as! [String: Any]
        missing.removeValue(forKey: "question")
        let data = try JSONSerialization.data(withJSONObject: missing)
        for input in [data, try json(["extra": "ignored?"]), try json(["type": "debt"]),
                      try json(["confidence": "0.95"]), try json(["confidence": true]),
                      try json(["confidence": 1.5]), try json(["title": "  "]),
                      Data("```json\n{}\n```".utf8), Data("null".utf8)] {
            #expect(throws: (any Error).self) { try Proposal.decode(input) }
        }
    }
    @Test func testUnknownProjectLowConfidenceAndQuestionRequireReview() throws {
        for input in [try json(["project": "جديد"]), try json(["confidence": 0.84]), try json(["question": "الساعة كم؟"]), try json(["question": ""])] {
            let proposal = try Proposal.decode(input)
            #expect(!(try ProposalValidator.assess(proposal, projects: ["لمسة"], now: now).canSaveAutomatically))
        }
    }
    @Test func testInvalidMissingAndPastReminderDatesRequireReview() throws {
        for due: Any in [NSNull(), "2020-01-01T10:00:00Z", "2030-01-04T17:00:00", "غدًا", "2030-01-04", "2030-02-30T17:00:00+03:00"] {
            let proposal = try Proposal.decode(json(["due": due]))
            #expect(!(try ProposalValidator.assess(proposal, projects: ["لمسة"], now: now).canSaveAutomatically))
        }
    }
    @Test func testNotesCannotSmuggleReminderDate() throws {
        let proposal = try Proposal.decode(json(["type": "note"]))
        let assessment = try ProposalValidator.assess(proposal, projects: ["لمسة"], now: now)
        #expect(!(assessment.canSaveAutomatically))
        #expect(assessment.draft.due == nil)
    }
    @Test func testFinalValidationCannotBeBypassedByManualConfirmation() throws {
        let good = ItemDraft(transcript: "نص", kind: .reminder, title: "عنوان", project: "لمسة", due: now.addingTimeInterval(60))
        try ProposalValidator.validateForSave(good, projects: ["لمسة"], now: now)
        var draft = good; draft.due = now
        #expect(throws: (any Error).self) { try ProposalValidator.validateForSave(draft, projects: ["لمسة"], now: now) }
        draft = good; draft.project = "جديد"
        #expect(throws: (any Error).self) { try ProposalValidator.validateForSave(draft, projects: ["لمسة"], now: now) }
        draft = good; draft.title = " "
        #expect(throws: (any Error).self) { try ProposalValidator.validateForSave(draft, projects: ["لمسة"], now: now) }
    }
    @Test func testFractionalSecondsAndOffset() {
        #expect(ProposalValidator.parseDate("2030-01-04T17:00:00.000+03:00") == ProposalValidator.parseDate("2030-01-04T14:00:00Z"))
    }
    @Test func testPersistedProposalRetainsExplicitNullFields() throws {
        let proposal = try Proposal.decode(json(["type": "note", "project": NSNull(), "due": NSNull()]))
        #expect(try Proposal.decode(JSONEncoder().encode(proposal)) == proposal)
    }
    @Test func testAlarmDetectionFromVoiceTranscript() throws {
        let alarmTranscripts = [
            "نبهني الساعة سبع الصباح للمستشفى",
            "صحني بعد نص ساعة",
            "حط منبه قبل الاجتماع بربع ساعة",
            "ابي منبه لصلاة الفجر",
            "منبه 6:00 صباحاً"
        ]
        for text in alarmTranscripts {
            let proposal = Proposal(transcript: text, type: .reminder, title: "عنوان", project: nil, due: "2030-01-04T07:00:00+03:00", confidence: 0.95, question: nil)
            let assessment = try ProposalValidator.assess(proposal, projects: [], now: now)
            #expect(assessment.draft.alertType == .alarm, "Expected .alarm for: \(text)")
        }

        let reminderTranscripts = [
            "ذكرني أشتري حليب بعد الدوام",
            "تذكير بموعد السيارة",
            "لا تحط منبه بس ذكرني إذا وصلت"
        ]
        for text in reminderTranscripts {
            let proposal = Proposal(transcript: text, type: .reminder, title: "عنوان", project: nil, due: "2030-01-04T17:00:00+03:00", confidence: 0.95, question: nil)
            let assessment = try ProposalValidator.assess(proposal, projects: [], now: now)
            #expect(assessment.draft.alertType == .notification, "Expected .notification for: \(text)")
        }
    }
    @Test func testExplicitAlertTypeDecoding() throws {
        let alarmJSON = try json(["alertType": "alarm"])
        let alarmProposal = try Proposal.decode(alarmJSON)
        #expect(alarmProposal.alertType == .alarm)

        let notifJSON = try json(["alertType": "notification"])
        let notifProposal = try Proposal.decode(notifJSON)
        #expect(notifProposal.alertType == .notification)
    }
}

@Suite struct DateBoundaryRegressionTests {
    @Test func fractionalDatesRetainWallClockAndTimezone() throws {
        let baseline = try #require(ProposalValidator.parseDate("2030-01-04T14:00:00Z"))
        for text in ["2030-01-04T14:00:00.999Z", "2030-01-04T17:00:00.999+03:00",
                     "2030-01-04t09:00:00.999-05:00", "2030-01-04t14:00:00.999z"] {
            let date = try #require(ProposalValidator.parseDate(text))
            #expect(abs(date.timeIntervalSince(baseline) - 0.999) < 0.001)
        }
    }
    @Test func normalizedInvalidDatesAndTimesAreStillRejected() {
        for text in ["2030-02-30T17:00:00.999+03:00", "2030-01-04T24:00:00Z",
                     "2030-01-04T17:60:00Z", "2030-01-04T17:00:61Z",
                     "2030-01-04T17:00:00+03:60", "2030-01-04T17:00:00+24:00"] {
            #expect(ProposalValidator.parseDate(text) == nil)
        }
    }
}


@Suite struct StructuredContentTests {
    private func proposal(_ title: String = "مهام") -> Proposal {
        Proposal(transcript: "تفريغ كامل", type: .note, title: title, notes: "- [ ] قهوة\n- [x] حليب", project: nil, due: nil, confidence: 0.99, question: nil)
    }
    @Test func acceptsGroupedEnvelopeAndLegacyObject() throws {
        let item = proposal()
        let result = AnalysisResult(transcript: "تفريغ كامل", items: [item, item])
        #expect(try AnalysisResult.decode(JSONEncoder().encode(result)) == result)
        #expect(try AnalysisResult.decode(JSONEncoder().encode(item)).items == [item])
    }
    @Test func rejectsMalformedGroupsAndInternalTitles() throws {
        for json in [#"{"transcript":"نص","items":[]}"#, #"{"transcript":"نص","items":[],"extra":1}"#] {
            #expect(throws: (any Error).self) { try AnalysisResult.decode(Data(json.utf8)) }
        }
        #expect(throws: InputError.invalidFields) { try Proposal.decode(JSONEncoder().encode(proposal("MULTIPLE_ITEMS"))) }
    }
    @Test func editsCannotSetMetadataOrEmptyContent() throws {
        #expect(try ContentEdit.decode(Data(#"{"title":"عنوان","notes":"نص"}"#.utf8)).notes == "نص")
        for json in [#"{"title":"عنوان","notes":"نص","due":"2030"}"#, #"{"title":"","notes":"نص"}"#, #"{"title":"عنوان","notes":""}"#] {
            #expect(throws: (any Error).self) { try ContentEdit.decode(Data(json.utf8)) }
        }
    }
    @Test func parsesParagraphsHeadingsAndListKinds() {
        #expect(MarkdownBlock.parse("تفصيل") == .paragraph("تفصيل"))
        #expect(MarkdownBlock.parse("## عنوان") == .heading("عنوان"))
        #expect(MarkdownBlock.parse("  - [x] منجز") == .check("منجز", true))
        #expect(MarkdownBlock.parse("- [ ] عمل") == .check("عمل", false))
        #expect(MarkdownBlock.parse("- نقطة") == .bullet("نقطة"))
        #expect(MarkdownBlock.parse("1. خطوة") == .numbered("1. خطوة"))
    }
    @Test func draftRoundTripPreservesOriginalAndCheckedState() throws {
        let draft = ItemDraft(transcript: "النص الأصلي", kind: .note, title: "عنوان", project: nil, due: nil, notes: "- [x] عمل")
        #expect(try JSONDecoder().decode(ItemDraft.self, from: JSONEncoder().encode(draft)) == draft)
    }
}


@Suite struct ChecklistEditTests {
    @Test func reorderedAndRephrasedTasksKeepCompletion() throws {
        let edit = ContentEdit(title: "قائمة", notes: "- [x] ثاني جديد\n- [ ] أول جديد\n- [x] إضافة", checklistOrigins: [1, 0, -1])
        let result = try edit.preservingChecks(from: "- [x] أول\n- [ ] ثاني", cleanup: true)
        #expect(result.notes == "- [ ] ثاني جديد\n- [x] أول جديد\n- [ ] إضافة")
    }
    @Test func cleanupCannotDropTasksOrReferenceUnknownTask() {
        for edit in [ContentEdit(title: "قائمة", notes: "نص"), ContentEdit(title: "قائمة", notes: "- [ ] عمل", checklistOrigins: [99])] {
            #expect(throws: InputError.invalidFields) { try edit.preservingChecks(from: "- [x] أول", cleanup: true) }
        }
    }
    @Test func onlyChecklistCheckmarksDifferReturnsTrue() {
        let baseDraft = ItemDraft(transcript: "تسوق", kind: .note, title: "أغراض", project: "المنزل", due: nil, notes: "- [ ] خبز\n  - [ ] حليب\n- [x] جبن")
        let updatedDraft = ItemDraft(transcript: "تسوق", kind: .note, title: "أغراض", project: "المنزل", due: nil, notes: "- [x] خبز\n  - [X] حليب\n- [ ] جبن")
        #expect(updatedDraft.hasOnlyChecklistModifications(from: baseDraft))
        #expect(baseDraft.hasOnlyChecklistModifications(from: updatedDraft))
    }
    @Test func nonChecklistOrContentModificationsReturnFalse() {
        let baseDraft = ItemDraft(transcript: "تسوق", kind: .note, title: "أغراض", project: "المنزل", due: nil, notes: "- [ ] خبز\n- [ ] حليب")

        // Title modified
        var diffTitle = baseDraft; diffTitle.title = "أغراض جديدة"
        #expect(!diffTitle.hasOnlyChecklistModifications(from: baseDraft))

        // Kind modified
        var diffKind = baseDraft; diffKind.kind = .reminder
        #expect(!diffKind.hasOnlyChecklistModifications(from: baseDraft))

        // Due modified
        var diffDue = baseDraft; diffDue.due = Date()
        #expect(!diffDue.hasOnlyChecklistModifications(from: baseDraft))

        // Transcript modified
        var diffTranscript = baseDraft; diffTranscript.transcript = "شراء"
        #expect(!diffTranscript.hasOnlyChecklistModifications(from: baseDraft))

        // Project modified
        var diffProject = baseDraft; diffProject.project = "العمل"
        #expect(!diffProject.hasOnlyChecklistModifications(from: baseDraft))

        // AlertType modified
        let reminderBase = ItemDraft(transcript: "تذكير", kind: .reminder, title: "موعد", project: nil, due: Date(), notes: "- [ ] تحضير", alertType: .notification)
        var diffAlert = reminderBase; diffAlert.alertType = .alarm
        #expect(!diffAlert.hasOnlyChecklistModifications(from: reminderBase))

        // Text content modified
        var diffText = baseDraft; diffText.notes = "- [ ] خبز بلدي\n- [ ] حليب"
        #expect(!diffText.hasOnlyChecklistModifications(from: baseDraft))

        // Line count modified (added line)
        var addedLine = baseDraft; addedLine.notes = "- [ ] خبز\n- [ ] حليب\n- [ ] بيض"
        #expect(!addedLine.hasOnlyChecklistModifications(from: baseDraft))

        // Indentation modified
        var diffIndent = baseDraft; diffIndent.notes = "  - [ ] خبز\n- [ ] حليب"
        #expect(!diffIndent.hasOnlyChecklistModifications(from: baseDraft))

        // Bullet line (non-check) modified
        let bulletBase = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: "- نقطة 1\n- نقطة 2")
        let bulletDiff = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: "- نقطة 1\n- نقطة مختلفة")
        #expect(!bulletDiff.hasOnlyChecklistModifications(from: bulletBase))
    }
    @Test func identicalOrEmptyNotesReturnTrue() {
        let empty1 = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: nil)
        let empty2 = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: "")
        let empty3 = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: nil)
        #expect(empty1.hasOnlyChecklistModifications(from: empty3))
        #expect(empty1.hasOnlyChecklistModifications(from: empty2))
    }
}
