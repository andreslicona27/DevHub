import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AppSettings: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var shortcuts: ShortcutManager
    @StoredState<ProjectBackup?> private var importing = nil
    @StoredState<String?> private var notice = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Settings").font(.system(size: 25, weight: .semibold))
                Text("Make DevHub work your way.").font(.system(size: 13)).foregroundStyle(HubTheme.secondary)
            }.padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Keyboard shortcuts").font(.system(size: 16, weight: .semibold))
                    Text("Work from any app while DevHub is running. Switching hides the current project and shows the next or previous open project. It never launches inactive projects. Command or Control is required. Keys refer to physical keyboard positions (shown using US labels).").font(.system(size: 12)).foregroundStyle(HubTheme.secondary)
                    if let message = shortcuts.message { Text(message).font(.caption).textSelection(.enabled) }
                    ShortcutRow(action: "next", title: "Next open project")
                    ShortcutRow(action: "previous", title: "Previous open project")
                    ShortcutRow(action: "toggle", title: "Hide / show current project")
                    ShortcutRow(action: "switcher", title: "Quick project switcher")
                    Divider()
                    Text("Project backups").font(.system(size: 16, weight: .semibold))
                    Text("Export includes every project's resources, commands, paths, icons, order, and captured layouts, including archived projects. It does not include source files, installed apps, or this Mac's shortcuts. Keep the file somewhere you trust.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary)
                    Text("Automatic backups keep the previous ten configuration versions locally whenever you save changes.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary)
                    HStack {
                        Button("Open automatic backups") {
                            do { try FileManager.default.createDirectory(at: store.backupDirectory, withIntermediateDirectories: true); NSWorkspace.shared.open(store.backupDirectory) }
                            catch { notice = "The backups folder could not be opened. Check access to DevHub's Application Support folder." }
                        }
                    }
                    Text("To recover a version, use Import projects and select a backup file. It will add copies without replacing current projects.").font(.caption).foregroundStyle(HubTheme.secondary)
                    HStack {
                        Button("Export projects…") { exportProjects() }.disabled(store.projects.isEmpty)
                        Button("Import projects…") { importProjects() }
                    }
                    if let text = notice ?? store.error { Text(text).font(.caption).textSelection(.enabled) }
                }.padding(.trailing, 8)
            }
        }.padding(28).frame(width: 760, height: 680).foregroundStyle(HubTheme.text).background(HubTheme.background).preferredColorScheme(.dark).tint(accent).buttonStyle(HubButtonStyle())
        .sheet(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } })) {
            if let backup = importing {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Import \(backup.projects.count) projects?").font(.title2.bold())
                    Text("Projects are added as copies. Existing projects and running sessions stay unchanged. Importing does not open apps or execute commands; review imported resources before using Open.").font(.callout).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(backup.projects) { project in Text("\(project.name) · \(project.resources.count) resources\(project.isArchived ? " · archived" : "")") }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 200)
                    if let text = store.error { Text(text).font(.caption) }
                    HStack {
                        Button("Cancel") { importing = nil }
                        Spacer()
                        Button("Import as copies") {
                            if store.importCopies(backup) { notice = "Imported \(backup.projects.count) projects. Review paths and installed apps before opening them on this Mac."; importing = nil }
                        }.buttonStyle(HubButtonStyle(kind: .primary)).disabled(backup.projects.isEmpty)
                    }
                }.padding(24).frame(width: 550)
            }
        }
    }
    private func exportProjects() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DevHub-projects.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try ProjectBackup(projects: store.projects).data()
            try data.write(to: url, options: .atomic)
            notice = "Project backup exported successfully."
        } catch { notice = "The backup could not be written. Choose a folder you can write to and check available disk space, then export again." }
    }
    private func importProjects() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 10_000_000 else { throw BackupProblem.tooLarge }
            importing = try ProjectBackup.read(Data(contentsOf: url))
            notice = nil
        } catch let problem as BackupProblem { notice = problem.errorDescription }
        catch { notice = "This backup could not be read. Check that the file is available on this Mac and choose it again. Your projects have not changed." }
    }
}

private struct ShortcutRow: View {
    @EnvironmentObject var shortcuts: ShortcutManager
    let action: String
    let title: String
    @StoredState<ShortcutBinding> private var draft = ShortcutBinding()
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(shortcuts.bindings[action]?.label ?? "Unassigned").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Toggle("⌘", isOn: $draft.command).help("Command")
                Toggle("⌃", isOn: $draft.control).help("Control")
                Toggle("⌥", isOn: $draft.option).help("Option")
                Toggle("⇧", isOn: $draft.shift).help("Shift")
                Picker("Key", selection: $draft.keyCode) { ForEach(ShortcutBinding.keys, id: \.1) { Text($0.0).tag($0.1) } }.frame(width: 100)
                Spacer()
                Button("Assign") { shortcuts.assign(draft, action: action) }
                Button("Remove") { shortcuts.remove(action) }.disabled(shortcuts.bindings[action] == nil)
            }.toggleStyle(.checkbox).controlSize(.small)
        }.padding(16).background(panel, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(HubTheme.border))
        .buttonStyle(HubButtonStyle(compact: true))
        .onAppear { draft = shortcuts.bindings[action] ?? ShortcutBinding() }
    }
}
