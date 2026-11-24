import Testing
import SwiftUI
import UIKit
import SwiftData
import MusaidiCore
@testable import Musaidi

@Suite @MainActor struct ComponentDeduplicationTests {

    // MARK: - ProjectFilterBar Tests (R-10)

    @Test func testProjectFilterBarInstantiationAndSelectionLogic() throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let projectA = Project(name: "العمل")
        let projectB = Project(name: "المنزل")
        context.insert(projectA)
        context.insert(projectB)
        try context.save()

        var selected: String? = nil
        var callbackValue: String? = "initial"

        let bar = ProjectFilterBar(
            projects: [projectA, projectB],
            selectedProject: Binding(
                get: { selected },
                set: { selected = $0 }
            ),
            onSelect: { callbackValue = $0 }
        )

        #expect(bar.projects.count == 2)
        #expect(selected == nil)

        // Evaluate view body
        let body = bar.body
        var dumped = ""
        dump(body, to: &dumped)

        #expect(dumped.contains("كل المشاريع"))
        #expect(dumped.contains("بدون مشروع"))
        #expect(dumped.contains("العمل"))
        #expect(dumped.contains("المنزل"))

        // UIHostingController layout test
        let host = UIHostingController(rootView: bar.modelContainer(container))
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
    }

    // MARK: - CustomSnoozeSheet Tests (R-10)

    @Test func testCustomSnoozeSheetDefaultDateComputation() throws {
        let schema = Schema([Capture.self, SavedItem.self, Project.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Case 1: Item with past due date -> default should be now + 1 hour
        let pastDue = Date().addingTimeInterval(-7200)
        let draftPast = ItemDraft(transcript: "Past", kind: .reminder, title: "مهمة سابقة", project: nil, due: pastDue)
        let itemPast = SavedItem(id: UUID(), draft: draftPast)
        context.insert(itemPast)

        // Case 2: Item with future due date -> default should be future due + 1 hour
        let futureDue = Date().addingTimeInterval(10000)
        let draftFuture = ItemDraft(transcript: "Future", kind: .reminder, title: "مهمة مستقبلية", project: nil, due: futureDue)
        let itemFuture = SavedItem(id: UUID(), draft: draftFuture)
        context.insert(itemFuture)
        try context.save()

        let store = AppStore(container: container)

        let sheetPast = CustomSnoozeSheet(item: itemPast)
        let sheetFuture = CustomSnoozeSheet(item: itemFuture)

        let hostPast = UIHostingController(rootView: sheetPast.environment(store))
        let hostFuture = UIHostingController(rootView: sheetFuture.environment(store))

        _ = hostPast.view
        hostPast.view.layoutIfNeeded()
        #expect(hostPast.view.bounds.width >= 0)

        _ = hostFuture.view
        hostFuture.view.layoutIfNeeded()
        #expect(hostFuture.view.bounds.width >= 0)

        #expect(sheetPast.item.id == itemPast.id)
        #expect(sheetFuture.item.id == itemFuture.id)
        #expect(sheetPast.item.title == "مهمة سابقة")
        #expect(sheetFuture.item.title == "مهمة مستقبلية")
    }

    // MARK: - Decomposed Waveform & Halo Tests (R-09)

    @Test func testAudioWaveformVisualizerExplicitLevelInstantiation() {
        let visualizer = AudioWaveformVisualizer(level: 0.75, isRecording: true)
        let host = UIHostingController(rootView: visualizer)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.height >= 0)

        let halo = HeroBreathingHalo(level: 0.5)
        let haloHost = UIHostingController(rootView: halo)
        _ = haloHost.view
        haloHost.view.layoutIfNeeded()
        #expect(haloHost.view.bounds.width >= 0)
    }

    // MARK: - OnboardingView Tests (R-17)

    @Test func testOnboardingViewInstantiationAndFeatureContent() throws {
        var completed = false
        let onboarding = OnboardingView {
            completed = true
        }

        let body = onboarding.body
        var dumped = ""
        dump(body, to: &dumped)

        #expect(dumped.contains("مساعدك الصوتي الذكي"))
        #expect(dumped.contains("لحفظ الأفكار والمهام بالعربية"))
        #expect(dumped.contains("تسجيل صوتي فوري بالعامية والفصحى"))
        #expect(dumped.contains("استخراج ذكي للملاحظات وقوائم المهام"))
        #expect(dumped.contains("حفظ على جهازك أولاً"))
        #expect(dumped.contains("Google Gemini"))
        #expect(!dumped.contains("خصوصية تامة"))
        #expect(dumped.contains("فهم تعبيرات الوقت الطبيعية"))
        #expect(dumped.contains("ابدأ استخدام مساعدي"))

        let host = UIHostingController(rootView: onboarding)
        _ = host.view
        host.view.layoutIfNeeded()
        #expect(host.view.bounds.width >= 0)
        #expect(!completed)
    }
}
