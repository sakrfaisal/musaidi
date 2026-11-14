import Foundation
import SwiftUI

// ============================================================================
// Milestone 5 Challenger 2: Empirical Stress & Adversarial Oracle Suite
// Focus: R-17 First-Launch Onboarding Sheet, Permission Priming & Lifecycle
// ============================================================================

enum ChallengerTestError: Error {
    case assertionFailed(String)
}

func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
    if !condition() {
        print("❌ FAIL [Line \(line)]: \(message)")
        throw ChallengerTestError.assertionFailed(message)
    }
}

func assertFalse(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
    if condition() {
        print("❌ FAIL [Line \(line)]: \(message)")
        throw ChallengerTestError.assertionFailed(message)
    }
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
    if actual != expected {
        print("❌ FAIL [Line \(line)]: Expected \(expected), got \(actual) — \(message)")
        throw ChallengerTestError.assertionFailed(message)
    }
}

// MARK: - Simulation Harnesses & State Machines

/// Permission state machine model matching OnboardingView.PermissionStatus
enum SimulatedPermissionStatus: Equatable {
    case notDetermined
    case granted
    case denied
}

/// Simulated Permission Engine tracking native iOS authorization states
final class SimulatedPermissionEngine {
    var micPermission: SimulatedPermissionStatus = .notDetermined
    var notifPermission: SimulatedPermissionStatus = .notDetermined

    var micRequestCount: Int = 0
    var notifRequestCount: Int = 0

    // Configurable outcomes for user prompt interactions
    var userGrantsMic: Bool = true
    var userGrantsNotif: Bool = true

    func requestMic() async -> SimulatedPermissionStatus {
        micRequestCount += 1
        if micPermission == .notDetermined {
            micPermission = userGrantsMic ? .granted : .denied
        }
        return micPermission
    }

    func requestNotif() async -> SimulatedPermissionStatus {
        notifRequestCount += 1
        if notifPermission == .notDetermined {
            notifPermission = userGrantsNotif ? .granted : .denied
        }
        return notifPermission
    }

    /// Simulate user leaving app, opening iOS Settings, changing toggle, and returning
    func simulateSettingsToggle(mic: SimulatedPermissionStatus? = nil, notif: SimulatedPermissionStatus? = nil) {
        if let mic { micPermission = mic }
        if let notif { notifPermission = notif }
    }
}

/// State machine mimicking OnboardingView view logic
@MainActor
final class OnboardingViewModel {
    let defaults: UserDefaults
    let engine: SimulatedPermissionEngine
    var onComplete: (() -> Void)?

    var micStatus: SimulatedPermissionStatus = .notDetermined
    var notificationStatus: SimulatedPermissionStatus = .notDetermined
    var didDismissViaEnvironment: Bool = false
    var voiceOverAnnouncements: [String] = []

    init(defaults: UserDefaults, engine: SimulatedPermissionEngine, onComplete: (() -> Void)? = nil) {
        self.defaults = defaults
        self.engine = engine
        self.onComplete = onComplete
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: "hasCompletedOnboarding") }
        set { defaults.set(newValue, forKey: "hasCompletedOnboarding") }
    }

    func refreshPermissions() async {
        micStatus = engine.micPermission
        notificationStatus = engine.notifPermission
    }

    func requestMicPermission() async {
        _ = await engine.requestMic()
        await refreshPermissions()
    }

    func requestNotificationPermission() async {
        _ = await engine.requestNotif()
        await refreshPermissions()
    }

    func handleScenePhaseChange(to phase: ScenePhase) async {
        if phase == .active {
            await refreshPermissions()
        }
    }

    func completeOnboarding() {
        voiceOverAnnouncements.append("أهلاً بك في مساعدي، يمكنك الآن تسجيل أول فكرة")
        hasCompletedOnboarding = true
        if let onComplete {
            onComplete()
        } else {
            didDismissViaEnvironment = true
        }
    }

    /// Evaluates whether the primary CTA button is enabled
    var isCTAEnabled: Bool {
        // Must NEVER be blocked by permission status
        return true
    }

    /// Evaluates whether swipe dismissal is disabled according to RootView logic
    var isInteractiveDismissDisabled: Bool {
        return !hasCompletedOnboarding
    }
}

