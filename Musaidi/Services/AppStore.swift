import Foundation
import SwiftData
import Observation
import MusaidiCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Background Task Management (R-07)

public protocol BackgroundTaskManaging: Sendable {
    func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

#if canImport(UIKit)
public final class ApplicationBackgroundTaskManager: BackgroundTaskManaging, @unchecked Sendable {
    public init() {}
    public func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
            }
        } else {
            return DispatchQueue.main.sync {
                UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
            }
        }
    }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                UIApplication.shared.endBackgroundTask(identifier)
            }
        } else {
            DispatchQueue.main.sync {
                UIApplication.shared.endBackgroundTask(identifier)
            }
        }
    }
}
#endif

public final class NoopBackgroundTaskManager: BackgroundTaskManaging, @unchecked Sendable {
    public init() {}
    public func beginBackgroundTask(name: String?, expirationHandler: (@Sendable () -> Void)?) -> UIBackgroundTaskIdentifier {
        .invalid
    }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
}

/// Whether a grouped review item can be saved in one batch, computed from the
/// draft the person is looking at rather than from the original proposal.
struct ReviewReadiness: Equatable {
    enum Status: Equatable { case ready, saved, blocked }
    let status: Status
    let reason: String?
    var isReady: Bool { status == .ready }
    static let ready = ReviewReadiness(status: .ready, reason: nil)
    static let saved = ReviewReadiness(status: .saved, reason: nil)
    static func blocked(_ reason: String) -> ReviewReadiness {
        ReviewReadiness(status: .blocked, reason: reason)
    }
}

struct GroupSaveResult: Equatable {
    let savedCount: Int
    /// Unsaved members keyed by id, each with a reason the person can act on.
    let remaining: [UUID: String]
}

@MainActor @Observable final class AppStore: ItemRepository {
    typealias ProposalProvider = @MainActor (CaptureInput, [String], AssistantPersona, @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> Proposal
    typealias AnalysisProvider = @MainActor (CaptureInput, [String], AssistantPersona) async throws -> AnalysisResult
    typealias ContentEditProvider = @MainActor (CaptureInput, ItemDraft) async throws -> ContentEdit
    @ObservationIgnored private let analysisProvider: AnalysisProvider?
    @ObservationIgnored private let contentEditProvider: ContentEditProvider?
    typealias LegacyProposalProvider = @MainActor (CaptureInput, [String], @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> Proposal
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored let context: ModelContext
    let recorder = AudioRecorder()
    let playback = AudioPlaybackCoordinator()
    @ObservationIgnored private var isForeground = true
    let connectivity: Connectivity
    @ObservationIgnored private let notifications: any ReminderScheduling
    @ObservationIgnored private let alertActions: AlertActionQueue
    @ObservationIgnored private var isDrainingAlertActions = false
    @ObservationIgnored private let backgroundTaskManager: any BackgroundTaskManaging
    @ObservationIgnored private var backgroundTaskExpired = false
    @ObservationIgnored private let proposalProvider: ProposalProvider
    @ObservationIgnored private let usesLiveAnalysis: Bool
    @ObservationIgnored private let hasAPIConfiguration: Bool
    @ObservationIgnored var recordingID: UUID?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    private(set) var isAssisting = false
    private var editRecordingID: UUID?
    private var editAudioFilename: String?
    private(set) var isProcessing = false
    private(set) var isSaving = false
    private(set) var isStartingRecording = false
    private(set) var isFinishingRecording = false
    private(set) var isRestoring = false
    var errorMessage: String? { didSet { errorOffersSettings = false } }
    var errorOffersSettings = false
    /// A non-blocking issue affecting one or more already-saved reminders.
    /// Saved reminders stay visible; only their system alert needs attention.
    private(set) var alertIssueMessage: String?
    private(set) var alertIssueOffersSettings = false
    /// Last known system state for each reminder's alert. Display only; never hides the item.
    private(set) var alertStates: [UUID: ReminderAlertState] = [:]
    @ObservationIgnored private var lastAlertIssueSignature: String?
    var successID: UUID?
    var selectedReminderID: UUID?
    var isBusy: Bool { isProcessing || isSaving || isStartingRecording || isRestoring || isAssisting || isFinishingRecording }
    // Capturing is independent of the network worker. Database mutations remain on MainActor.
    var canAcceptCapture: Bool { !isStartingRecording && !isRestoring && !isAssisting && !isFinishingRecording }
    /// User-facing thinking state: active analysis, local persistence, or recording finalization.
    var isThinking: Bool { isProcessing || isSaving || isFinishingRecording }

    var persona: AssistantPersona {
        get {
            guard let raw = UserDefaults.standard.string(forKey: AssistantPersona.storageKey),
                  let p = AssistantPersona(rawValue: raw) else {
                return .default
            }
            return p
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: AssistantPersona.storageKey)
        }
    }

    init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
         connectivity: Connectivity? = nil, proposalProvider: ProposalProvider? = nil,
         analysisProvider: AnalysisProvider? = nil, contentEditProvider: ContentEditProvider? = nil,
         backgroundTaskManager: (any BackgroundTaskManaging)? = nil,
         alertActions: AlertActionQueue? = nil) {
        self.container = container
        context = container.mainContext
        self.notifications = notifications ?? NotificationService()
        self.alertActions = alertActions ?? AlertActionQueue()
        self.connectivity = connectivity ?? Connectivity()
        self.analysisProvider = analysisProvider
        self.contentEditProvider = contentEditProvider
        #if canImport(UIKit)
        self.backgroundTaskManager = backgroundTaskManager ?? ApplicationBackgroundTaskManager()
        #else
        self.backgroundTaskManager = backgroundTaskManager ?? NoopBackgroundTaskManager()
        #endif
        usesLiveAnalysis = proposalProvider == nil
        hasAPIConfiguration = proposalProvider != nil || analysisProvider != nil || Config.isConfigured
        self.proposalProvider = proposalProvider ?? { input, projects, persona, progress in
            try await GeminiClient(apiKeys: Config.geminiAPIKeys, model: Config.geminiModel,
                                   attemptTimeout: Config.geminiAttemptTimeout)
                .propose(input: input, projects: projects, persona: persona, onAttempt: progress)
        }
        context.autosaveEnabled = false
        recorder.onFinish = { [weak self] reason in self?.finishRecording(reason) }
        self.connectivity.onReconnect = { [weak self] in Task { await self?.processQueue() } }
        if let service = self.notifications as? NotificationService {
            service.onResponse = { [weak self] action in
                await self?.handleAlertAction(action)
            }
        }
    }

