import Foundation
import SwiftData
import MusaidiCore

// MARK: - Review and Analysis

extension AppStore {
    /// Batch review must not trust the original proposal: the person may have
    /// fixed the project, date, or type in the editor since then.
    func reviewReadiness(_ id: UUID, now: Date = Date()) -> ReviewReadiness {
        guard let capture = try? capture(id) else { return .blocked("العنصر غير موجود.") }
        return reviewReadiness(capture, projects: nil, now: now)
    }

    func reviewReadiness(_ capture: Capture, projects cachedProjects: [String]?, now: Date = Date()) -> ReviewReadiness {
        switch capture.state {
        case .saved: return .saved
        case .review, .committing: break
        default: return .blocked("العنصر بانتظار المعالجة. أعد المحاولة بعد اكتمالها.")
        }
        if let readError = capture.reviewReadError { return .blocked(readError) }
        guard let data = capture.reviewDraftData,
              let draft = try? JSONDecoder().decode(ItemDraft.self, from: data) else {
            if let message = capture.message?.trimmed, !message.isEmpty { return .blocked(message) }
            return .blocked("لا توجد مسودة صالحة. افتح العنصر أو أعد المعالجة.")
        }
        let proposal = capture.proposalData.flatMap { try? Proposal.decode($0) }
        if let proposal {
            if proposal.confidence < ProposalValidator.automaticConfidence {
                return .blocked("ثقة منخفضة في الفهم. افتح العنصر، راجعه، ثم احفظه منفردًا.")
            }
            if let question = proposal.question?.trimmed, !question.isEmpty {
                return .blocked(question)
            }
        } else if capture.state == .review,
                  let message = capture.message?.trimmed, !message.isEmpty {
            // A legacy proposal without metadata may still carry a warning we cannot verify.
            return .blocked(message)
        }
        if draft.kind == .reminder, draft.alertType == .alarm {
            switch NotificationService.alarmPermission {
            case .unsupported:
                return .blocked("المنبّه يتطلب iOS 26 أو أحدث. اختر إشعارًا لهذا العنصر.")
            case .denied:
                return .blocked("إذن المنبّهات غير ممنوح. فعّله من الإعدادات أو اختر إشعارًا.")
            default: break
            }
        }
        let projects: [String]
        if let cachedProjects {
            projects = cachedProjects
        } else {
            do { projects = try projectNames() } catch { return .blocked("تعذّرت قراءة المشاريع.") }
        }
        do {
            try ProposalValidator.validateForSave(draft, projects: projects, now: now)
            return .ready
        } catch let error as InputError {
            return .blocked(Self.reviewBlockReason(for: error, draft: draft, projects: projects))
        } catch {
            return .blocked(error.localizedDescription)
        }
    }

    private static func reviewBlockReason(for error: InputError, draft: ItemDraft,
                                          projects: [String]) -> String {
        switch error {
        case .invalidDate:
            return draft.kind == .reminder
                ? "حدّد موعدًا في المستقبل."
                : "هذا العنصر ليس تذكيرًا، ولا يقبل موعدًا."
        case .invalidFields:
            if draft.title.trimmed.isEmpty { return "أضف عنوانًا للعنصر." }
            if draft.title.count > 300 { return "العنوان طويل جدًا." }
            if draft.transcript.trimmed.isEmpty { return "النص الأصلي فارغ." }
            if draft.transcript.count > 20_000 { return "النص الأصلي طويل جدًا." }
            if let project = draft.project, !projects.contains(project) {
                return "المشروع «\(project)» غير موجود."
            }
            return "راجع العنوان والمحتوى قبل الحفظ."
        default:
            return error.errorDescription ?? "راجع العنصر قبل الحفظ."
        }
    }