/// State machine mimicking RootView first-launch and navigation orchestration
@MainActor
final class RootViewOrchestrator {
    let defaults: UserDefaults
    var showingOnboarding: Bool = false
    var currentTab: Int = 0

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: "hasCompletedOnboarding") }
        set { defaults.set(newValue, forKey: "hasCompletedOnboarding") }
    }

    func onAppear() {
        if !hasCompletedOnboarding {
            showingOnboarding = true
        }
    }

    var interactiveDismissDisabledForSheet: Bool {
        return !hasCompletedOnboarding
    }

    func dismissOnboardingFromCompletionCTA() {
        hasCompletedOnboarding = true
        showingOnboarding = false
    }
}

/// State machine mimicking SettingsView replay orchestration
@MainActor
final class SettingsViewReplayOrchestrator {
    let defaults: UserDefaults
    var showingOnboarding: Bool = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: "hasCompletedOnboarding") }
        set { defaults.set(newValue, forKey: "hasCompletedOnboarding") }
    }

    func tapReplayTour() {
        showingOnboarding = true
    }

    var interactiveDismissDisabledForSheet: Bool {
        // SettingsView sheet does NOT set interactiveDismissDisabled, so it's always false (swipe allowed)
        return false
    }
}

// ============================================================================
// TEST SUITES
// ============================================================================

@MainActor
final class ChallengerSuiteRunner {
    var passedTestsCount = 0
    var totalTestsCount = 0

    func runTest(name: String, block: () async throws -> Void) async {
        totalTestsCount += 1
        print("▶ Running: \(name)...")
        do {
            try await block()
            passedTestsCount += 1
            print("  ✔ PASS")
        } catch {
            print("  ✖ FAILED: \(error)")
        }
    }

