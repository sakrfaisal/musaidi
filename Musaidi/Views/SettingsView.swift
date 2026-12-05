import SwiftUI
import UIKit
import MusaidiCore

struct SettingsView: View {
    @AppStorage("appAppearance") private var appearance = AppAppearance.system.rawValue
    @AppStorage(AssistantPersona.storageKey) private var personaRaw = AssistantPersona.default.rawValue
    @AppStorage(Earcons.defaultsKey) private var earconsEnabled = true
    @AppStorage(Haptics.defaultsKey) private var hapticsEnabled = true
    @Environment(AppStore.self) private var store
    @State private var showingProjects = false
    @State private var showingOnboarding = false
    @State private var exportedFile: ExportedFile?
    @State private var exportError: String?

    var body: some View {
        Form {
            Section {
                ForEach(AppAppearance.allCases) { option in
                    Button {
                        appearance = option.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            Label(option.title, systemImage: option.symbol)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            if appearance == option.rawValue {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.action)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(appearance == option.rawValue ? .isSelected : [])
                }
            } header: {
                Text("المظهر").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("يُحفظ اختيارك تلقائيًا. «حسب الجهاز» يتبع مظهر iPhone.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            // MARK: - Assistant Persona Section (Feature 14)
            Section {
                ForEach(AssistantPersona.allCases) { option in
                    Button {
                        if personaRaw != option.rawValue {
                            personaRaw = option.rawValue
                            Haptics.playSelection()
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: option.symbol)
                                .font(.title3)
                                .foregroundStyle(personaRaw == option.rawValue ? Theme.action : Theme.ink)
                                .frame(width: 28, height: 28)
                                .padding(.top, 2)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.title)
                                    .font(.body.weight(personaRaw == option.rawValue ? .semibold : .regular))
                                    .foregroundStyle(Theme.ink)

                                Text(option.description)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            if personaRaw == option.rawValue {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(Theme.action)
                                    .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(option.title)، \(option.description)")
                    .accessibilityAddTraits(personaRaw == option.rawValue ? [.isSelected, .isButton] : [.isButton])
                }
            } header: {
                Text("أسلوب المساعد").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("يحدد أسلوب صياغة العناوين وتفريغ التسجيلات عند تحليل المهام والتذكيرات.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                LabeledContent("الأرقام") { Text("0123456789").foregroundStyle(Theme.secondaryInk) }
                LabeledContent("التقويم") { Text("ميلادي").foregroundStyle(Theme.secondaryInk) }
            } header: {
                Text("اللغة والتاريخ").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("واجهة عربية، بأرقام 0–9 في التواريخ والأوقات والعدادات.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                Button {
                    showingProjects = true
                } label: {
                    Label("إدارة المشاريع", systemImage: "folder")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(store.isBusy || store.recorder.isRecording)
            } header: {
                Text("التنظيم").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            // MARK: - Sensory & Feedback Section (R-21)
            Section {
                Toggle(isOn: $earconsEnabled) {
                    Label("أصوات التأكيد", systemImage: "speaker.wave.2")
                        .foregroundStyle(Theme.ink)
                }
                .tint(Theme.action)
                .onChange(of: earconsEnabled) { _, newValue in
                    Earcons.isEnabled = newValue
                }

                Toggle(isOn: $hapticsEnabled) {
                    Label("الاهتزازات التفاعلية", systemImage: "iphone.radiowaves.left.and.right")
                        .foregroundStyle(Theme.ink)
                }
                .tint(Theme.action)
                .onChange(of: hapticsEnabled) { _, newValue in
                    Haptics.isEnabled = newValue
                }
            } header: {
                Text("التنبيهات الحسية والصوتية").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("تساعد أصوات التأكيد على معرفة بدء التسجيل وإنهائه عند تثبيت الجهاز في السيارة أو استخدام الحامل المكتبي.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                Button {
                    showingOnboarding = true
                } label: {
                    Label("جولة في الميزات والأذونات", systemImage: "sparkles")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("فتح إعدادات التطبيق", systemImage: "slider.horizontal.3")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            } header: {
                Text("الميكروفون والإشعارات").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("يمكنك إعادة مراجعة مزايا التطبيق أو تعديل أذونات النظام في أي وقت.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)
            .sheet(isPresented: $showingOnboarding) {
                OnboardingView()
            }

            if #available(iOS 26.0, *) {
                Section {
                    NavigationLink {
                        AlarmProbeView()
                    } label: {
                        Label("تجربة المنبّه", systemImage: "alarm")
                            .frame(minHeight: 44)
                    }
                } header: {
                    Text("المنبّهات").foregroundStyle(Theme.secondaryInk)
                } footer: {
                    Text("اختبر توافق الرنين وغفوة 5 دقائق مع هاتفك وطريقة تثبيت التطبيق.").foregroundStyle(Theme.secondaryInk)
                }.listRowBackground(Theme.surface)
            }

            Section {
                Button {
                    export(.json)
                } label: {
                    Label("تصدير كملف JSON", systemImage: "doc.badge.arrow.up")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(store.isBusy || store.recorder.isRecording)

                Button {
                    export(.markdown)
                } label: {
                    Label("تصدير كملف Markdown", systemImage: "doc.richtext")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(store.isBusy || store.recorder.isRecording)

                if let exportError {
                    Text(exportError)
                        .font(.footnote)
                        .foregroundStyle(Theme.danger)
                }
            } header: {
                Text("النسخ الاحتياطي والتصدير").foregroundStyle(Theme.secondaryInk)
            } footer: {
                Text("يصدّر العناصر المحفوظة والمشاريع فقط دون التسجيلات الصوتية، لحفظها في الملفات أو مشاركتها.").foregroundStyle(Theme.secondaryInk)
            }.listRowBackground(Theme.surface)

            Section {
                Label("تُحفظ التسجيلات والعناصر على جهازك.", systemImage: "iphone")
                Label("يُرسل الصوت أو النص إلى Google Gemini لتحليله، مع وقت التسجيل والمنطقة الزمنية وأسماء المشاريع وأسلوب المساعد المختار.", systemImage: "network")
            } header: {
                Text("بياناتك").foregroundStyle(Theme.secondaryInk)
            }.font(.subheadline).listRowBackground(Theme.surface)

            Section {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        Text("مساعدي")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("الإصدار \(appVersion) (\(appBuild))")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("مساعدي، الإصدار \(appVersion) بناء \(appBuild)")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .listRowSeparatorTint(Theme.border)
        .tint(Theme.action)
        .navigationTitle("الإعدادات")
        .toolbarBackground(Theme.background, for: .navigationBar)
        .sheet(isPresented: $showingProjects) { ProjectsView() }
        .sheet(item: $exportedFile) { file in
            ActivityShareSheet(url: file.url)
        }
    }

    private func export(_ format: BackupExporter.ExportFormat) {
        exportError = nil
        do {
            let url = try store.exportBackup(format: format)
            Haptics.playSelection()
            exportedFile = ExportedFile(url: url)
        } catch {
            exportError = "تعذّر تصدير النسخة الاحتياطية: \(error.localizedDescription)"
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.7"
    }

    private var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "15"
    }
}

private struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
