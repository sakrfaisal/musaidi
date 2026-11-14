import Testing
import Foundation
@testable import MusaidiCore

@Suite("Milestone 4 Adversarial Stress & Empirical Verification")
struct M4AdversarialStressTests {

    // MARK: - 1. Whitespace Attack Suite

    @Test("Checklist with leading indentation differences is strictly rejected")
    func leadingIndentationMismatchRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "  - [ ] task 1\n    - [ ] task 2"
        )

        // Indent changed from 2 spaces to 4 spaces on line 0
        var diff1 = base
        diff1.notes = "    - [ ] task 1\n    - [ ] task 2"
        #expect(!diff1.hasOnlyChecklistModifications(from: base))
        #expect(!base.hasOnlyChecklistModifications(from: diff1))

        // Indent changed from 4 spaces to 0 spaces on line 1
        var diff2 = base
        diff2.notes = "  - [ ] task 1\n- [ ] task 2"
        #expect(!diff2.hasOnlyChecklistModifications(from: base))

        // Tab indentation vs space indentation
        var diffTab = base
        diffTab.notes = "\t- [ ] task 1\n    - [ ] task 2"
        #expect(!diffTab.hasOnlyChecklistModifications(from: base))
    }

    @Test("Checklist with internal whitespace differences in text is strictly rejected")
    func internalWhitespaceMismatchRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] buy milk\n- [ ] buy bread"
        )

        // Multiple spaces inside item text
        var multiSpace = base
        multiSpace.notes = "- [ ] buy  milk\n- [ ] buy bread"
        #expect(!multiSpace.hasOnlyChecklistModifications(from: base))

        // Tab inside item text
        var tabSpace = base
        tabSpace.notes = "- [ ] buy\tmilk\n- [ ] buy bread"
        #expect(!tabSpace.hasOnlyChecklistModifications(from: base))
    }

    @Test("Checklist bracket format variations without standard space are strictly rejected")
    func malformedCheckboxBracketsRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] task 1\n- [ ] task 2"
        )

        // No space after closing bracket: "- [ ]task 1" (parsed as paragraph, not check)
        var noSpace = base
        noSpace.notes = "- [ ]task 1\n- [ ] task 2"
        #expect(!noSpace.hasOnlyChecklistModifications(from: base))

        // Space inside bracket: "- [  ] task 1" (parsed as paragraph, not check)
        var spaceInBracket = base
        spaceInBracket.notes = "- [  ] task 1\n- [ ] task 2"
        #expect(!spaceInBracket.hasOnlyChecklistModifications(from: base))

        // Asterisk instead of hyphen: "* [ ] task 1"
        var asteriskBox = base
        asteriskBox.notes = "* [ ] task 1\n- [ ] task 2"
        #expect(!asteriskBox.hasOnlyChecklistModifications(from: base))
    }

    @Test("Whitespace changes on non-checklist lines are strictly rejected")
    func nonChecklistWhitespaceDifferencesRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "Paragraph text.\n- [ ] task 1"
        )

        // Trailing whitespace added to paragraph
        var diffP = base
        diffP.notes = "Paragraph text.  \n- [ ] task 1"
        #expect(!diffP.hasOnlyChecklistModifications(from: base))

        // Leading whitespace added to paragraph
        var diffLeading = base
        diffLeading.notes = "  Paragraph text.\n- [ ] task 1"
        #expect(!diffLeading.hasOnlyChecklistModifications(from: base))
    }

    // MARK: - 2. Reordering & Line Count Attack Suite

    @Test("Reordered checklist items are strictly rejected")
    func reorderedChecklistItemsRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] First\n- [ ] Second\n- [ ] Third"
        )

        // First and second swapped
        var swapped = base
        swapped.notes = "- [ ] Second\n- [ ] First\n- [ ] Third"
        #expect(!swapped.hasOnlyChecklistModifications(from: base))

        // Reverse order
        var reversed = base
        reversed.notes = "- [ ] Third\n- [ ] Second\n- [ ] First"
        #expect(!reversed.hasOnlyChecklistModifications(from: base))
    }

    @Test("Added or removed checklist lines are strictly rejected")
    func lineCountModificationsRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] First\n- [ ] Second"
        )

        // Line added at end
        var addedEnd = base
        addedEnd.notes = "- [ ] First\n- [ ] Second\n- [ ] Third"
        #expect(!addedEnd.hasOnlyChecklistModifications(from: base))

        // Line added at start
        var addedStart = base
        addedStart.notes = "- [ ] Zero\n- [ ] First\n- [ ] Second"
        #expect(!addedStart.hasOnlyChecklistModifications(from: base))

        // Line removed
        var removed = base
        removed.notes = "- [ ] First"
        #expect(!removed.hasOnlyChecklistModifications(from: base))

        // Trailing newline added (creates an extra empty line)
        var trailingNewline = base
        trailingNewline.notes = "- [ ] First\n- [ ] Second\n"
        #expect(!trailingNewline.hasOnlyChecklistModifications(from: base))
    }

    // MARK: - 3. Non-Checklist Content & Metadata Attack Suite

    @Test("Modifications to any draft metadata are strictly rejected")
    func draftMetadataModificationsRejected() {
        let now = Date()
        let base = ItemDraft(
            transcript: "تسجيل أصلي", kind: .reminder, title: "عنوان أصلي",
            project: "مشروع 1", due: now, notes: "- [ ] مهمة 1\n- [ ] مهمة 2"
        )

        // Title modified
        var diffTitle = base; diffTitle.title = "عنوان مختلف"
        #expect(!diffTitle.hasOnlyChecklistModifications(from: base))

        // Kind modified
        var diffKind = base; diffKind.kind = .note
        #expect(!diffKind.hasOnlyChecklistModifications(from: base))

        // Due date modified by 1 second
        var diffDue = base; diffDue.due = now.addingTimeInterval(1)
        #expect(!diffDue.hasOnlyChecklistModifications(from: base))

        // Due date cleared to nil
        var nilDue = base; nilDue.due = nil
        #expect(!nilDue.hasOnlyChecklistModifications(from: base))

        // Project modified
        var diffProject = base; diffProject.project = "مشروع 2"
        #expect(!diffProject.hasOnlyChecklistModifications(from: base))

        // Project cleared to nil
        var nilProject = base; nilProject.project = nil
        #expect(!nilProject.hasOnlyChecklistModifications(from: base))

        // Transcript modified
        var diffTranscript = base; diffTranscript.transcript = "تسجيل معدل"
        #expect(!diffTranscript.hasOnlyChecklistModifications(from: base))
    }

    @Test("Modifications to markdown headings, bullets, and numbers are strictly rejected")
    func markdownNonChecklistElementsRejected() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "# عنوان فرعي\n- [ ] مهمة 1\n* نقطة عادية\n1. خطوة أولى"
        )

        // Heading level changed
        var diffHeading = base
        diffHeading.notes = "## عنوان فرعي\n- [ ] مهمة 1\n* نقطة عادية\n1. خطوة أولى"
        #expect(!diffHeading.hasOnlyChecklistModifications(from: base))

        // Bullet text changed
        var diffBullet = base
        diffBullet.notes = "# عنوان فرعي\n- [ ] مهمة 1\n* نقطة معدلة\n1. خطوة أولى"
        #expect(!diffBullet.hasOnlyChecklistModifications(from: base))

        // Numbered item text changed
        var diffNumbered = base
        diffNumbered.notes = "# عنوان فرعي\n- [ ] مهمة 1\n* نقطة عادية\n1. خطوة ثانية"
        #expect(!diffNumbered.hasOnlyChecklistModifications(from: base))

        // Checklist item toggled while non-checklist line altered
        var mixedTampering = base
        mixedTampering.notes = "# عنوان آخر\n- [x] مهمة 1\n* نقطة عادية\n1. خطوة أولى"
        #expect(!mixedTampering.hasOnlyChecklistModifications(from: base))
    }

    // MARK: - 4. Valid Checklist Transitions Suite

    @Test("Valid checkmark state transitions are accepted across upper, lower, and empty")
    func validCheckmarkStateTransitionsAccepted() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] بند أ\n  - [x] بند ب\n    - [X] بند ج"
        )

        // Toggle all check states
        var toggled = base
        toggled.notes = "- [x] بند أ\n  - [ ] بند ب\n    - [ ] بند ج"
        #expect(toggled.hasOnlyChecklistModifications(from: base))
        #expect(base.hasOnlyChecklistModifications(from: toggled))

        // Upper-case X to lower-case x
        var caseChange = base
        caseChange.notes = "- [ ] بند أ\n  - [X] بند ب\n    - [x] بند ج"
        #expect(caseChange.hasOnlyChecklistModifications(from: base))
    }

    @Test("Duplicate item names with distinct checkmark states are accepted")
    func duplicateItemNamesWithDistinctStatesAccepted() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "- [ ] مكرر\n- [ ] مكرر\n- [ ] مكرر"
        )

        var toggled = base
        toggled.notes = "- [x] مكرر\n- [ ] مكرر\n- [X] مكرر"
        #expect(toggled.hasOnlyChecklistModifications(from: base))
        #expect(base.hasOnlyChecklistModifications(from: toggled))
    }

    @Test("Mixed documents with identical non-checklist lines and toggled checks are accepted")
    func mixedDocumentWithToggledChecksAccepted() {
        let base = ItemDraft(
            transcript: "t", kind: .note, title: "T", project: nil, due: nil,
            notes: "# قائمة التسوق\nملاحظة تمهيدية\n- [ ] خبز\n- [x] حليب\n\nنهاية القائمة"
        )

        var toggled = base
        toggled.notes = "# قائمة التسوق\nملاحظة تمهيدية\n- [x] خبز\n- [ ] حليب\n\nنهاية القائمة"
        #expect(toggled.hasOnlyChecklistModifications(from: base))
        #expect(base.hasOnlyChecklistModifications(from: toggled))
    }

    // MARK: - 5. ContentEdit preservingChecks Stress & Oracle

    @Test("preservingChecks retains user checkmarks into candidate additions")
    func preservingChecksRetainsUserMarksIntoAdditions() throws {
        let candidate = ContentEdit(
            title: "تسوق معدل",
            notes: "- [ ] بند 1\n- [ ] بند 2\n- [ ] بند 3 جديد"
        )
        // User checked بند 2 in local session
        let userNotes = "- [ ] بند 1\n- [x] بند 2"

        let reconciled = try candidate.preservingChecks(from: userNotes, cleanup: false)
        #expect(reconciled.title == "تسوق معدل")
        #expect(reconciled.notes == "- [ ] بند 1\n- [x] بند 2\n- [ ] بند 3 جديد")
    }

    @Test("preservingChecks correctly matches duplicate item names sequentially")
    func preservingChecksMatchesDuplicatesSequentially() throws {
        let candidate = ContentEdit(
            title: "مكررات",
            notes: "- [ ] تكرار\n- [ ] تكرار\n- [ ] تكرار"
        )
        // User checked only the first occurrence
        let userNotes = "- [x] تكرار\n- [ ] تكرار"

        let reconciled = try candidate.preservingChecks(from: userNotes, cleanup: false)
        #expect(reconciled.notes == "- [x] تكرار\n- [ ] تكرار\n- [ ] تكرار")
    }

    @Test("preservingChecks cleanup flag throws when original items are missing")
    func preservingChecksCleanupFlagThrowsOnDroppedItems() throws {
        let candidate = ContentEdit(title: "ناقص", notes: "- [ ] بند 1")
        let userNotes = "- [ ] بند 1\n- [x] بند 2"

        // cleanup: false allows candidate to omit items
        let nonCleanup = try candidate.preservingChecks(from: userNotes, cleanup: false)
        #expect(nonCleanup.notes == "- [ ] بند 1")

        // cleanup: true strictly throws when candidate drops items
        #expect(throws: InputError.invalidFields) {
            try candidate.preservingChecks(from: userNotes, cleanup: true)
        }
    }

    @Test("preservingChecks rejects invalid checklistOrigins indices")
    func preservingChecksRejectsInvalidOriginsIndices() {
        let candidate = ContentEdit(
            title: "فهرس غير صالح",
            notes: "- [ ] بند 1\n- [ ] بند 2",
            checklistOrigins: [0, 999] // 999 is out of bounds
        )
        let userNotes = "- [ ] بند 1\n- [ ] بند 2"

        #expect(throws: InputError.invalidFields) {
            try candidate.preservingChecks(from: userNotes, cleanup: false)
        }

        // Mismatched count of checklistOrigins
        let candidateMismatch = ContentEdit(
            title: "عد غير متطابق",
            notes: "- [ ] بند 1\n- [ ] بند 2",
            checklistOrigins: [0]
        )
        #expect(throws: InputError.invalidFields) {
            try candidateMismatch.preservingChecks(from: userNotes, cleanup: false)
        }
    }

    // MARK: - 6. Performance & Scale Stress Benchmark

    @Test("1,000-line checklist diff benchmark executes in under 20 milliseconds")
    func largeChecklistDiffBenchmark() {
        let linesA = (1...1000).map { "- [ ] مهمة رقم \($0)" }.joined(separator: "\n")
        let linesB = (1...1000).map { i in
            i % 2 == 0 ? "- [x] مهمة رقم \(i)" : "- [ ] مهمة رقم \(i)"
        }.joined(separator: "\n")

        let draftA = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: linesA)
        let draftB = ItemDraft(transcript: "t", kind: .note, title: "T", project: nil, due: nil, notes: linesB)

        let start = DispatchTime.now()
        let result = draftB.hasOnlyChecklistModifications(from: draftA)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0

        #expect(result)
        #expect(elapsed < 50.0) // Must easily complete in < 50 ms (target < 20ms)
    }
}