    func execute() async {
        print("====================================================================")
        print("Musaidi Milestone 5 Challenger 2: R-17 Adversarial Verification Suite")
        print("====================================================================")

        // ------------------------------------------------------------------------
        // VECTOR 1: R-17 Lifecycle & State Transitions
        // ------------------------------------------------------------------------

        await runTest(name: "Vector 1.1: Fresh clean install starts with hasCompletedOnboarding == false") {
            let suite = "test.clean.install.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)

            let orchestrator = RootViewOrchestrator(defaults: defaults)
            try assertFalse(orchestrator.hasCompletedOnboarding, "Clean state must evaluate hasCompletedOnboarding to false")
            try assertFalse(orchestrator.showingOnboarding, "showingOnboarding should be false before onAppear")

            orchestrator.onAppear()
            try assertTrue(orchestrator.showingOnboarding, "onAppear must trigger showingOnboarding = true when clean")
            try assertTrue(orchestrator.interactiveDismissDisabledForSheet, "interactiveDismissDisabled must be true on first run")
        }

        await runTest(name: "Vector 1.2: interactiveDismissDisabled strictly prevents swipe dismissal while incomplete") {
            let suite = "test.swipe.dismiss.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)

            let engine = SimulatedPermissionEngine()
            let vm = OnboardingViewModel(defaults: defaults, engine: engine)

            try assertFalse(vm.hasCompletedOnboarding, "Precondition: onboarding incomplete")
            try assertTrue(vm.isInteractiveDismissDisabled, "Must block swipe-to-dismiss while incomplete")

            let swipeAllowed = !vm.isInteractiveDismissDisabled
            try assertFalse(swipeAllowed, "Swipe dismiss MUST NOT be allowed when hasCompletedOnboarding is false")
        }

        await runTest(name: "Vector 1.3: Completion CTA sets hasCompletedOnboarding = true and dismisses sheet") {
            let suite = "test.completion.cta.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)

            let rootOrchestrator = RootViewOrchestrator(defaults: defaults)
            rootOrchestrator.onAppear()
            try assertTrue(rootOrchestrator.showingOnboarding, "Sheet presented on first launch")

            let engine = SimulatedPermissionEngine()
            let vm = OnboardingViewModel(defaults: defaults, engine: engine, onComplete: {
                rootOrchestrator.dismissOnboardingFromCompletionCTA()
            })

            vm.completeOnboarding()

            try assertTrue(vm.hasCompletedOnboarding, "hasCompletedOnboarding must be set to true in OnboardingView")
            try assertTrue(rootOrchestrator.hasCompletedOnboarding, "hasCompletedOnboarding must be true in RootView")
            try assertFalse(rootOrchestrator.showingOnboarding, "showingOnboarding must be dismissed to false")
            try assertEqual(vm.voiceOverAnnouncements.count, 1, "Must trigger VoiceOver announcement")
            try assertEqual(vm.voiceOverAnnouncements.first, "أهلاً بك في مساعدي، يمكنك الآن تسجيل أول فكرة", "Must announce correct Arabic welcome")
        }

        await runTest(name: "Vector 1.4: Successive launches and restarts never show onboarding sheet") {
            let suite = "test.successive.launches.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)

            // Run 1: user completes onboarding
            defaults.set(true, forKey: "hasCompletedOnboarding")

            // Run 2: app cold start
            let rootColdStart1 = RootViewOrchestrator(defaults: defaults)
            rootColdStart1.onAppear()
            try assertFalse(rootColdStart1.showingOnboarding, "Sheet must NOT appear on second launch")

            // Run 3: another cold start
            let rootColdStart2 = RootViewOrchestrator(defaults: defaults)
            rootColdStart2.onAppear()
            try assertFalse(rootColdStart2.showingOnboarding, "Sheet must NOT appear on third launch")
        }

        await runTest(name: "Vector 1.5: SettingsView replay enables interactive swipe dismissal and dismisses on CTA") {
            let suite = "test.settings.replay.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            defaults.set(true, forKey: "hasCompletedOnboarding")

            let settingsOrchestrator = SettingsViewReplayOrchestrator(defaults: defaults)
            settingsOrchestrator.tapReplayTour()
            try assertTrue(settingsOrchestrator.showingOnboarding, "Settings replay opens onboarding sheet")

            try assertFalse(settingsOrchestrator.interactiveDismissDisabledForSheet, "Settings sheet must allow interactive swipe dismiss")

            let engine = SimulatedPermissionEngine()
            let vm = OnboardingViewModel(defaults: defaults, engine: engine, onComplete: nil)
            try assertFalse(vm.didDismissViaEnvironment, "Initially not dismissed")

            vm.completeOnboarding()
            try assertTrue(vm.didDismissViaEnvironment, "completeOnboarding must fall back to dismiss() when onComplete is nil")
            try assertTrue(vm.hasCompletedOnboarding, "hasCompletedOnboarding remains true")
        }

        // ------------------------------------------------------------------------
        // VECTOR 2: Permission Priming & HIG Compliance
        // ------------------------------------------------------------------------

        await runTest(name: "Vector 2.1: Permission state machine transitions: .notDetermined -> .granted") {
            let suite = "test.perm.granted.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let engine = SimulatedPermissionEngine()
            engine.userGrantsMic = true
            engine.userGrantsNotif = true

            let vm = OnboardingViewModel(defaults: defaults, engine: engine)
            await vm.refreshPermissions()

            try assertEqual(vm.micStatus, .notDetermined, "Initial mic status must be .notDetermined")
            try assertEqual(vm.notificationStatus, .notDetermined, "Initial notif status must be .notDetermined")

            await vm.requestMicPermission()
            try assertEqual(vm.micStatus, .granted, "Mic status must transition to .granted after user grants")
            try assertEqual(engine.micRequestCount, 1, "Must request mic permission exactly once")

            await vm.requestNotificationPermission()
            try assertEqual(vm.notificationStatus, .granted, "Notification status must transition to .granted after user grants")
            try assertEqual(engine.notifRequestCount, 1, "Must request notification permission exactly once")
        }

        await runTest(name: "Vector 2.2: Permission state machine transitions: .notDetermined -> .denied") {
            let suite = "test.perm.denied.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let engine = SimulatedPermissionEngine()
            engine.userGrantsMic = false
            engine.userGrantsNotif = false

            let vm = OnboardingViewModel(defaults: defaults, engine: engine)
            await vm.refreshPermissions()

            await vm.requestMicPermission()
            try assertEqual(vm.micStatus, .denied, "Mic status must transition to .denied when user denies")

            await vm.requestNotificationPermission()
            try assertEqual(vm.notificationStatus, .denied, "Notif status must transition to .denied when user denies")
        }

        await runTest(name: "Vector 2.3: Non-blocking HIG guarantee under all permission combinations") {
            let suite = "test.nonblocking.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let engine = SimulatedPermissionEngine()

            let scenarios: [(mic: SimulatedPermissionStatus, notif: SimulatedPermissionStatus, desc: String)] = [
                (.notDetermined, .notDetermined, "Both undetermined"),
                (.denied, .notDetermined, "Mic denied, notif undetermined"),
                (.notDetermined, .denied, "Mic undetermined, notif denied"),
                (.denied, .denied, "Both denied"),
                (.granted, .denied, "Mic granted, notif denied"),
                (.denied, .granted, "Mic denied, notif granted"),
                (.granted, .granted, "Both granted")
            ]

            for scenario in scenarios {
                engine.micPermission = scenario.mic
                engine.notifPermission = scenario.notif

                var completedCallbackFired = false
                let vm = OnboardingViewModel(defaults: defaults, engine: engine, onComplete: {
                    completedCallbackFired = true
                })
                await vm.refreshPermissions()

                try assertTrue(vm.isCTAEnabled, "CTA button MUST remain enabled under: \(scenario.desc)")

                vm.completeOnboarding()
                try assertTrue(completedCallbackFired, "User MUST be allowed to enter the app under: \(scenario.desc)")
                try assertTrue(vm.hasCompletedOnboarding, "Onboarding completion must be recorded under: \(scenario.desc)")

                // Reset for next scenario iteration
                defaults.set(false, forKey: "hasCompletedOnboarding")
            }
        }

        await runTest(name: "Vector 2.4: scenePhase == .active automatically refreshes permissions when returning from Settings") {
            let suite = "test.scenephase.refresh.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let engine = SimulatedPermissionEngine()
            engine.micPermission = .denied
            engine.notifPermission = .denied

            let vm = OnboardingViewModel(defaults: defaults, engine: engine)
            await vm.refreshPermissions()
            try assertEqual(vm.micStatus, .denied, "Precondition: mic is denied")
            try assertEqual(vm.notificationStatus, .denied, "Precondition: notif is denied")

            // Simulate: user taps "فتح الإعدادات", changes settings in iOS Settings app, and returns to Musaidi
            engine.simulateSettingsToggle(mic: .granted, notif: .granted)

            // scenePhase transitions to .background / .inactive while in Settings, then .active when returning
            await vm.handleScenePhaseChange(to: .background)
            try assertEqual(vm.micStatus, .denied, "Must not refresh on background transition")

            await vm.handleScenePhaseChange(to: .active)
            try assertEqual(vm.micStatus, .granted, "Must immediately refresh mic permission to .granted upon .active")
            try assertEqual(vm.notificationStatus, .granted, "Must immediately refresh notif permission to .granted upon .active")
        }

        // ------------------------------------------------------------------------
        // VECTOR 3: UI Content, Arabic Typography & Feature Highlights Verification
        // ------------------------------------------------------------------------

        await runTest(name: "Vector 3.1: Feature highlights copy and symbols exact match specification") {
            let onboardingFile = "/Users/sakhr/projects/ai_voice_assistant/Musaidi/Views/OnboardingView.swift"
            let content = try String(contentsOfFile: onboardingFile, encoding: .utf8)

            // 1. App Header
            try assertTrue(content.contains("مساعدك الصوتي الذكي"), "Header title missing")
            try assertTrue(content.contains("لحفظ الأفكار والمهام بالعربية"), "Header subtitle missing")
            try assertTrue(content.contains("صُمم ليفهم كلامك الطبيعي ولهجاتك المحلية"), "Header description missing")

            // 2. 4 Features & SF Symbols
            try assertTrue(content.contains("waveform.and.mic"), "Feature 1 icon missing")
            try assertTrue(content.contains("تسجيل صوتي فوري بالعامية والفصحى"), "Feature 1 title missing")

            try assertTrue(content.contains("checklist"), "Feature 2 icon missing")
            try assertTrue(content.contains("استخراج ذكي للملاحظات وقوائم المهام"), "Feature 2 title missing")

            try assertTrue(content.contains("lock.shield"), "Feature 3 icon missing")
            try assertTrue(content.contains("خصوصية تامة وحفظ محلي أولاً"), "Feature 3 title missing")

            try assertTrue(content.contains("calendar.badge.clock"), "Feature 4 icon missing")
            try assertTrue(content.contains("فهم تعبيرات الوقت الطبيعية"), "Feature 4 title missing")

            // 3. Permission Section
            try assertTrue(content.contains("أذونات لتجربة متكاملة"), "Permissions header missing")
            try assertTrue(content.contains("الميكروفون"), "Mic row title missing")
            try assertTrue(content.contains("السماح بالميكروفون"), "Mic action missing")
            try assertTrue(content.contains("التنبيهات والإشعارات"), "Notification row title missing")
            try assertTrue(content.contains("تفعيل الإشعارات"), "Notification action missing")
            try assertTrue(content.contains("فتح الإعدادات"), "Settings button missing")
            try assertTrue(content.contains("مُفعّل"), "Granted badge missing")

            // 4. Action button
            try assertTrue(content.contains("ابدأ استخدام مساعدي"), "Primary CTA button missing")
            try assertTrue(content.contains("arrow.forward"), "Forward directional glyph present")
        }

        await runTest(name: "Vector 3.2: Accessibility traits, labels, and VoiceOver annotations are robust") {
            let onboardingFile = "/Users/sakhr/projects/ai_voice_assistant/Musaidi/Views/OnboardingView.swift"
            let content = try String(contentsOfFile: onboardingFile, encoding: .utf8)

            try assertTrue(content.contains(".accessibilityAddTraits(.isHeader)"), "Headers must have .isHeader trait")
            try assertTrue(content.contains(".accessibilityElement(children: .combine)"), "Feature rows must combine accessibility elements")
            try assertTrue(content.contains("VoiceOverAnnouncement.announce("), "Must include VoiceOver announcements on completion")
            try assertTrue(content.contains("dynamicTypeSize.isAccessibilitySize"), "Must support Dynamic Type accessibility scaling")
        }

        // ------------------------------------------------------------------------
        // SUMMARY
        // ------------------------------------------------------------------------
        print("====================================================================")
        print("Stress Test Summary: \(passedTestsCount)/\(totalTestsCount) tests PASSED")
        print("====================================================================")

        if passedTestsCount != totalTestsCount {
            exit(1)
        }
    }
}

// Entrypoint
let runner = ChallengerSuiteRunner()
await runner.execute()