    func handleAlertAction(_ action: NotificationResponseAction) async {
        switch action {
        case .open(let id):
            selectedReminderID = id
        case .complete(let id):
            alertActions.enqueue(.complete(id))
            await drainAlertActions()
        case .snooze(let id):
            // The target is fixed now so a retry cannot push the reminder twice.
            alertActions.enqueue(.snooze(id, due: QuickSnooze.plusOneHour()))
            await drainAlertActions()
        }
    }

    func drainAlertActions() async {
        guard !isDrainingAlertActions, !isSaving, !isRestoring else { return }
        isDrainingAlertActions = true
        defer { isDrainingAlertActions = false }

        for queued in alertActions.actions {
            switch queued.action {
            case .complete(let id):
                guard let item = try? item(id) else {
                    alertActions.remove(queued.id)
                    continue
                }
                if item.completedAt != nil || item.kind != .reminder {
                    alertActions.remove(queued.id)
                } else if applyCompletion(item) {
                    alertActions.remove(queued.id)
                } else {
                    alertActions.markAttempt(queued.id)
                    reportActionIssue("تعذّر إتمام التذكير من الإشعار. افتح التطبيق وأعد المحاولة.")
                    return
                }
            case .snooze(let id, let due):
                guard let item = try? item(id), item.kind == .reminder, item.completedAt == nil else {
                    alertActions.remove(queued.id)
                    continue
                }
                guard due > Date() else {
                    alertActions.remove(queued.id)
                    reportActionIssue("تعذّر تنفيذ التأجيل لأن موعده مضى. افتح التذكير وحدّد موعدًا جديدًا.")
                    continue
                }
                var draft = item.draft
                draft.due = due
                if await save(id: id, draft: draft, showSuccess: false, drainsQueue: false) {
                    alertActions.remove(queued.id)
                } else {
                    alertActions.markAttempt(queued.id)
                    reportActionIssue("تعذّر تنفيذ التأجيل من الإشعار. سيبقى محفوظًا للمحاولة عند الفتح التالي.")
                    return
                }
            }
        }
    }

    private func reportActionIssue(_ text: String) {
        alertIssueMessage = text
        alertIssueOffersSettings = false
    }

    convenience init(container: ModelContainer, notifications: (any ReminderScheduling)? = nil,
                     connectivity: Connectivity? = nil, proposalProvider: @escaping LegacyProposalProvider) {
        self.init(container: container, notifications: notifications, connectivity: connectivity,
                  proposalProvider: { input, projects, _, progress in
            try await proposalProvider(input, projects, progress)
        })
    }

