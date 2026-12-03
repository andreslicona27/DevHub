import SwiftUI
import AppKit

struct ProjectEditor: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var controller: WorkspaceController
    @Environment(\.dismiss) var dismiss
    @StoredState<Project> var project: Project
    var valid: Bool {
        !project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !project.resources.isEmpty && project.resources.filter(\.isEnabled).allSatisfy {
            !$0.name.isEmpty && ($0.kind == .application ? !$0.appPath.isEmpty : !$0.target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Project settings").font(.system(size: 23, weight: .semibold))
                    Text("Your apps, commands, and window layout.").font(.system(size: 13)).foregroundStyle(HubTheme.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(HubButtonStyle(kind: .quiet, compact: true))
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) { Text("Name").font(.system(size: 12, weight: .medium)); TextField("Project name", text: $project.name) }
                VStack(alignment: .leading, spacing: 7) { Text("Description").font(.system(size: 12, weight: .medium)); TextField("Optional", text: $project.subtitle) }
            }.textFieldStyle(HubTextFieldStyle())
            HStack {
                Text("Project icon").font(.system(size: 12, weight: .medium)).foregroundStyle(HubTheme.secondary)
                Spacer()
                ForEach(Project.icons, id: \.self) { symbol in
                    Button { project.icon = symbol } label: {
                        Image(systemName: symbol).font(.system(size: 15)).frame(width: 30, height: 30)
                            .foregroundStyle(project.icon == symbol ? accent : .secondary)
                            .background(project.icon == symbol ? accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).accessibilityLabel("Choose \(symbol)").accessibilityAddTraits(project.icon == symbol ? .isSelected : [])
                }
            }
            if let notice = store.error { Text(notice).font(.system(size: 12)).foregroundStyle(HubTheme.secondary).textSelection(.enabled) }
            HubSectionTitle(title: "Resources", subtitle: "Choose what opens and where each window belongs.")
            ScrollView {
                VStack(spacing: 16) {
                    ForEach($project.resources) { $resource in
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                Toggle("Active", isOn: $resource.isEnabled).font(.system(size: 12)).toggleStyle(.checkbox)
                                TextField("Resource name", text: $resource.name)
                                Picker("Type", selection: $resource.kind) { ForEach(ResourceKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 145)
                                Button(role: .destructive) { project.resources.removeAll { $0.id == resource.id } } label: { Image(systemName: "trash") }
                            }
                            if !resource.isEnabled { Text("Inactive — Open, Hide, Save, and Close will skip this resource.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary) }
                            if resource.kind != .terminal {
                                HStack {
                                    Text(resource.appPath.isEmpty ? (resource.kind == .website ? "Safari (default for web links)" : "Choose an application") : URL(fileURLWithPath: resource.appPath).deletingPathExtension().lastPathComponent).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Choose app…") { if let path = pick(directory: false, app: true) { resource.appPath = path; if resource.name.isEmpty { resource.name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent } } }
                                    if resource.kind == .website && !resource.appPath.isEmpty { Button("Reset") { resource.appPath = "" } }
                                }
                            }
                            if resource.kind == .application {
                                HStack { TextField("Project folder or file (optional)", text: $resource.target); Button("Browse…") { if let path = pick(directory: true) { resource.target = path } } }
                            } else if resource.kind == .website {
                                TextField("https://… or notion://…", text: $resource.target)
                            } else {
                                TextField("Command, e.g. npm run dev", text: $resource.target).font(.system(.body, design: .monospaced))
                                HStack { TextField("Working directory (optional)", text: $resource.directory); Button("Browse…") { if let path = pick(directory: true) { resource.directory = path } } }
                                Text("Runs in a new Terminal window using your shell. Commands run each time a new workspace is opened.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary)
                            }
                            HStack {
                                Picker("Monitor", selection: $resource.monitor) {
                                    ForEach(Array(controller.screens.enumerated()), id: \.offset) { i, s in Text("\(i + 1) · \(s.localizedName)").tag(i) }
                                    if !controller.screens.indices.contains(resource.monitor) { Text("Disconnected · falls back to display 1").tag(resource.monitor) }
                                }
                                Picker("Position", selection: $resource.placement) { ForEach(Placement.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.onChange(of: resource.placement) { resource.savedLayout = nil }
                                LayoutPreview(placement: resource.placement, savedLayout: resource.savedLayout).frame(width: 66, height: 43)
                            }
                            if resource.savedLayout != nil {
                                HStack { Text("Captured layout overrides the preset position.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary); Spacer(); Button("Clear capture") { resource.savedLayout = nil } }
                            }
                        }.textFieldStyle(HubTextFieldStyle()).padding(18).background(panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(HubTheme.border))
                    }
                    Button { project.resources.append(Resource()) } label: { Label("Add resource", systemImage: "plus") }.buttonStyle(HubButtonStyle()).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
            }
            Text("Missing displays fall back to your main display. macOS desktops are managed in Mission Control.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary)
            HStack { Text("\(project.resources.count) resources").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Button("Save project") { if store.save(project) { dismiss() } }.buttonStyle(HubButtonStyle(kind: .primary)).disabled(!valid) }
        }.padding(28).frame(width: 740, height: 740).foregroundStyle(HubTheme.text).background(HubTheme.background).buttonStyle(HubButtonStyle(compact: true))
    }
    func pick(directory: Bool, app: Bool = false) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory; panel.canChooseFiles = !directory; panel.allowsMultipleSelection = false
        if app { panel.allowedContentTypes = [.application]; panel.directoryURL = URL(fileURLWithPath: "/Applications") }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
struct LayoutPreview: View {
    let placement: Placement
    var savedLayout: SavedWindowLayout? = nil
    var body: some View {
        GeometryReader { proxy in
            let frame = CGRect(origin: .zero, size: proxy.size)
            let rect = savedLayout?.rect(in: frame) ?? placement.rect(in: frame)
            ZStack(alignment: .topLeading) { RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.4)); Rectangle().fill(accent.opacity(0.6)).frame(width: max(0, rect.width - 4), height: max(0, rect.height - 4)).offset(x: rect.minX + 2, y: rect.minY + 2) }.overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.2)))
        }
    }
}