    /// Saves every ready member of a group, one at a time, and reports what is
    /// left. A failure in one item never stops or hides the others.
    func saveReady(inGroup groupID: UUID) async -> GroupSaveResult {
        let members = ((try? captures()) ?? [])
            .filter { $0.groupID == groupID }
            .sorted { $0.createdAt < $1.createdAt }
        guard !isBusy else {
            var remaining: [UUID: String] = [:]
            for member in members where member.state != .saved {
                remaining[member.id] = "العملية الحالية لم تنتهِ بعد."
            }
            return GroupSaveResult(savedCount: 0, remaining: remaining)
        }
        var savedCount = 0
        var failures: [UUID: String] = [:]
        for member in members where reviewReadiness(member.id).isReady {
            // Background processing may start between items; do not save concurrently.
            if isBusy {
                failures[member.id] = "توقّف الحفظ مؤقتًا. أعد المحاولة."
                continue
            }
            guard let draft = reviewDraft(member.id) else {
                failures[member.id] = "لا توجد مسودة صالحة."
                continue
            }
            if await save(id: member.id, draft: draft, showSuccess: false) {
                savedCount += 1
            } else {
                let message = (try? capture(member.id))?.message?.trimmed
                if let message, !message.isEmpty { failures[member.id] = message }
                else if let error = errorMessage?.trimmed, !error.isEmpty { failures[member.id] = error }
                else { failures[member.id] = "لم يكتمل الحفظ. أعد المحاولة." }
            }
        }
        var remaining: [UUID: String] = [:]
        for member in members where member.state != .saved {
            let readiness = reviewReadiness(member.id)
            remaining[member.id] = failures[member.id] ?? readiness.reason ?? "لم يُحفظ."
        }
        if savedCount > 0 {
            Haptics.playSuccess()
            VoiceOverAnnouncement.broadcast(remaining.isEmpty
                ? "تم حفظ كل العناصر الجاهزة"
                : "حُفظ \(savedCount)، وبقي \(remaining.count)")
        }
        return GroupSaveResult(savedCount: savedCount, remaining: remaining)
    }

    func analyze(input: CaptureInput, persona: AssistantPersona,
                 onAttempt: (@MainActor @Sendable (Int, Int) -> Void)? = nil) async throws -> AnalysisResult {
        if let analysisProvider { return try await analysisProvider(input, projectNames(), persona) }
        return try await assistantClient().analyze(input: input, projects: projectNames(), persona: persona, onAttempt: onAttempt)
    }

    func assistantClient() -> GeminiClient {
        GeminiClient(apiKeys: Config.geminiAPIKeys, model: Config.geminiModel, attemptTimeout: Config.geminiAttemptTimeout)
    }

    func applyAnalysis(_ analysis: AnalysisResult, capture: Capture, automatic: Bool) async throws {
        let analysis = automatic ? ReminderTimePolicy.apply(analysis, source: analysis.transcript,
            capturedAt: capture.createdAt, timeZoneID: capture.timeZoneID) : analysis
        let group = analysis.items.count > 1 ? (capture.groupID ?? UUID()) : capture.groupID
        let projects = try projectNames()
        let now = Date()
        var targets: [Capture] = []
        var firstAssessment: ProposalAssessment?
        // Materialize every child before any await; retries reuse these durable capture IDs.
        for (index, proposal) in analysis.items.enumerated() {
            let target: Capture
            if index == 0 { target = capture }
            else {
                target = Capture(text: analysis.transcript, audioFilename: capture.audioFilename, state: .review)
                target.createdAt = capture.createdAt; target.timeZoneID = capture.timeZoneID
                context.insert(target)
            }
            let resolvedExplicitAlertType: AlertType?
            if let explicit = proposal.alertType {
                resolvedExplicitAlertType = explicit
            } else if analysis.items.count > 1 {
                let itemText = proposal.transcript.trimmed != analysis.transcript.trimmed
                    ? proposal.transcript
                    : [proposal.title, proposal.notes].compactMap { $0 }.joined(separator: " ")
                resolvedExplicitAlertType = ProposalValidator.detectAlertType(from: itemText)
            } else {
                resolvedExplicitAlertType = nil
            }
            let normalized = Proposal(transcript: analysis.transcript, type: proposal.type, title: proposal.title,
                notes: proposal.notes, project: proposal.project, due: proposal.due,
                confidence: proposal.confidence, question: proposal.question, alertType: resolvedExplicitAlertType)
            let assessment = try ProposalValidator.assess(normalized, projects: projects, now: now)
            if index == 0 { firstAssessment = assessment }
            target.groupID = group; target.text = analysis.transcript
            target.proposalData = try JSONEncoder().encode(normalized)
            target.reviewDraftData = try JSONEncoder().encode(assessment.draft)
            target.state = .review; target.retryAt = nil
            target.message = assessment.questions.joined(separator: "\n")
            targets.append(target)
        }
        try persist()
        if automatic, targets.count == 1, let firstAssessment, firstAssessment.canSaveAutomatically,
           let data = capture.reviewDraftData, let draft = try? JSONDecoder().decode(ItemDraft.self, from: data) {
            await save(id: capture.id, draft: draft)
        }
    }