    func captures() throws -> [Capture] {
        try context.fetch(FetchDescriptor<Capture>(sortBy: [SortDescriptor(\.createdAt)]))
    }
    func items() throws -> [SavedItem] { try context.fetch(FetchDescriptor<SavedItem>()) }
    func projectNames() throws -> [String] {
        try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.name)])).map(\.name)
    }
    func capture(_ id: UUID) throws -> Capture? {
        var query = FetchDescriptor<Capture>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }
    func item(_ id: UUID) throws -> SavedItem? {
        var query = FetchDescriptor<SavedItem>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }

    private func persist() throws {
        do { try context.save() } catch { context.rollback(); throw error }
    }

    func suspend() {
        isForeground = false
        retryTask?.cancel(); retryTask = nil
        recorder.stop(.interrupted)
        playback.stop()
    }

    func dismissAlertIssue() {
        alertIssueMessage = nil
        alertIssueOffersSettings = false
    }

    func alertState(for item: SavedItem) -> ReminderAlertState? {
        if item.kind != .reminder { return .notApplicable }
        if item.completedAt != nil { return .completed }
        return alertStates[item.id]
    }

    private func alertState(for error: Error) -> ReminderAlertState {
        guard let error = error as? NotificationError else { return .needsRepair(.system) }
        switch error {
        case .denied: return .blocked(.permissionDenied)
        case .capacity: return .blocked(.capacity)
        case .alarmDenied: return .blocked(.alarmPermissionDenied)
        case .alarmCapacity: return .blocked(.capacity)
        case .alarmUnavailable: return .blocked(.unsupported)
        }
    }

    private func updateAlertIssue(states: [UUID: ReminderAlertState]) {
        let issues = states.filter {
            switch $0.value {
            case .blocked, .needsRepair: return true
            default: return false
            }
        }
        guard !issues.isEmpty else {
            lastAlertIssueSignature = nil
            dismissAlertIssue()
            return
        }
        let signature = issues
            .map { "\($0.key.uuidString):\(String(describing: $0.value))" }
            .sorted()
            .joined(separator: "|")
        guard signature != lastAlertIssueSignature else { return }
        lastAlertIssueSignature = signature

        let blocks = issues.values.compactMap { state -> ReminderAlertBlock? in
            if case .blocked(let block) = state { return block }
            return nil
        }
        if blocks.contains(.permissionDenied) {
            alertIssueMessage = "الإشعارات غير مفعّلة لبعض المواعيد. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = true
        } else if blocks.contains(.alarmPermissionDenied) || blocks.contains(.alarmPermissionNotDetermined) {
            alertIssueMessage = "إذن المنبّه غير ممنوح لبعض المواعيد. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = true
        } else if blocks.contains(.capacity) {
            alertIssueMessage = "حد التنبيهات ممتلئ لبعض المواعيد. أكمل تذكيرًا أو احذفه ثم أعد المحاولة."
            alertIssueOffersSettings = false
        } else if blocks.contains(.unsupported) {
            alertIssueMessage = "بعض المواعيد مضبوطة على منبّه لا يدعمه هذا النظام. يمكنك تحويلها إلى إشعار."
            alertIssueOffersSettings = false
        } else {
            alertIssueMessage = "تعذّر تحديث بعض التنبيهات. المواعيد محفوظة وتظهر في القوائم."
            alertIssueOffersSettings = false
        }
    }
    func activate() async {
        isForeground = true
        guard !isBusy, !recorder.isRecording else { return }
        isRestoring = true
        do {
            if !started {
                for capture in try captures() {
                    if capture.state == .processing { capture.state = .queued }
                    if capture.state == .recording {
                        capture.state = .review
                        capture.message = "توقف التسجيل قبل إرساله. استمع إليه ثم أعد المعالجة أو سجّل من جديد."
                    }
                }
                try persist(); started = true
            }
            for capture in try captures() where capture.state == .deleting {
                try finishDeletion(capture)
            }
            let allItems = try items()
            // Keep every active reminder, including overdue ones, so an alarm that is
            // about to ring is never treated as an orphan and canceled.
            let retained = allItems.filter { $0.kind == .reminder && $0.completedAt == nil }
            await notifications.reconcile(keeping: Set(retained.map(\.id)))
            // Recover interrupted commits, including a crash between saving and scheduling.
            // A completed reminder may legitimately keep or lack a past date, so it is
            // always safe to finish its commit; notes need no date at all.
            for capture in try captures() where capture.state == .committing {
                guard let item = try item(capture.id) else { continue }
                if item.completedAt != nil || item.kind != .reminder
                    || item.due.map({ $0 > Date() }) == true {
                    await save(id: item.id, draft: item.draft, showSuccess: false)
                }
            }

            let expectations = retained.filter(\.isReady).compactMap { item -> ReminderExpectation? in
                guard let due = item.due, due > Date() else { return nil }
                return ReminderExpectation(id: item.id, title: item.title, due: due, alertType: item.alertType)
            }
            var states: [UUID: ReminderAlertState] = [:]
            for item in allItems {
                if item.kind != .reminder { states[item.id] = .notApplicable }
                else if item.completedAt != nil { states[item.id] = .completed }
            }

            if let inspected = await notifications.inspect(expectations) {
                // Differential repair: only missing, outdated, or duplicate alerts are written.
                for expectation in expectations {
                    var state = inspected[expectation.id] ?? .unknown
                    if case .needsRepair = state {
                        do {
                            try await notifications.schedule(id: expectation.id, title: expectation.title,
                                                             due: expectation.due, alertType: expectation.alertType)
                            state = .scheduled
                        } catch {
                            state = alertState(for: error)
                        }
                    }
                    states[expectation.id] = state
                }
            } else {
                // A scheduler without inspection support keeps the previous behavior.
                for expectation in expectations {
                    do {
                        try await notifications.schedule(id: expectation.id, title: expectation.title,
                                                         due: expectation.due, alertType: expectation.alertType)
                        states[expectation.id] = .scheduled
                    } catch {
                        states[expectation.id] = alertState(for: error)
                    }
                }
            }
            alertStates = states
            updateAlertIssue(states: states)
        } catch { errorMessage = error.localizedDescription }
        isRestoring = false
        await processQueue()
        await drainAlertActions()
        armRetry()
    }

    @discardableResult func submit(text: String) -> Bool {
        guard !text.trimmed.isEmpty, canAcceptCapture, !recorder.isRecording else { return false }
        guard text.count <= 20_000 else { errorMessage = "اكتب عنصرًا أقصر من 20 ألف حرف."; return false }
        do {
            context.insert(Capture(text: text.trimmed)); try persist()
            successID = nil
            Task { await processQueue() }
            return true
        } catch { errorMessage = "تعذّر حفظ النص محليًا: \(error.localizedDescription)"; return false }
    }

    func toggleRecording() async {
        if recorder.isRecording { recorder.stop(); return }
        guard canAcceptCapture else { return }
        isStartingRecording = true
        defer {
            isStartingRecording = false
            Task { await processQueue() }
        }
        guard await recorder.permission() else {
            errorMessage = "فعّل إذن الميكروفون من إعدادات مساعدي، أو استخدم الكتابة."
            errorOffersSettings = true
            Haptics.playWarning()
            return
        }
        let id = UUID()
        let filename = AudioFiles.filename(for: id)
        do {
            let url = try AudioFiles.url(for: filename)
            let capture = Capture(id: id, audioFilename: filename, state: .recording)
            context.insert(capture); try persist()
            successID = nil
            recordingID = id
            playback.stop()
            do {
                try recorder.start(url: url)
                Haptics.playRecordStart()
                VoiceOverAnnouncement.broadcast("بدأ تسجيل الصوت، تحدث الآن")
            } catch {
                capture.state = .review; capture.message = "تعذّر بدء التسجيل. احذف المحاولة وسجّل من جديد."
                try persist(); recordingID = nil
                Haptics.playWarning()
                throw error
            }
        } catch {
            errorMessage = error.localizedDescription
            Haptics.playWarning()
        }
    }

    private func finishRecording(_ reason: RecordingEnd) {
        if let id = editRecordingID {
            editRecordingID = nil
            if let filename = editAudioFilename, let item = try? item(id), var session = contentSession(item) {
                let previousFilename = session.audioFilename
                session.audioFilename = filename
                session.error = reason.shouldSend ? nil : "توقف تسجيل أمر التعديل. بقي الصوت في المسودة ويمكنك إعادة المحاولة أو تسجيل أمر جديد."
                item.editData = try? JSONEncoder().encode(session)
                do {
                    try persist()
                    if previousFilename != filename { try AudioFiles.remove(previousFilename) }
                    if reason.shouldSend { Task { await processContentEdit(item) } }
                } catch { errorMessage = error.localizedDescription }
            }
            editAudioFilename = nil
            return
        }

        guard let id = recordingID else { return }
        recordingID = nil
        do {
            guard let capture = try capture(id), let filename = capture.audioFilename else { return }
            capture.state = .review
            do {
                try AudioFiles.validateRecording(at: AudioFiles.url(for: filename))
                if reason.shouldSend {
                    capture.state = .queued
                    capture.message = nil
                } else {
                    capture.message = "توقف التسجيل قبل إرساله. استمع إليه ثم اختر إعادة المعالجة إذا كان مكتملًا."
                }
            } catch { capture.message = error.localizedDescription }
            try persist()
            if capture.state == .queued { isFinishingRecording = true }
            Task { await processQueue() }
        } catch { errorMessage = "تعذّر حفظ التسجيل: \(error.localizedDescription)" }
    }

    func processQueue() async {
        guard isForeground, started, connectivity.isOnline,
              !isProcessing, !isSaving, !isStartingRecording, !isRestoring, !isAssisting,
              !recorder.isRecording else {
            isFinishingRecording = false
            return
        }
        isProcessing = true
        isFinishingRecording = false
        backgroundTaskExpired = false
        let backgroundTaskID = backgroundTaskManager.beginBackgroundTask(name: "Musaidi.ProcessQueue") { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.backgroundTaskExpired = true
                }
            } else {
                Task { @MainActor in
                    self?.backgroundTaskExpired = true
                }
            }
        }
        defer {
            backgroundTaskManager.endBackgroundTask(backgroundTaskID)
            isProcessing = false
            armRetry()
        }
        do {
            // Re-fetch after each await so recordings arriving during an earlier request are drained too.
            // Pause starting the next request while the microphone is active; an existing request can finish.
            while (isForeground || backgroundTaskID != .invalid) && !backgroundTaskExpired && connectivity.isOnline && !recorder.isRecording && !isStartingRecording && !isSaving {
                guard let capture = try captures().first(where: {
                    $0.state == .queued && ($0.retryAt ?? .distantPast) <= Date()
                }) else { break }
                if !hasAPIConfiguration {
                    capture.message = InputError.missingKey.localizedDescription
                    try persist(); break
                }
                capture.state = .processing; capture.message = nil; try persist()
                do {
                    let audioURL = try capture.audioFilename.map { try AudioFiles.url(for: $0) }
                    let audio = try await Task.detached(priority: .userInitiated) {
                        try audioURL.map { try Data(contentsOf: $0) }
                    }.value
                    let mimeType = capture.audioFilename?.hasSuffix(".m4a") == true ? "audio/m4a" : "audio/wav"
                    let input = CaptureInput(text: capture.text, audio: audio, audioMimeType: mimeType,
                        capturedAt: capture.createdAt, timeZoneID: capture.timeZoneID)
                    let currentPersona = self.persona
                    let analysis: AnalysisResult
                    if usesLiveAnalysis {
                        analysis = try await analyze(input: input, persona: currentPersona)
                    } else {
                        let proposal = try await proposalProvider(input, projectNames(), currentPersona) { attempt, total in
                            capture.message = "جارٍ فهم التسجيل… المحاولة \(attempt) من \(total)"
                        }
                        analysis = AnalysisResult(transcript: proposal.transcript, items: [proposal])
                    }
                    try await applyAnalysis(AnalysisResult(transcript: input.text ?? analysis.transcript, items: analysis.items), capture: capture, automatic: true)
                } catch {
                    let willRetry = (error as? InputError) != .multipleItems
                        && (error is URLError || (error as? GeminiError)?.retryable == true)
                    if (error as? InputError) == .multipleItems {
                        capture.state = .rejected; capture.proposalData = nil
                        Haptics.playWarning()
                    } else if willRetry {
                        capture.state = .queued; capture.attempts += 1
                        // Bounded retry cadence, persisted across launches. No busy loop on quotas.
                        let delay = min(3600.0, 30 * pow(2, Double(min(capture.attempts, 7))))
                        capture.retryAt = Date().addingTimeInterval(delay)
                    } else { capture.state = .review }
                    capture.message = captureErrorMessage(for: error, willRetry: willRetry); try persist()
                }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    /// The system's `localizedDescription` for network errors is technical and can appear
    /// in the device language. Keep capture messages short, Arabic, and honest about the retry.
    private func captureErrorMessage(for error: Error, willRetry: Bool) -> String {
        let saved = willRetry
            ? " التسجيل محفوظ على جهازك وستُعاد المحاولة تلقائيًا."
            : " التسجيل محفوظ على جهازك."
        if let url = error as? URLError {
            switch url.code {
            case .timedOut:
                return "تأخر رد خدمة الفهم." + saved
            case .notConnectedToInternet, .networkConnectionLost:
                return "انقطع الاتصال قبل اكتمال الفهم." + saved
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .badServerResponse:
                return "تعذّر الوصول إلى خدمة الفهم." + saved
            default:
                return "تعذّرت المعالجة عبر الشبكة." + saved
            }
        }
        if let gemini = error as? GeminiError, let message = gemini.errorDescription {
            return message
        }
        if let input = error as? InputError, let message = input.errorDescription {
            return message
        }
        return willRetry
            ? "تعذّرت المعالجة مؤقتًا. التسجيل محفوظ وستُعاد المحاولة تلقائيًا."
            : "تعذّرت المعالجة. التسجيل محفوظ ويمكنك إعادة المعالجة."
    }

    private func armRetry() {
        retryTask?.cancel()
        guard isForeground, hasAPIConfiguration, connectivity.isOnline, !recorder.isRecording, !isStartingRecording,
              !isSaving, !isRestoring,
              let queue = try? captures(),
              let next = queue.filter({ $0.state == .queued }).map({ $0.retryAt ?? Date() }).min() else { return }
        let delay = max(1, next.timeIntervalSinceNow)
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            await self?.processQueue()
        }
    }

    func retry(_ capture: Capture) {
        guard !isBusy, capture.state == .queued || capture.state == .review || capture.state == .rejected else { return }
        do {
            if let readError = capture.reviewReadError { errorMessage = readError; return }
            if let filename = capture.audioFilename {
                try AudioFiles.validateRecording(at: AudioFiles.url(for: filename))
            }
            capture.state = .queued; capture.retryAt = nil; capture.message = nil; try persist()
            Task { await processQueue() }
        } catch { errorMessage = error.localizedDescription }
    }

    func prepare(id: UUID, draft: ItemDraft) throws {
        let capture = try capture(id)
        let existingItem = try item(id)
        guard capture != nil || existingItem != nil else { throw InputError.invalidFields }
        if let capture, ![.review, .committing, .saved].contains(capture.state) {
            throw InputError.invalidFields
        }
        if let item = existingItem {
            item.apply(draft)
            if item.audioFilename == nil { item.audioFilename = capture?.audioFilename }
            item.isReady = false
        } else if let capture {
            context.insert(SavedItem(id: id, draft: draft, createdAt: capture.createdAt, audioFilename: capture.audioFilename))
        }
        capture?.state = .committing
        capture?.message = nil
        try persist()
    }

    func finish(id: UUID) throws {
        guard let item = try item(id) else { throw InputError.invalidFields }
        if let capture = try capture(id) {
            if item.audioFilename == nil { item.audioFilename = capture.audioFilename }
            capture.state = .saved
            capture.message = nil
        }
        item.isReady = true
        try persist()
    }

    @discardableResult func save(id: UUID, draft: ItemDraft, showSuccess: Bool = true,
                                 drainsQueue: Bool = true) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        defer {
            isSaving = false
            Task {
                await processQueue()
                // A save issued by the queue must not schedule another drain, or a
                // failing action would retry itself in a loop.
                if drainsQueue { await drainAlertActions() }
            }
        }
        let existing = try? item(id)
        // Differential edits apply only to a committed row. A prepared row that never finished
        // its first save must be treated as new so the retry actually arms the alert.
        let previousDraft = existing?.isReady == true ? existing?.draft : nil
        let previousReady = existing?.isReady
        let previousCapture = try? capture(id)
        let previousCaptureState = previousCapture?.state
        let previousCaptureMessage = previousCapture?.message
        let isCompleted = existing?.completedAt != nil
        do {
            try await SavePipeline.save(id: id, draft: draft, projects: projectNames(), now: Date(),
                repository: self, scheduler: notifications, previous: previousDraft, isCompleted: isCompleted)
            if draft.kind != .reminder { alertStates[id] = .notApplicable }
            else if isCompleted { alertStates[id] = .completed }
            else { alertStates[id] = .scheduled }
            updateAlertIssue(states: alertStates)
            if showSuccess {
                successID = id
                Haptics.playSuccess()
                let announcement = draft.kind == .reminder ? (draft.alertType == .alarm ? "تم ضبط المنبّه" : "تم حفظ التذكير") : "تم الحفظ"
                VoiceOverAnnouncement.broadcast(announcement)
            }
            return true
        } catch {
            // An existing item must never be left hidden or on the new draft after a failure.
            // New items keep their prepared row so the person can retry the first save.
            if let existing, let previousDraft {
                existing.apply(previousDraft)
                existing.isReady = previousReady ?? false
                if previousCapture != nil, let capture = try? capture(id) {
                    capture.state = previousCaptureState ?? .saved
                    capture.message = previousCaptureMessage
                }
                try? persist()
                if existing.kind != .reminder {
                    alertStates[id] = .notApplicable
                } else if existing.completedAt != nil {
                    alertStates[id] = .completed
                } else if let due = previousDraft.due, due > Date() {
                    do {
                        try await notifications.schedule(id: id, title: previousDraft.title,
                                                         due: due, alertType: previousDraft.alertType)
                        alertStates[id] = .scheduled
                    } catch {
                        alertStates[id] = .needsRepair(.system)
                    }
                } else {
                    alertStates[id] = alertState(for: error)
                }
            } else if draft.kind == .reminder {
                alertStates[id] = alertState(for: error)
            }
            do {
                if let capture = try capture(id) { capture.message = error.localizedDescription }
                try persist()
            } catch {
                errorMessage = error.localizedDescription
                Haptics.playWarning()
                return false
            }
            errorMessage = error.localizedDescription
            errorOffersSettings = (error as? NotificationError)?.offersSettings == true
            Haptics.playWarning()
            return false
        }
    }

    /// Batch review must not trust the original proposal: the person may have
    /// fixed the project, date, or type in the editor since then.
    func reviewReadiness(_ id: UUID, now: Date = Date()) -> ReviewReadiness {
        guard let capture = try? capture(id) else { return .blocked("العنصر غير موجود.") }
        switch capture.state {
        case .saved: return .saved
        case .review, .committing: break
        default: return .blocked("العنصر بانتظار المعالجة. أعد المحاولة بعد اكتمالها.")
        }
        if let readError = capture.reviewReadError { return .blocked(readError) }
        guard let draft = reviewDraft(id) else {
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
        do { projects = try projectNames() } catch { return .blocked("تعذّرت قراءة المشاريع.") }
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

    func complete(id: UUID) {
        guard let item = try? item(id) else { return }
        complete(item)
    }

    @discardableResult
    func snooze(id: UUID, to newDue: Date = QuickSnooze.plusOneHour()) async -> Bool {
        guard let item = try? item(id), item.kind == .reminder, item.isReady, item.completedAt == nil else {
            return false
        }
        if isSaving || isRestoring {
            // Never drop the request: keep the exact target and apply it when the app is free.
            alertActions.enqueue(.snooze(id, due: newDue))
            reportActionIssue("سيُنفّذ التأجيل بعد انتهاء العملية الحالية.")
            return true
        }
        var draft = item.draft
        draft.due = newDue
        return await save(id: id, draft: draft, showSuccess: false)
    }

    func complete(_ item: SavedItem) {
        guard !isSaving, !isRestoring, item.kind == .reminder, item.isReady, item.completedAt == nil else { return }
        _ = applyCompletion(item)
    }

    @discardableResult
    private func applyCompletion(_ item: SavedItem) -> Bool {
        do {
            item.completedAt = Date(); try persist()
            notifications.cancel(id: item.id)
            alertStates[item.id] = .completed
            Haptics.playSuccess()
            VoiceOverAnnouncement.broadcast("تم إكمال التذكير")
            return true
        } catch {
            errorMessage = error.localizedDescription
            Haptics.playWarning()
            return false
        }
    }

    // Callers must present a confirmation dialog, including Undo.
    @discardableResult func deleteCapture(id: UUID) -> Bool {
        guard !isBusy else { return false }
        do {
            let capture = try capture(id)
            let item = try item(id)
            guard capture != nil || item != nil else { return false }

            capture?.state = .deleting
            item?.isReady = false
            try persist()

            try finishDeletion(id: id, capture: capture, item: item)
            if successID == id { successID = nil }
            VoiceOverAnnouncement.broadcast("تم الحذف")
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    private func finishDeletion(_ capture: Capture) throws {
        try finishDeletion(id: capture.id, capture: capture, item: try item(capture.id))
    }

    private func finishDeletion(id: UUID, capture: Capture?, item: SavedItem?) throws {
        // Persist the user's confirmed intent first, so a crash cannot resurrect a deleted reminder.
        notifications.cancel(id: id)
        alertStates[id] = nil
        if playback.isActive(id: id) {
            playback.stop()
        }

        let filenamesToClean = Set([capture?.audioFilename, item?.audioFilename].compactMap { $0 })
        let allCaptures = try captures()
        let allItems = try items()

        for filename in filenamesToClean {
            let hasOtherCapture = allCaptures.contains { $0.id != id && $0.audioFilename == filename }
            let hasOtherItem = allItems.contains { $0.id != id && $0.audioFilename == filename }

            if !hasOtherCapture && !hasOtherItem {
                try AudioFiles.remove(filename)
            }
        }

        if let item {
            try AudioFiles.remove(contentSession(item)?.audioFilename)
            context.delete(item)
        }
        if let capture {
            context.delete(capture)
        }
        try persist()
    }

    func addProject(_ rawName: String) throws {
        let name = rawName.trimmed
        guard !name.isEmpty, name.count <= 100 else { throw InputError.invalidFields }
        guard try !projectNames().contains(name) else { return }
        context.insert(Project(name: name)); try persist()
    }

    enum ProjectRenameError: LocalizedError, Equatable {
        case duplicate
        var errorDescription: String? { "يوجد مشروع آخر بهذا الاسم بالفعل." }
    }

    func renameProject(_ project: Project, to rawName: String) throws {
        guard !isBusy else { return }
        let newName = rawName.trimmed
        guard !newName.isEmpty, newName.count <= 100 else { throw InputError.invalidFields }
        let oldName = project.name
        guard newName != oldName else { return }
        guard try !projectNames().contains(newName) else { throw ProjectRenameError.duplicate }

        for item in try items() where item.project == oldName {
            item.project = newName
        }

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        for capture in try captures() where capture.state != .saved {
            guard let data = capture.reviewDraftData,
                  var draft = try? decoder.decode(ItemDraft.self, from: data),
                  draft.project == oldName else { continue }
            draft.project = newName
            capture.reviewDraftData = try encoder.encode(draft)
        }

        project.name = newName
        try persist()
    }

    func deleteProject(_ project: Project) {
        guard !isBusy else { return }
        do {
            for item in try items() where item.project == project.name { item.project = nil }
            context.delete(project); try persist()
        } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult func deleteAllPendingCaptures() -> Int {
        guard !isBusy, !recorder.isRecording else { return 0 }
        let pending = (try? captures())?.filter { $0.state != .saved } ?? []
        var deleted = 0
        for capture in pending {
            if deleteCapture(id: capture.id) {
                deleted += 1
            }
        }
        return deleted
    }

    func exportBackup(format: BackupExporter.ExportFormat) throws -> URL {
        let readyItems = try items().filter(\.isReady)
        let projects = try projectNames()
        let exportItems = readyItems.map { item in
            ExportItem(
                id: item.id,
                createdAt: item.createdAt,
                kind: item.kind,
                title: item.title,
                transcript: item.transcript,
                notes: item.notes,
                project: item.project,
                due: item.due,
                completedAt: item.completedAt,
                alertType: item.alertType
            )
        }
        let snapshot = BackupSnapshot(exportedAt: Date(), projects: projects, items: exportItems)
        let data: Data
        switch format {
        case .json:
            data = try BackupExporter.encodeJSON(snapshot)
        case .markdown:
            data = Data(BackupExporter.renderMarkdown(snapshot).utf8)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(BackupExporter.suggestedFilename(for: format))
        try data.write(to: url, options: .atomic)
        return url
    }
}


extension AppStore {
    private func analyze(input: CaptureInput, persona: AssistantPersona) async throws -> AnalysisResult {
        if let analysisProvider { return try await analysisProvider(input, projectNames(), persona) }
        return try await assistantClient().analyze(input: input, projects: projectNames(), persona: persona)
    }

    private func assistantClient() -> GeminiClient {
        GeminiClient(apiKeys: Config.geminiAPIKeys, model: Config.geminiModel, attemptTimeout: Config.geminiAttemptTimeout)
    }

    private func applyAnalysis(_ analysis: AnalysisResult, capture: Capture, automatic: Bool) async throws {
        let analysis = automatic ? ReminderTimePolicy.apply(analysis, source: analysis.transcript,
            capturedAt: capture.createdAt, timeZoneID: capture.timeZoneID) : analysis
        let group = analysis.items.count > 1 ? (capture.groupID ?? UUID()) : capture.groupID
        var targets: [Capture] = []
        // Materialize every child before any await; retries reuse these durable capture IDs.
        for (index, proposal) in analysis.items.enumerated() {
            let target: Capture
            if index == 0 { target = capture }
            else {
                target = Capture(text: analysis.transcript, audioFilename: capture.audioFilename, state: .review)
                target.createdAt = capture.createdAt; target.timeZoneID = capture.timeZoneID
                context.insert(target)
            }
            let normalized = Proposal(transcript: analysis.transcript, type: proposal.type, title: proposal.title,
                notes: proposal.notes, project: proposal.project, due: proposal.due,
                confidence: proposal.confidence, question: proposal.question)
            let assessment = try ProposalValidator.assess(normalized, projects: projectNames(), now: Date())
            target.groupID = group; target.text = analysis.transcript
            target.proposalData = try JSONEncoder().encode(normalized)
            target.reviewDraftData = try JSONEncoder().encode(assessment.draft)
            target.state = .review; target.retryAt = nil
            target.message = assessment.questions.joined(separator: "\n")
            targets.append(target)
        }
        try persist()
        if automatic, targets.count == 1, let proposal = analysis.items.first,
           try ProposalValidator.assess(proposal, projects: projectNames(), now: Date()).canSaveAutomatically,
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
            let text = "استكمل المراجعة ولا تنشئ ملاحظة من الإجابة. التفريغ الأصلي ثابت. المسودة الحالية وتعديلات المستخدم مرجع؛ غيّر فقط ما توضحه الإجابة. وقت التسجيل للأوقات النسبية في الأصل، وansweredAt للأوقات النسبية في كل إجابة. إذا كانت هذه مجموعة فلا تفصل هذا العنصر مرة أخرى. السياق JSON:\n" + history
            let input = CaptureInput(text: text, audio: nil, capturedAt: capture.createdAt, timeZoneID: capture.timeZoneID)
            let result: AnalysisResult
            if let analysisProvider { result = try await analysisProvider(input, projectNames(), persona) }
            else { result = try await assistantClient().clarify(input: input, projects: projectNames(), persona: persona) }
            guard result.items.count == 1, let proposal = result.items.first else { throw InputError.invalidFields }
            let reviewed = ReminderTimePolicy.apply(AnalysisResult(transcript: draft.transcript, items: [proposal]),
                source: turns.last!.answer, capturedAt: turns.last!.answeredAt, timeZoneID: capture.timeZoneID)
            let normalized = reviewed
            try await applyAnalysis(normalized, capture: capture, automatic: false)
            return reviewDraft(id)
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func audioURL(id: UUID) throws -> URL {
        guard let filename = try item(id)?.audioFilename ?? capture(id)?.audioFilename else { throw CocoaError(.fileNoSuchFile) }
        return try AudioFiles.url(for: filename)
    }
    func hasAudio(id: UUID) -> Bool {
        guard let url = try? audioURL(id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func toggleChecklist(_ item: SavedItem, line: Int) {
        guard !isBusy else { return }
        var lines = (item.notes ?? item.displayNotes ?? "").components(separatedBy: .newlines)
        guard lines.indices.contains(line) else { return }
        let indentation = String(lines[line].prefix(while: { $0.isWhitespace }))
        let value = lines[line].trimmed
        switch MarkdownBlock.parse(value) {
        case .check(let text, let checked): lines[line] = indentation + (checked ? "- [ ] " : "- [x] ") + text
        default: return
        }
        item.notes = lines.joined(separator: "\n")
        do { try persist(); Haptics.playSelection() } catch { errorMessage = error.localizedDescription }
    }

    func contentSession(_ item: SavedItem) -> ContentSession? {
        item.editData.flatMap { try? JSONDecoder().decode(ContentSession.self, from: $0) }
    }

    func startContentEdit(_ item: SavedItem, voice: Bool) async {
        guard !isBusy, !recorder.isRecording else { return }
        if item.editData != nil && contentSession(item) == nil {
            errorMessage = "تعذّرت قراءة مسودة التعديل. ما زالت محفوظة."
            return
        }
        if !voice && contentSession(item) != nil { return }
        do {
            var session = contentSession(item) ?? ContentSession(baseline: item.draft, command: "حسّن الصياغة ورتّب المحتوى مع الحفاظ على العنوان وكل التفاصيل وحالات الإنجاز.")
            if voice {
                isStartingRecording = true
                defer { isStartingRecording = false }
                guard await recorder.permission() else { throw CocoaError(.userCancelled) }
                if let candidate = session.candidate {
                    session.history.append(String(decoding: try JSONEncoder().encode(candidate), as: UTF8.self))
                }
                session.requestedAt = Date()
                session.command = "نفذ الأمر الصوتي على المسودة الحالية مع حفظ البنود غير المطلوبة."
                session.candidate = nil
                session.error = nil
                let filename = AudioFiles.filename(for: UUID())
                let previousFilename = session.audioFilename
                session.audioFilename = filename
                item.editData = try JSONEncoder().encode(session); try persist()
                try AudioFiles.remove(previousFilename)
                playback.stop()
                editRecordingID = item.id; editAudioFilename = filename
                do { try recorder.start(url: AudioFiles.url(for: filename)) }
                catch { editRecordingID = nil; editAudioFilename = nil; throw error }
            } else {
                item.editData = try JSONEncoder().encode(session); try persist()
                await processContentEdit(item)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func processContentEdit(_ item: SavedItem) async {
        guard isForeground, !isBusy, !recorder.isRecording, var session = contentSession(item) else { return }
        isAssisting = true
        defer { isAssisting = false; Task { await processQueue() } }
        do {
            let audio = try session.audioFilename.map { filename in
                let url = try AudioFiles.url(for: filename)
                try AudioFiles.validateRecording(at: url)
                return try Data(contentsOf: url)
            }
            var snapshot = session.baseline
            if let previous = session.history.last,
               let edit = try? JSONDecoder().decode(ContentEdit.self, from: Data(previous.utf8)) {
                snapshot.title = edit.title; snapshot.notes = edit.notes
            }
            let mimeType = session.audioFilename?.hasSuffix(".m4a") == true ? "audio/m4a" : "audio/wav"
            let input = CaptureInput(text: session.command, audio: audio, audioMimeType: mimeType, capturedAt: session.requestedAt, timeZoneID: TimeZone.current.identifier)
            if let contentEditProvider { session.candidate = try await contentEditProvider(input, snapshot) }
            else { session.candidate = try await assistantClient().edit(input: input, snapshot: snapshot) }
            if let candidate = session.candidate {
                session.candidate = try candidate.preservingChecks(from: snapshot.notes ?? snapshot.transcript,
                    cleanup: session.audioFilename == nil && session.history.isEmpty)
            }
            session.error = nil
        } catch { session.candidate = nil; session.error = error.localizedDescription; errorMessage = error.localizedDescription }
        item.editData = try? JSONEncoder().encode(session)
        do { try persist() } catch { errorMessage = error.localizedDescription }
    }

    func rejectContentEdit(_ item: SavedItem) {
        guard !isBusy, !recorder.isRecording else { return }
        let filename = contentSession(item)?.audioFilename
        item.editData = nil
        do { try persist(); try AudioFiles.remove(filename) } catch { errorMessage = error.localizedDescription }
    }

    func acceptContentEdit(_ item: SavedItem) async -> Bool {
        guard !isBusy, !recorder.isRecording, let session = contentSession(item), var edit = session.candidate else { return false }
        if item.draft != session.baseline {
            guard item.draft.hasOnlyChecklistModifications(from: session.baseline) else {
                errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
                return false
            }
            let sourceNotes = item.notes ?? item.displayNotes ?? item.transcript
            do {
                edit = try edit.preservingChecks(from: sourceNotes, cleanup: false)
            } catch {
                errorMessage = "تغيّر العنصر منذ بدء التعديل. ارفض الاقتراح وابدأ من النسخة الحالية."
                return false
            }
        }
        isAssisting = true
        defer { isAssisting = false }
        let previousTitle = item.title
        let previousNotes = item.notes
        let titleChanged = edit.title != previousTitle
        do {
            if titleChanged, item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
                try await notifications.schedule(id: item.id, title: edit.title, due: due, alertType: item.alertType)
            }
            item.title = edit.title; item.notes = edit.notes; item.editData = nil
            do { try persist() }
            catch {
                item.title = previousTitle; item.notes = previousNotes
                if item.kind == .reminder, item.completedAt == nil, let due = item.due, due > Date() {
                    do {
                        try await notifications.schedule(id: item.id, title: previousTitle,
                                                         due: due, alertType: item.alertType)
                        alertStates[item.id] = .scheduled
                    } catch {
                        alertStates[item.id] = .needsRepair(.system)
                        reportActionIssue("تعذّر تحديث تنبيه التعديل. الموعد محفوظ ويحتاج إصلاحًا.")
                    }
                    updateAlertIssue(states: alertStates)
                }
                _ = try? persist()
                throw error
            }
            if titleChanged, item.kind == .reminder, item.completedAt == nil {
                alertStates[item.id] = .scheduled
                updateAlertIssue(states: alertStates)
            }
            try AudioFiles.remove(session.audioFilename)
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}
