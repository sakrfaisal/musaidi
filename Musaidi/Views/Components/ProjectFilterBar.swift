import SwiftUI
import SwiftData

struct ProjectFilterBar: View {
    let projects: [Project]
    @Binding var selectedProject: String?
    var onSelect: ((String?) -> Void)? = nil

    var body: some View {
        Menu {
            Button("كل المشاريع") { select(nil) }
            Button("بدون مشروع") { select(selectedProject == "" ? nil : "") }
            Divider()
            ForEach(projects) { project in
                Button {
                    select(selectedProject == project.name ? nil : project.name)
                } label: {
                    if selectedProject == project.name { Label(project.name, systemImage: "checkmark") }
                    else { Text(project.name) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                Text(selectedProject.map { $0.isEmpty ? "بدون مشروع" : $0 } ?? "كل المشاريع")
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline).foregroundStyle(Theme.action)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel("تصفية المشاريع")
        .accessibilityValue(selectedProject.map { $0.isEmpty ? "بدون مشروع" : $0 } ?? "كل المشاريع")
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 8, trailing: 20))
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func select(_ project: String?) {
        selectedProject = project
        onSelect?(project)
        Haptics.playSelection()
    }
}
