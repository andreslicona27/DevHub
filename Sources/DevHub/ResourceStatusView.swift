import SwiftUI

struct ResourceStatusView: View {
    let project: Project
    @EnvironmentObject var controller: WorkspaceController
    @Environment(\.dismiss) private var dismiss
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
                            if resource.isEnabled && report?.canRetry == true {
                                Button("Retry this resource") { Task { await controller.open(project, retryResource: resource.id) } }
                                    .disabled(!controller.busy.isEmpty)
                            }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(panel, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }.padding(24).frame(width: 600, height: 500).background(HubTheme.background).foregroundStyle(HubTheme.text).buttonStyle(HubButtonStyle())
    }
}
