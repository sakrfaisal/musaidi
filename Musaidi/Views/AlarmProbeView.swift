import AlarmKit
import MusaidiCore
import SwiftUI
import UIKit

@available(iOS 26.0, *)
struct AlarmProbeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var probe = AlarmProbeController(backend: AlarmKitProbeBackend())
    @State private var due = Date().addingTimeInterval(120)

    var body: some View {
        Form {
            Section {
                Text("جرّب الرنين والغفوة على آيفونك قبل إضافة المنبّهات إلى التذكيرات.")
                Text("منبّه واحد للاختبار فقط، وغفوته 5 دقائق. إيقافه لا يُكمل أي مهمة.")
                    .foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                LabeledContent("الإذن", value: permissionLabel)
                LabeledContent("الحالة", value: stateLabel)
                if let date = probe.snapshot.due {
                    LabeledContent("الموعد الأصلي", value: Theme.date(date))
                }
                Button("تحديث الحالة") { probe.refresh() }.disabled(probe.isBusy)
                if probe.permission == .denied {
                    Button("فتح إعدادات مساعدي") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } header: {
                Text("حالة المنبّه").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                Button("منبّه بعد دقيقتين") {
                    Task { await probe.schedule(due: Date().addingTimeInterval(120)) }
                }.disabled(!canSchedule)
                DatePicker("موعد مخصص", selection: $due, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    .environment(\.locale, Theme.locale)
                Button("جدولة الموعد المحدد") { Task { await probe.schedule(due: due) } }
                    .disabled(!canSchedule || due <= Date())
                Button("إلغاء منبّه الاختبار", role: .destructive) { probe.cancel() }
                    .disabled(probe.isBusy || probe.snapshot.state == .absent)
                if probe.isBusy { ProgressView("جارٍ التحقق من النظام") }
                if let error = probe.error { Text(error).foregroundStyle(Theme.danger) }
                if let message = probe.message { Text(message).foregroundStyle(Theme.secondaryInk) }
            } header: {
                Text("اختبار الرنين").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                Text("1. اضغط «منبّه بعد دقيقتين» واسمح بالمنبّهات عند الطلب.")
                Text("2. فعّل الصامت والتركيز، ثم اقفل الشاشة وانتظر الرنين.")
                Text("3. اختر الغفوة وانتظر 5 دقائق. افتح التطبيق خلالها للتحقق من بقاء الغفوة، ثم اقفل الشاشة.")
                Text("4. جرّب الغفوة مرة ثانية ثم الإيقاف. يجب ألا يعاود الرنين بعد الإيقاف.")
                Text("5. كرّر الاختبار والتطبيق مغلق، ثم جرّب إلغاء منبّه قبل موعده.")
                Text("فتح هذه الصفحة أو تحديث حالتها لا يعيد جدولة المنبّه.").foregroundStyle(Theme.secondaryInk)
            } header: {
                Text("خطوات التجربة").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)
        }
        .navigationTitle("تجربة المنبّه")
        .contentMargins(.bottom, 84, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .tint(Theme.action)
        .task {
            probe.refresh()
            for await _ in AlarmManager.shared.alarmUpdates {
                guard !Task.isCancelled else { break }
                probe.refresh()
            }
        }
        .task {
            for await _ in AlarmManager.shared.authorizationUpdates {
                guard !Task.isCancelled else { break }
                probe.refresh()
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { probe.refresh() } }
    }

    private var canSchedule: Bool {
        !probe.isBusy && (probe.snapshot.state == .absent ||
            (probe.snapshot.state == .unknown && probe.permission != .authorized))
    }

    private var permissionLabel: String {
        switch probe.permission {
        case .authorized: return "مسموح"
        case .denied: return "غير مسموح"
        case .notDetermined: return "لم يُطلب بعد"
        }
    }
    private var stateLabel: String {
        switch probe.snapshot.state {
        case .unknown: return "غير مؤكدة"
        case .absent: return "لا يوجد منبّه اختبار نشط"
        case .scheduled: return "مجدول"
        case .ringing: return "يرن الآن"
        case .snoozing: return "في غفوة"
        case .paused: return "العدّ متوقف مؤقتًا"
        }
    }
}
