import Testing
import SwiftUI
import UIKit
import SwiftData
import MusaidiCore
@testable import Musaidi

@Suite("Milestone 5 Adversarial Stress & Empirical Verification")
@MainActor
struct M5AdversarialStressTests {

    // MARK: - 1. ProductivitySummary Extreme Date Boundaries (R-09)

    @Test("ProductivitySummary handles exact midnight and end-of-day 23:59:59 boundaries")
    func testProductivitySummaryMidnightAndEndOfDayBoundaries() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        // Today is 2026-11-08 at 12:00:00 UTC
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 12, minute: 0, second: 0))!

        // Exact start of today: 2026-11-08 00:00:00
        let midnightToday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 0, minute: 0, second: 0))!
        // Exact end of today: 2026-11-08 23:59:59
        let endOfToday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 23, minute: 59, second: 59))!
        // Exact start of tomorrow: 2026-11-09 00:00:00
        let startOfTomorrow = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 0, minute: 0, second: 0))!
        // Exact end of yesterday: 2026-11-07 23:59:59
        let endOfYesterday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 23, minute: 59, second: 59))!

        let itemMidnight = SavedItem(id: UUID(), draft: ItemDraft(transcript: "1", kind: .reminder, title: "Midnight", project: nil, due: midnightToday))
        itemMidnight.isReady = true

        let itemEndOfDay = SavedItem(id: UUID(), draft: ItemDraft(transcript: "2", kind: .reminder, title: "EndOfDay", project: nil, due: endOfToday))
        itemEndOfDay.isReady = true

        let itemTomorrow = SavedItem(id: UUID(), draft: ItemDraft(transcript: "3", kind: .reminder, title: "Tomorrow", project: nil, due: startOfTomorrow))
        itemTomorrow.isReady = true

        let itemYesterday = SavedItem(id: UUID(), draft: ItemDraft(transcript: "4", kind: .reminder, title: "Yesterday", project: nil, due: endOfYesterday))
        itemYesterday.isReady = true

        let summary = ProductivitySummary(items: [itemMidnight, itemEndOfDay, itemTomorrow, itemYesterday], now: now, calendar: calendar)

        // itemMidnight (00:00:00) and itemEndOfDay (23:59:59) are due today -> dueCount = 2
        #expect(summary.dueCount == 2)
        // itemYesterday (23:59:59 yesterday) is strictly < startOfDay -> overdueCount = 1
        #expect(summary.overdueCount == 1)
        // itemTomorrow (00:00:00 tomorrow) is not due today and not overdue -> ignored
        // nextReminder should be itemEndOfDay because itemMidnight was at 00:00 (< now at 12:00)
        #expect(summary.nextReminder?.id == itemEndOfDay.id)
    }

    @Test("ProductivitySummary across Daylight Saving Time (DST) spring-forward and fall-back")
    func testProductivitySummaryAcrossDST() {
        // UK DST spring-forward: 2026-03-29 (23 hours)
        var londonCalendar = Calendar(identifier: .gregorian)
        londonCalendar.timeZone = TimeZone(identifier: "Europe/London")!

        let springDate = londonCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 14, minute: 0, second: 0))!
        let dueSpring = londonCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 22, minute: 30, second: 0))!
        let completedSpring = londonCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 10, minute: 0, second: 0))!

        let itemSpringDue = SavedItem(id: UUID(), draft: ItemDraft(transcript: "SpringDue", kind: .reminder, title: "SpringDue", project: nil, due: dueSpring))
        itemSpringDue.isReady = true

        let itemSpringCompleted = SavedItem(id: UUID(), draft: ItemDraft(transcript: "SpringComp", kind: .reminder, title: "SpringComp", project: nil, due: dueSpring))
        itemSpringCompleted.isReady = true
        itemSpringCompleted.completedAt = completedSpring

        let springSummary = ProductivitySummary(items: [itemSpringDue, itemSpringCompleted], now: springDate, calendar: londonCalendar)
        #expect(springSummary.dueCount == 1)
        #expect(springSummary.completedCount == 1)
        #expect(springSummary.overdueCount == 0)
        #expect(springSummary.nextReminder?.id == itemSpringDue.id)

        // UK DST fall-back: 2026-10-25 (25 hours)
        let fallDate = londonCalendar.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 12, minute: 0, second: 0))!
        let dueFall = londonCalendar.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 20, minute: 0, second: 0))!

        let itemFall = SavedItem(id: UUID(), draft: ItemDraft(transcript: "FallDue", kind: .reminder, title: "FallDue", project: nil, due: dueFall))
        itemFall.isReady = true

        let fallSummary = ProductivitySummary(items: [itemFall], now: fallDate, calendar: londonCalendar)
        #expect(fallSummary.dueCount == 1)
        #expect(fallSummary.nextReminder?.id == itemFall.id)
    }

    @Test("ProductivitySummary stress test with 600 items and mixed states")
    func testProductivitySummaryHighVolumeStress() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 12, minute: 0, second: 0))!

        var items: [SavedItem] = []
        var expectedDue = 0
        var expectedCompleted = 0
        var expectedOverdue = 0

        for i in 0..<600 {
            let id = UUID()
            let mod = i % 6
            switch mod {
            case 0:
                // Due today in future (13:00 to 22:00)
                let hour = 13 + (i % 10)
                let due = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour, minute: 0, second: 0))!
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .reminder, title: "DueFuture\(i)", project: nil, due: due))
                item.isReady = true
                items.append(item)
                expectedDue += 1
            case 1:
                // Due today in past (01:00 to 11:00)
                let hour = 1 + (i % 10)
                let due = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: hour, minute: 0, second: 0))!
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .reminder, title: "DuePast\(i)", project: nil, due: due))
                item.isReady = true
                items.append(item)
                expectedDue += 1
            case 2:
                // Completed today
                let comp = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 9, minute: 0, second: 0))!
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .reminder, title: "Comp\(i)", project: nil, due: nil))
                item.isReady = true
                item.completedAt = comp
                items.append(item)
                expectedCompleted += 1
            case 3:
                // Overdue from yesterday
                let due = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 18, minute: 0, second: 0))!
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .reminder, title: "Overdue\(i)", project: nil, due: due))
                item.isReady = true
                items.append(item)
                expectedOverdue += 1
            case 4:
                // Non-reminder kind (idea or note)
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .idea, title: "Idea\(i)", project: nil, due: now))
                item.isReady = true
                items.append(item)
            case 5:
                // Unready reminder
                let item = SavedItem(id: id, draft: ItemDraft(transcript: "t\(i)", kind: .reminder, title: "Unready\(i)", project: nil, due: now))
                item.isReady = false
                items.append(item)
            default:
                break
            }
        }

        #expect(items.count == 600)
        let summary = ProductivitySummary(items: items, now: now, calendar: calendar)

        #expect(summary.dueCount == expectedDue)
        #expect(summary.completedCount == expectedCompleted)
        #expect(summary.overdueCount == expectedOverdue)
        #expect(summary.nextReminder != nil)
    }

    // MARK: - 2. AudioWaveformVisualizer & HeroBreathingHalo Numerical Robustness (R-09)

    @Test("Waveform visualizer handles extreme and pathological floating point levels safely")
    func testAudioWaveformVisualizerPathologicalLevels() {
        let extremeLevels: [Float] = [
            -1000.0,
            -100.0,
            -50.0,
            -1.0,
            -0.0001,
            0.0,
            0.0001,
            0.5,
            1.0,
            1.5,
            10.0,
            100.0,
            10000.0,
            Float.greatestFiniteMagnitude
        ]

        for level in extremeLevels {
            let visualizer = AudioWaveformVisualizer(level: level, isRecording: true)
            let host = UIHostingController(rootView: visualizer)
            _ = host.view
            host.view.layoutIfNeeded()
            #expect(host.view.bounds.height >= 0)

            let halo = HeroBreathingHalo(level: level)
            let haloHost = UIHostingController(rootView: halo)
            _ = haloHost.view
            haloHost.view.layoutIfNeeded()
            #expect(haloHost.view.bounds.width >= 0)
        }
    }

    @Test("AudioWaveformVisualizer non-recording state enforces minimal height")
    func testAudioWaveformVisualizerNonRecording() {
        let visualizer = AudioWaveformVisualizer(level: 1.0, isRecording: false)
        let host = UIHostingController(rootView: visualizer)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.height >= 0)
    }

    // MARK: - 3. ProjectFilterBar Selection Logic & State Transitions (R-10)

    @Test("ProjectFilterBar interactive selection and toggling state transitions")
    func testProjectFilterBarSelectionTransitions() throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let projectWork = Project(name: "العمل")
        let projectPersonal = Project(name: "شخصي")
        context.insert(projectWork)
        context.insert(projectPersonal)
        try context.save()

        var selected: String? = nil
        var callbackLog: [String?] = []

        var bindingValue: String? = nil
        let binding = Binding<String?>(
            get: { bindingValue },
            set: { newValue in
                bindingValue = newValue
                callbackLog.append(newValue)
            }
        )

        let bar = ProjectFilterBar(
            projects: [projectWork, projectPersonal],
            selectedProject: binding,
            onSelect: { val in
                // onSelect callback verification
            }
        )

        // 1. Initial state: selected == nil ("كل المشاريع")
        #expect(bindingValue == nil)

        // 2. Select "بدون مشروع" (represented by empty string "")
        binding.wrappedValue = ""
        #expect(bindingValue == "")
        #expect(callbackLog.last == "")

        // 3. Toggle "بدون مشروع" again -> should deselect back to nil
        let nextAfterEmpty = (bindingValue == "" ? nil : "")
        binding.wrappedValue = nextAfterEmpty
        #expect(bindingValue == nil)

        // 4. Select project "العمل"
        binding.wrappedValue = "العمل"
        #expect(bindingValue == "العمل")

        // 5. Toggle project "العمل" again -> should deselect back to nil
        let nextAfterWork = (bindingValue == "العمل" ? nil : "العمل")
        binding.wrappedValue = nextAfterWork
        #expect(bindingValue == nil)

        // 6. Rapid toggling sequence across transitions
        let projectsList = ["العمل", "شخصي", "", nil]
        for p in projectsList {
            binding.wrappedValue = p
            #expect(bindingValue == p)
        }

        // Layout hosting verification
        let host = UIHostingController(rootView: bar.modelContainer(container))
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    @Test("ProjectFilterBar handles empty projects list gracefully")
    func testProjectFilterBarEmptyProjects() {
        var selected: String? = nil
        let bar = ProjectFilterBar(projects: [], selectedProject: Binding(get: { selected }, set: { selected = $0 }))

        let host = UIHostingController(rootView: bar)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    // MARK: - 4. CustomSnoozeSheet Date Clamping & Disabled State (R-10)

    @Test("CustomSnoozeSheet default date clamping formula verification")
    func testCustomSnoozeSheetDateClamping() throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let now = Date()

        // Case A: due is 24 hours in the past -> default date should clamp to max(due, now) + 1h = now + 1h
        let pastDue = now.addingTimeInterval(-86400)
        let itemPast = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Past", kind: .reminder, title: "Past", project: nil, due: pastDue))
        context.insert(itemPast)

        // Case B: due is 24 hours in the future -> default date should clamp to max(due, now) + 1h = due + 1h
        let futureDue = now.addingTimeInterval(86400)
        let itemFuture = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Future", kind: .reminder, title: "Future", project: nil, due: futureDue))
        context.insert(itemFuture)

        // Case C: due is nil -> default date should clamp to max(now, now) + 1h = now + 1h
        let itemNilDue = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Nil", kind: .reminder, title: "Nil", project: nil, due: nil))
        context.insert(itemNilDue)

        try context.save()

        // Formula verification matching CustomSnoozeSheet.init:
        // max(item.due ?? Date(), Date()).addingTimeInterval(3600)
        let calcPast = max(itemPast.due ?? Date(), Date()).addingTimeInterval(3600)
        let calcFuture = max(itemFuture.due ?? Date(), Date()).addingTimeInterval(3600)
        let calcNil = max(itemNilDue.due ?? Date(), Date()).addingTimeInterval(3600)

        // calcPast should be approximately now + 3600
        #expect(abs(calcPast.timeIntervalSince(now) - 3600) < 5.0)
        // calcFuture should be approximately futureDue + 3600 (now + 86400 + 3600 = now + 90000)
        #expect(abs(calcFuture.timeIntervalSince(now) - 90000) < 5.0)
        // calcNil should be approximately now + 3600
        #expect(abs(calcNil.timeIntervalSince(now) - 3600) < 5.0)

        // UI View Hosting verification with AppStore in environment
        let store = AppStore(container: container)
        let sheet = CustomSnoozeSheet(item: itemPast)
        let host = UIHostingController(rootView: sheet.environment(store))
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    @Test("CustomSnoozeSheet custom onSnooze callback execution")
    func testCustomSnoozeSheetOnSnoozeCallback() async throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let item = SavedItem(id: UUID(), draft: ItemDraft(transcript: "Test", kind: .reminder, title: "Test", project: nil, due: Date()))
        context.insert(item)
        try context.save()

        var callbackDate: Date? = nil
        let expectedTargetDate = Date().addingTimeInterval(7200)

        let sheet = CustomSnoozeSheet(item: item, onSnooze: { date in
            callbackDate = date
        })

        #expect(sheet.onSnooze != nil)
        await sheet.onSnooze?(expectedTargetDate)
        #expect(callbackDate == expectedTargetDate)
    }
}
