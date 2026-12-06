import SwiftUI
import SwiftData
import MusaidiCore

struct ProjectsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Project.name) private var projects: [Project]
    @Query private var items: [SavedItem]
    @State private var name = ""
    @State private var deleting: Project?
    @State private var showingDelete = false
    @State private var renaming: Project?
    @State private var renameText = ""
    @State private var message: String?

    private var renamingBinding: Binding<Bool> {
        Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )
    }

    private var canAddProject: Bool {
        !name.trimmed.isEmpty && !store.isBusy
    }

    var body: some View {
        let itemCounts = Dictionary(grouping: items.filter(\.isReady).compactMap(\.project), by: { $0 })
            .mapValues(\.count)

        return NavigationStack {
            Form {
                Section {
                    TextField("اسم المشروع", text: $name)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .onSubmit {
                            addProject()
                        }

                    Button {
                        addProject()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                            Text("إضافة المشروع")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(canAddProject ? Theme.action : Color.secondary)
                    }
                    .disabled(!canAddProject)

                    if let message {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(Theme.danger)
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(Theme.danger)
                        }
                    }
                } header: {
                    formSectionHeader("مشروع جديد")
                }
                .listRowBackground(Theme.surface)

                Section {
                    if projects.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.title3)
                                .foregroundStyle(Theme.action.opacity(0.8))
                            Text("أضف أسماء مشاريعك هنا. لن ننشئ مشاريع تلقائيًا.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryInk)
                        }
                        .padding(.vertical, 8)
                    }

                    ForEach(projects) { project in
                        HStack(spacing: 12) {
                            Image(systemName: "folder")
                                .font(.headline)
                                .foregroundStyle(Theme.action)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(project.name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                                Text("\(itemCounts[project.name, default: 0].formatted(.number.locale(Theme.locale))) عناصر")
                                    .font(.caption).foregroundStyle(Theme.secondaryInk)
                            }

                            Spacer()

                            Button {
                                renaming = project
                                renameText = project.name
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.body)
                                    .foregroundStyle(store.isBusy ? Color.secondary : Theme.action)
                                    .musaidiTouchTarget(minSize: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("إعادة تسمية مشروع \(project.name)")
                            .disabled(store.isBusy)

                            Button(role: .destructive) {
                                deleting = project
                                showingDelete = true
                            } label: {
                                Image(systemName: "trash")
                                    .font(.body)
                                    .foregroundStyle(store.isBusy ? Color.secondary : Theme.danger)
                                    .musaidiTouchTarget(minSize: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("حذف مشروع \(project.name)")
                            .disabled(store.isBusy)
                        }
                    }
                } header: {
                    formSectionHeader("مشاريعي")
                } footer: {
                    Text("حذف اسم المشروع يُبقي عناصره تحت «بدون مشروع».")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryInk)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .listRowSeparatorTint(Theme.border)
            .navigationTitle("المشاريع")
            .toolbarBackground(Theme.background, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("تم") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("حذف مشروع «\(deleting?.name ?? "")»؟", isPresented: $showingDelete, titleVisibility: .visible) {
                Button("حذف اسم المشروع", role: .destructive) {
                    if let deleting {
                        store.deleteProject(deleting)
                    }
                    deleting = nil
                }
                Button("إلغاء", role: .cancel) {
                    deleting = nil
                }
            }
            .alert("إعادة تسمية المشروع", isPresented: renamingBinding) {
                TextField("اسم المشروع الجديد", text: $renameText)
                Button("حفظ") {
                    performRename()
                }
                .disabled(renameText.trimmed.isEmpty)
                Button("إلغاء", role: .cancel) {
                    renaming = nil
                }
            } message: {
                Text("سيُحدَّث اسم المشروع في جميع العناصر المرتبطة به.")
            }
        }
        .tint(Theme.action)
    }

    private func performRename() {
        guard let project = renaming else { return }
        do {
            try store.renameProject(project, to: renameText)
            message = nil
            renaming = nil
            Haptics.playSelection()
        } catch {
            message = error.localizedDescription
            renaming = nil
        }
    }

    private func addProject() {
        guard canAddProject else { return }
        do {
            try store.addProject(name)
            name = ""
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func formSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .textCase(nil)
    }
}
