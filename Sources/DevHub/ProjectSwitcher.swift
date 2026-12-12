import SwiftUI

struct ProjectSwitcher: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var controller: WorkspaceController
    @Environment(\.dismiss) private var dismiss
    @StoredState<String> private var search = ""
    @FocusState private var searchFocused: Bool
    private var matches: [Project] { store.projects.filter { controller.active.contains($0.id) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Switch project").font(.title2.bold()); Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
            TextField("Search open projects", text: $search).textFieldStyle(HubTextFieldStyle()).focused($searchFocused)
                .onAppear { searchFocused = true }
                .onSubmit { if let project = matches.first { select(project) } }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(matches) { project in
                        Button { select(project) } label: {
                            HStack { Image(systemName: project.icon).foregroundStyle(accent); Text(project.name); Spacer(); Text(controller.hidden.contains(project.id) ? "Hidden" : "Open").font(.caption).foregroundStyle(HubTheme.secondary) }.frame(maxWidth: .infinity)
                        }.disabled(!controller.busy.isEmpty)
                    }
                }
            }
            if matches.isEmpty { Text("No matching open projects. Open a project from the dashboard first.").font(.caption).foregroundStyle(HubTheme.secondary) }
            Text("Switching hides the current project and shows the selected one. It never launches inactive projects.").font(.caption).foregroundStyle(HubTheme.secondary)
        }.padding(24).frame(width: 520, height: 380).background(HubTheme.background).foregroundStyle(HubTheme.text).buttonStyle(HubButtonStyle())
    }
    private func select(_ project: Project) { controller.switchToOpenProject(project, projects: store.projects); dismiss() }
}
