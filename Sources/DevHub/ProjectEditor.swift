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
        VStack(alignment: .leading, spacing: 20) {
            HStack { VStack(alignment: .leading, spacing: 5) { Text("Workspace configuration").font(.title2.bold()); Text("Define what opens, and where it belongs.").foregroundStyle(.secondary) }; Spacer(); Button("Cancel") { dismiss() } }
            HStack { TextField("Project name", text: $project.name); TextField("Description (optional)", text: $project.subtitle) }.textFieldStyle(.roundedBorder)
            HStack {
                Text("Project icon").foregroundStyle(.secondary)
                Spacer()
                ForEach(Project.icons, id: \.self) { symbol in
                    Button { project.icon = symbol } label: {
                        Image(systemName: symbol).frame(width: 24, height: 24)
                            .foregroundStyle(project.icon == symbol ? accent : .secondary)
                            .background(project.icon == symbol ? accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).accessibilityLabel("Choose \(symbol)").accessibilityAddTraits(project.icon == symbol ? .isSelected : [])
                }
            }
            if let notice = store.error { Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            ScrollView {
                VStack(spacing: 16) {
                    ForEach($project.resources) { $resource in
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                Toggle("Active", isOn: $resource.isEnabled).toggleStyle(.checkbox)
                                TextField("Resource name", text: $resource.name).font(.headline)
                                Picker("Type", selection: $resource.kind) { ForEach(ResourceKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 145)
                                Button(role: .destructive) { project.resources.removeAll { $0.id == resource.id } } label: { Image(systemName: "trash") }
                            }
                            if !resource.isEnabled { Text("Inactive — Open, Hide, Save, and Close will skip this resource.").font(.caption).foregroundStyle(.secondary) }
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
                                Text("Runs in a new Terminal window using your shell. Commands run each time a new workspace is opened.").font(.caption).foregroundStyle(.secondary)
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
                                HStack { Text("Captured layout overrides the preset position.").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Clear capture") { resource.savedLayout = nil } }
                            }
                        }.textFieldStyle(.roundedBorder).padding(18).background(panel, in: RoundedRectangle(cornerRadius: 12))
                    }
                    Button { project.resources.append(Resource()) } label: { Label("Add resource", systemImage: "plus") }.frame(maxWidth: .infinity).padding(14).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Text("Small floating window centers a compact window on the selected display; it does not stay above other apps. Fill screen uses the available display area, keeping the Dock and menu accessible. Missing monitors fall back to display 1. Spaces are managed manually.").font(.caption).foregroundStyle(.secondary)
            HStack { Text("\(project.resources.count) RESOURCES").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary); Spacer(); Button("Save project") { if store.save(project) { dismiss() } }.buttonStyle(.borderedProminent).disabled(!valid) }
        }.padding(16).frame(width: 640, height: 560).background(Color(red: 0.035, green: 0.042, blue: 0.055))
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