    func reviewDraft(_ id: UUID) -> ItemDraft? {
        guard let capture = try? capture(id), let data = capture.reviewDraftData else { return nil }
        return try? JSONDecoder().decode(ItemDraft.self, from: data)
    }

    func restoreReview(id: UUID, snapshot: ReviewSnapshot) throws {
        guard !isAssisting, !isSaving, let capture = try capture(id),
              capture.state == .review || capture.state == .committing else { throw InputError.invalidFields }
        capture.reviewDraftData = snapshot.draft
        capture.proposalData = snapshot.proposal
        capture.reviewData = snapshot.turns
        capture.message = snapshot.message
        try persist()
    }

    @discardableResult func rememberReview(id: UUID, draft: ItemDraft) -> Bool {
        do {
            guard let capture = try capture(id) else { throw InputError.invalidFields }
            if let readError = capture.reviewReadError { errorMessage = readError; return false }
            capture.reviewDraftData = try JSONEncoder().encode(draft)
            try persist()
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    func reviewTurns(id: UUID) -> [ReviewTurn] {
        guard let capture = try? capture(id), let data = capture.reviewData else { return [] }
        return (try? JSONDecoder().decode([ReviewTurn].self, from: data)) ?? []
    }

    func answerReview(id: UUID, draft: ItemDraft, answer: String, retry: Bool = false) async -> ItemDraft? {
        guard !isBusy, !recorder.isRecording, let capture = try? capture(id) else { return nil }
        isAssisting = true
        defer { isAssisting = false; Task { await processQueue() } }
        do {
            if let readError = capture.reviewReadError { errorMessage = readError; return nil }
            var turns = reviewTurns(id: id)
            if !retry {
                guard !answer.trimmed.isEmpty, answer.count <= 20_000 else { throw InputError.invalidFields }
                turns.append(ReviewTurn(question: capture.message ?? "", answer: answer, answeredAt: Date(), draft: draft))
            }
            guard !turns.isEmpty else { throw InputError.invalidFields }
            capture.reviewData = try JSONEncoder().encode(turns)
            capture.reviewDraftData = try JSONEncoder().encode(draft)
            try persist()
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let history = String(decoding: try encoder.encode(turns), as: UTF8.self)
            let text = "استكمل المراجعة ولا تنشئ ملاحظة من الإجابة. التفريغ الأصلي ثابت. المسودة الحالية وتعديلات المستخدم مرجع؛ غيّر فقط ما توضحه الإجابة وحافظ على alertType الحالي ما لم يطلب المستخدم تغييره. وقت التسجيل للأوقات النسبية في الأصل، وansweredAt للأوقات النسبية في كل إجابة. إذا كانت هذه مجموعة فلا تفصل هذا العنصر مرة أخرى. السياق JSON:\n" + history
            let input = CaptureInput(text: text, audio: nil, capturedAt: capture.createdAt, timeZoneID: capture.timeZoneID)
            let result: AnalysisResult
            if let analysisProvider { result = try await analysisProvider(input, projectNames(), persona) }
            else { result = try await assistantClient().clarify(input: input, projects: projectNames(), persona: persona) }
            guard result.items.count == 1, let proposal = result.items.first else { throw InputError.invalidFields }
            let preservedAlertType: AlertType = proposal.type == .reminder ? (proposal.alertType ?? draft.alertType) : .notification
            let proposalWithAlertType = Proposal(
                transcript: proposal.transcript,
                type: proposal.type,
                title: proposal.title,
                notes: proposal.notes,
                project: proposal.project,
                due: proposal.due,
                confidence: proposal.confidence,
                question: proposal.question,
                alertType: preservedAlertType
            )
            let reviewed = ReminderTimePolicy.apply(AnalysisResult(transcript: draft.transcript, items: [proposalWithAlertType]),
                source: turns.last!.answer, capturedAt: turns.last!.answeredAt, timeZoneID: capture.timeZoneID)
            let normalized = reviewed
            try await applyAnalysis(normalized, capture: capture, automatic: false)
            return reviewDraft(id)
        } catch { errorMessage = error.localizedDescription; return nil }
    }

}
