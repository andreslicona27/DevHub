import SwiftUI

struct ResourceStatusView: View {
    let project: Project
    @EnvironmentObject var controller: WorkspaceController
    @Environment(\.dismiss) private var dismiss
    @StoredState<Resource?> private var closing = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(project.name).font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            Text("Window status reflects what DevHub can track. An open Terminal window does not guarantee its server or command is healthy.").font(.caption).foregroundStyle(HubTheme.secondary)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(project.resources) { resource in
                        let report = controller.reports[project.id]?[resource.id]
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(resource.name).font(.headline)
                                Spacer()
                                Text(resource.isEnabled ? (report?.state.rawValue ?? "Not opened") : "Inactive").font(.caption).foregroundStyle(accent)
                            }
                            Text(resource.isEnabled ? (report?.detail ?? "This resource has not been opened in this session.") : "This resource is skipped by workspace actions.").font(.caption).foregroundStyle(HubTheme.secondary)
                            if resource.isEnabled {
                                HStack {
                                    Button(report?.canRetry == true ? "Retry" : "Open") { Task { await controller.openResource(resource, project: project) } }
                                        .disabled(report != nil && report?.canRetry != true)
                                    Button("Show") { controller.showResource(resource, project: project) }.disabled(report?.state != .ready)
                                    Button("Hide") { controller.hideResource(resource, project: project) }.disabled(report?.state != .ready)
                                    Button("Close") {
                                        if resource.kind == .terminal { closing = resource }
                                        else { Task { await controller.closeResource(resource, project: project) } }
                                    }.disabled(report?.state != .ready)
                                }.disabled(!controller.busy.isEmpty)
                            }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(panel, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }.confirmationDialog("Stop this terminal command?", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } })) {
            Button("Stop and close resource", role: .destructive) { if let resource = closing { Task { await controller.closeResource(resource, project: project) } }; closing = nil }
            Button("Cancel", role: .cancel) { closing = nil }
        } message: { Text("Only this project's selected Terminal resource will be stopped. Other resources stay open.") }
        .padding(24).frame(width: 600, height: 500).background(HubTheme.background).foregroundStyle(HubTheme.text).buttonStyle(HubButtonStyle())
    }
}
