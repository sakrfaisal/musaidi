// Compile alongside Sources/MusaidiCore/*.swift. Reads the local key at runtime; never prints it.
import Foundation

@main struct GeminiProbe {
    static func setting(_ name: String, in text: String) throws -> String {
        let pattern = "static let " + name + #"\s*=\s*"([^"\n]*)""#
        let regex = try NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { throw InputError.invalidFields }
        return String(text[range])
    }

    static func requestProposal(client: GeminiClient, input: CaptureInput, projects: [String]) async throws -> Proposal {
        try await client.propose(input: input, projects: projects) { attempt, total in
            print("Probe attempt \(attempt)/\(total)")
        }
    }

    static func main() async {
        do {
            let config = try String(contentsOfFile: "Musaidi/App/Config.swift", encoding: .utf8)
            let keys = [try setting("geminiAPIKey", in: config), (try? setting("geminiBackupAPIKey", in: config)) ?? ""]
            let override = CommandLine.arguments.first(where: { $0.hasPrefix("--model=") }).map { String($0.dropFirst(8)) }
            let model = try override ?? setting("geminiModel", in: config)
            let client = GeminiClient(apiKeys: keys, model: model)
            print("Probe model: \(model)")
            let now = Date()
            let projects = ["لمسة"]
            if CommandLine.arguments.contains("--clock-only") {
                let capturedAt = ProposalValidator.parseDate("2026-11-02T10:14:00+03:00")!
                let source = "ذكرني أروح أجيب الجهال من المدرسة الساعة 10:30 دقيقة."
                let result = try await client.analyze(input: CaptureInput(text: source, audio: nil, capturedAt: capturedAt, timeZoneID: "Asia/Riyadh"), projects: [])
                let resolved = ReminderTimePolicy.apply(result, source: source, capturedAt: capturedAt, timeZoneID: "Asia/Riyadh")
                guard resolved.items.count == 1, resolved.items[0].due == "2026-11-02T10:30:00+03:00" else { throw InputError.invalidDate }
                print("PASS school reminder: November 2 at 10:30 Riyadh; no implicit tomorrow")
                return
            }
            if CommandLine.arguments.contains("--clarify-only") {
                let draft = ItemDraft(transcript: "ذكرني أراجع التقرير", kind: .reminder, title: "مراجعة التقرير النهائي", project: nil, due: nil, notes: "مراجعة التقرير مع التفاصيل")
                let turns = [ReviewTurn(question: "متى أذكّرك؟", answer: "غدًا الساعة التاسعة صباحًا", answeredAt: now, draft: draft)]
                let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
                let history = String(decoding: try encoder.encode(turns), as: UTF8.self)
                let result = try await client.clarify(input: CaptureInput(text: history, audio: nil, capturedAt: now.addingTimeInterval(-86400), timeZoneID: "Asia/Riyadh"), projects: [])
                guard result.items.count == 1, let item = result.items.first, item.type == .reminder,
                      let due = ProposalValidator.parseDate(item.due ?? ""), item.question == nil else { throw InputError.invalidFields }
                var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
                guard calendar.isDate(due, inSameDayAs: tomorrow), calendar.component(.hour, from: due) == 9 else { throw InputError.invalidDate }
                print("PASS clarification: reply resolves original reminder using reply date, not original recording date")
                return
            }
            if CommandLine.arguments.contains("--structured-only") {
                let source = "ذكّرني غدًا الساعة الخامسة مساءً أجهز الجواز وأحجز الفندق وأحجز سيارة."
                let result = try await client.analyze(input: CaptureInput(text: source, audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh"), projects: [])
                guard result.items.count == 1, let item = result.items.first,
                      item.type == .reminder, let notes = item.notes,
                      notes.components(separatedBy: "- [ ]").count >= 4,
                      ProposalValidator.parseDate(item.due ?? "") != nil else { throw InputError.invalidFields }
                print("PASS shared-date task list: one reminder, three checkboxes, due date")
                let split = try await client.analyze(input: CaptureInput(text: "ذكّرني أراجع التقرير غدًا الساعة التاسعة صباحًا وأتصل بالمكتب بعد غد الساعة الخامسة مساءً.", audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh"), projects: [])
                guard split.items.count == 2, split.items[0].due != split.items[1].due else { throw InputError.invalidFields }
                print("PASS differing dates: two separate reminders")
                let snapshot = ItemDraft(transcript: "الأصل", kind: .note, title: "رحلة", project: nil, due: nil, notes: "- [x] تجهيز الجواز\n- [ ] حجز الفندق")
                let edit = try await client.edit(input: CaptureInput(text: "أضف حجز سيارة إلى القائمة ولا تغير العنوان.", audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh"), snapshot: snapshot)
                let reconciled = try edit.preservingChecks(from: snapshot.notes!, cleanup: false)
                guard reconciled.title == snapshot.title, reconciled.notes.contains("- [x]"), reconciled.notes.contains("سيارة") else { throw InputError.invalidFields }
                print("PASS content edit: added task, kept title and completed task")
                return
            }
            if CommandLine.arguments.contains("--reminder-only") {
                let input = CaptureInput(text: "ذكرني أراجع بيلد مشروع لمسة غدًا الساعة الخامسة مساءً.",
                                         audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh")
                let reminder = try await requestProposal(client: client, input: input, projects: projects)
                let assessment = try ProposalValidator.assess(reminder, projects: projects, now: Date())
                guard reminder.type == .reminder, reminder.project == "لمسة", assessment.canSaveAutomatically,
                      let due = assessment.draft.due else { throw InputError.invalidDate }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
                let time = calendar.dateComponents([.hour, .minute], from: due)
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
                guard time.hour == 17, time.minute == 0, calendar.isDate(due, inSameDayAs: tomorrow) else {
                    throw InputError.invalidDate
                }
                print("PASS live reminder: existing project, tomorrow 17:00 Riyadh, automatic-save validation")
                return
            }
            if !CommandLine.arguments.contains("--audio-only") {
            let single = CaptureInput(text: "عندي فكرة لمشروع لمسة: نضيف زر تسجيل كبير في الصفحة الرئيسية.",
                                      audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh")
            let proposal = try await requestProposal(client: client, input: single, projects: projects)
            let assessment = try ProposalValidator.assess(proposal, projects: projects, now: Date())
            guard proposal.type == .idea, assessment.draft.project == "لمسة", assessment.canSaveAutomatically else {
                print("FAIL single idea: kind=\(proposal.type.rawValue), automatic=\(assessment.canSaveAutomatically)")
                exit(1)
            }
            print("PASS live text: one idea, existing project, validated automatic-save decision")

            if !CommandLine.arguments.contains("--single-only") {
            let multiple = CaptureInput(text: "ذكّرني أراجع بيلد لمسة غدًا الساعة الخامسة مساءً، وذكّرني أتصل بأحمد غدًا الساعة السادسة مساءً.",
                                        audio: nil, capturedAt: now, timeZoneID: "Asia/Riyadh")
            do {
                _ = try await client.propose(input: multiple, projects: projects)
                print("FAIL multiple items: Gemini did not mark independent reminders")
                exit(1)
            } catch InputError.multipleItems {
                print("PASS live multiple items: response rejected before any persistence")
            }
            }
            }

            if let filename = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("--") }) {
                let audio = try Data(contentsOf: URL(fileURLWithPath: filename))
                let input = CaptureInput(text: nil, audio: audio, capturedAt: Date(), timeZoneID: "Asia/Riyadh")
                let spoken = try await requestProposal(client: client, input: input, projects: projects)
                if CommandLine.arguments.contains("--reminder-audio") {
                    let assessment = try ProposalValidator.assess(spoken, projects: projects, now: Date())
                    guard spoken.type == .reminder, assessment.canSaveAutomatically,
                          let due = assessment.draft.due else { throw InputError.invalidDate }
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
                    let time = calendar.dateComponents([.hour, .minute], from: due)
                    let tomorrow = calendar.date(byAdding: .day, value: 1, to: input.capturedAt)!
                    guard spoken.project == "لمسة", time.hour == 17, time.minute == 0,
                          calendar.isDate(due, inSameDayAs: tomorrow) else { throw InputError.invalidDate }
                    print("PASS live WAV reminder: existing project, tomorrow 17:00 Riyadh, automatic-save validation")
                } else {
                    guard spoken.type == .idea, spoken.project == "لمسة", !spoken.transcript.trimmed.isEmpty else {
                        print("FAIL live audio: unexpected classification or project")
                        exit(1)
                    }
                    print("PASS live WAV audio: transcript, idea, existing project")
                }
            }
            print("No SwiftData records or notifications were created by this probe.")
        } catch {
            if let error = error as? URLError { print("Probe failed: network error \(error.code.rawValue)") }
            else if let error = error as? GeminiError {
                if case .http(let status) = error { print("Probe HTTP status: \(status)") }
                print("Probe failed: \(error.localizedDescription)")
            }
            else { print("Probe failed: \(error.localizedDescription)") }
            exit(1)
        }
    }
}
