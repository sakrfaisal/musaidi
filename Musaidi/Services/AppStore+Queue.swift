import Foundation
import MusaidiCore

// MARK: - Capture Queue and Recording

extension AppStore {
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

    func finishRecording(_ reason: RecordingEnd) {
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

    func armRetry() {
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

}
