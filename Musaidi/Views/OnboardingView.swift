import SwiftUI
import AVFoundation
import UserNotifications
import MusaidiCore

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    var onComplete: (() -> Void)? = nil

    @State private var micStatus: PermissionStatus = .notDetermined
    @State private var notificationStatus: PermissionStatus = .notDetermined

    enum PermissionStatus: Equatable {
        case notDetermined
        case granted
        case denied
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    headerSection
                    featuresSection
                    permissionsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }

            Divider()
                .overlay(Theme.border)

            bottomActionBar
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            await refreshPermissions()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await refreshPermissions() }
            }
        }
    }

    // MARK: - Header
    private var headerSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.action.opacity(0.12))
                    .frame(width: 76, height: 76)

                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(Theme.action)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("مساعدك الصوتي الذكي")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("لحفظ الأفكار والمهام بالعربية")
                    .font(.headline)
                    .foregroundStyle(Theme.action)

                Text("تحدث أو اكتب. يحفظ مساعدي ما في بالك على جهازك، ويستعين بـ Gemini لترتيبه.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Feature Highlights
    private var featuresSection: some View {
        VStack(spacing: 16) {
            OnboardingFeatureRow(
                icon: "waveform.and.mic",
                title: "تسجيل صوتي فوري بالعامية والفصحى",
                description: "تحدث بلغتك الطبيعية، ثم راجع ما يحتاج توضيحاً قبل الحفظ."
            )

            OnboardingFeatureRow(
                icon: "checklist",
                title: "استخراج ذكي للملاحظات وقوائم المهام",
                description: "تحويل الأفكار المطولة تلقائيًا إلى قوائم مهام منظمة وبنود قابلة للإتمام."
            )

            OnboardingFeatureRow(
                icon: "lock.shield",
                title: "حفظ على جهازك أولاً",
                description: "يُحفظ المصدر محلياً، ثم يُرسل الصوت أو النص إلى Google Gemini للفهم عند توفر الاتصال."
            )

            OnboardingFeatureRow(
                icon: "calendar.badge.clock",
                title: "فهم تعبيرات الوقت الطبيعية",
                description: "يفهم تعبيراتك مثل «عقب العصر»، «بكرة الصبح»، أو «الخميس الجاي» ويطلب منك مراجعة الموعد عندما يحتاج توضيحاً."
            )
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(Theme.surface)
                .shadow(color: Theme.cardShadow, radius: 8, x: 0, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Theme.border, lineWidth: 0.5)
        }
    }

    // MARK: - Permission Priming
    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("أذونات لتجربة متكاملة")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("توضيح مسبق قبل طلب إذن النظام، نطلب فقط ما يلزم لتسجيل صوتك وتنبيهك.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                permissionRow(
                    icon: "mic.fill",
                    title: "الميكروفون",
                    description: "لتسجيل أفكارك وملاحظاتك بصوتك.",
                    status: micStatus,
                    actionTitle: "السماح بالميكروفون",
                    onRequest: { await requestMicPermission() }
                )

                Divider()
                    .overlay(Theme.border.opacity(0.6))

                permissionRow(
                    icon: "bell.fill",
                    title: "التنبيهات والإشعارات",
                    description: "لتنبيهك بمواعيد التذكيرات وقوائم المهام بدقة.",
                    status: notificationStatus,
                    actionTitle: "تفعيل الإشعارات",
                    onRequest: { await requestNotificationPermission() }
                )
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Theme.surface)
                    .shadow(color: Theme.cardShadow, radius: 8, x: 0, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Theme.border, lineWidth: 0.5)
            }
        }
    }

    // MARK: - Permission Row Helper
    @ViewBuilder
    private func permissionRow(
        icon: String,
        title: String,
        description: String,
        status: PermissionStatus,
        actionTitle: String,
        onRequest: @escaping () async -> Void
    ) -> some View {
        let isAccessibility = dynamicTypeSize.isAccessibilitySize

        let content = HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(Theme.action)
                .frame(width: 36, height: 36)
                .background(Theme.action.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)

                Text(description)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isAccessibility {
                statusControl(status: status, actionTitle: actionTitle, onRequest: onRequest)
            }
        }

        if isAccessibility {
            VStack(alignment: .leading, spacing: 8) {
                content
                statusControl(status: status, actionTitle: actionTitle, onRequest: onRequest)
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private func statusControl(
        status: PermissionStatus,
        actionTitle: String,
        onRequest: @escaping () async -> Void
    ) -> some View {
        switch status {
        case .granted:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text("مُفعّل")
            }
            .font(.caption.bold())
            .foregroundStyle(Theme.success)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.success.opacity(0.12), in: Capsule())
            .accessibilityLabel("إذن مُفعّل")

        case .denied:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape")
                    Text("فتح الإعدادات")
                }
                .font(.caption.bold())
                .foregroundStyle(Theme.warning)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.warning.opacity(0.12), in: Capsule())
            }
            .accessibilityLabel("الإذن مرفوض، انقر لفتح الإعدادات لتفعيله")

        case .notDetermined:
            Button {
                Task { await onRequest() }
            } label: {
                Text(actionTitle)
                    .font(.caption.bold())
                    .foregroundStyle(Theme.onAction)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.action, in: Capsule())
            }
            .accessibilityLabel("\(actionTitle)، طلب إذن النظام")
        }
    }

    // MARK: - Bottom Action Bar
    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            Button {
                completeOnboarding()
            } label: {
                HStack(spacing: 8) {
                    Text("ابدأ استخدام مساعدي")
                        .font(.headline.bold())
                    Image(systemName: "arrow.forward")
                        .font(.headline)
                }
                .foregroundStyle(Theme.onAction)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(Theme.action, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: Theme.action.opacity(0.25), radius: 8, x: 0, y: 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .accessibilityLabel("ابدأ استخدام مساعدي، إكمال الجولة والدخول للتطبيق")
        }
        .background(Theme.surface)
    }

    private func completeOnboarding() {
        Haptics.playSuccess()
        VoiceOverAnnouncement.announce("أهلاً بك في مساعدي، يمكنك الآن تسجيل أول فكرة")
        hasCompletedOnboarding = true
        if let onComplete {
            onComplete()
        } else {
            dismiss()
        }
    }

    // MARK: - Permissions Logic
    @MainActor
    private func refreshPermissions() async {
        // 1. Microphone
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted:
            micStatus = .granted
        case .denied:
            micStatus = .denied
        case .undetermined:
            micStatus = .notDetermined
        @unknown default:
            micStatus = .notDetermined
        }

        // 2. Notifications
        let notifSettings = await UNUserNotificationCenter.current().notificationSettings()
        switch notifSettings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            notificationStatus = .granted
        case .denied:
            notificationStatus = .denied
        case .notDetermined:
            notificationStatus = .notDetermined
        @unknown default:
            notificationStatus = .notDetermined
        }
    }

    @MainActor
    private func requestMicPermission() async {
        _ = await AVAudioApplication.requestRecordPermission()
        await refreshPermissions()
        if micStatus == .granted {
            Haptics.playSelection()
        }
    }

    @MainActor
    private func requestNotificationPermission() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {}
        await refreshPermissions()
        if notificationStatus == .granted {
            Haptics.playSelection()
        }
    }
}

// MARK: - Feature Highlight Row Component
private struct OnboardingFeatureRow: View {
    let icon: String
    let title: String
    let description: String

    @ScaledMetric(relativeTo: .headline) private var iconBoxSize: CGFloat = 42
    @ScaledMetric(relativeTo: .headline) private var cornerRadius: CGFloat = 12

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(Theme.action)
                .frame(width: iconBoxSize, height: iconBoxSize)
                .background(Theme.action.opacity(0.10), in: RoundedRectangle(cornerRadius: cornerRadius))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)

                Text(description)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(description)")
    }
}
