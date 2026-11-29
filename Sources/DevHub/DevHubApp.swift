import SwiftUI
typealias StoredState<Value> = SwiftUI.State<Value>
import AppKit

let accent = Color(red: 0.94, green: 0.20, blue: 0.27)
let panel = Color(red: 0.075, green: 0.085, blue: 0.105)
@main struct DevHubApp: App {
    @StateObject private var store = ProjectStore()
    @StateObject private var controller = WorkspaceController()
    @StateObject private var shortcuts = ShortcutManager()
    var body: some Scene {
        WindowGroup {
            Dashboard().environmentObject(store).environmentObject(controller).environmentObject(shortcuts)
                .onAppear {
                    shortcuts.onAction = { action in Task { await controller.performShortcut(action, projects: store.projects) } }
                }
                .preferredColorScheme(.dark).tint(accent)
                .frame(minWidth: 380, minHeight: 300)
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 640, height: 520)
        Settings { AppSettings().environmentObject(store).environmentObject(shortcuts) }
    }
}
struct Dashboard: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var controller: WorkspaceController
    @EnvironmentObject var shortcuts: ShortcutManager
    @StoredState<Project?> private var editing = nil
    @StoredState<String> private var search = ""
    @StoredState<Bool> private var showArchived = false
    @StoredState<Project?> private var deleting = nil
    @StoredState<String?> private var dropTarget = nil
    @StoredState<UUID?> private var draggedProject = nil
    @StoredState<CGSize> private var dragOffset = .zero
    @StoredState<[UUID: CGRect]> private var cardFrames = [:]
    var filtered: [Project] { store.projects.filter { $0.isArchived == showArchived && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) } }
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        brandIcon.frame(width: 22, height: 22)
                        Text("DEVHUB").font(.system(size: 13, weight: .black, design: .rounded)).tracking(1)
                    }
                    Spacer()
                    SettingsLink { Image(systemName: "gearshape").accessibilityLabel("Settings") }.buttonStyle(.plain).help("Settings, shortcuts, and backups")
                    Button { editing = Project() } label: { Label("New", systemImage: "plus") }.buttonStyle(.borderedProminent)
                }
                if geometry.size.height >= 400 {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("WORKSPACE SYSTEM").font(.system(size: 8, design: .monospaced)).tracking(1.5).foregroundStyle(accent)
                            Text("Your projects. Ready on command.")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                }
                HStack(spacing: 0) {
                    statistic("PROJECTS", value: store.projects.count)
                    statistic("ACTIVE", value: store.projects.filter { controller.active.contains($0.id) }.count, highlighted: true)
                    statistic("DISPLAYS", value: controller.screens.count)
                    statistic("RESOURCES", value: store.projects.reduce(0) { $0 + $1.resources.count })
                }.padding(.vertical, 11).padding(.horizontal, 4)
                    .background(panel, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.06)))
                Picker("Project collection", selection: $showArchived) {
                    Text("Projects").tag(false)
                    Text("Archived").tag(true)
                }.pickerStyle(.segmented)
                if let notice = controller.message ?? store.error {
                    HStack(alignment: .top) {
                        Text(notice).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Dismiss") { controller.message = nil; store.error = nil }
                    }.padding(12).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a project", text: $search).textFieldStyle(.plain)
                }.font(.system(size: 11)).padding(9)
                    .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
                if store.projects.isEmpty {
                    Spacer()
                    Text("Create a project to get started.").foregroundStyle(.secondary)
                    Button("New project") { editing = Project() }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 10)], spacing: 10) {
                            ForEach(filtered) { project in card(project) }
                        }
                    }
                    if filtered.isEmpty { Text(search.isEmpty ? (showArchived ? "No archived projects. Archive a project from its menu to keep it here." : "No projects here. Create one or restore a project from Archived.") : "No matching projects.").font(.caption).foregroundStyle(.secondary) }
                }
            }.padding(14).background(Color(red: 0.035, green: 0.042, blue: 0.055))
        }
        .coordinateSpace(name: "projectGrid")
        .onPreferenceChange(ProjectCardFrames.self) { cardFrames = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshActiveProjects(store.projects)
        }
        .onReceive(store.$projects) { projects in if store.error == nil { shortcuts.synchronize(projects: projects) } }
        .sheet(item: $editing) { project in ProjectEditor(project: project).environmentObject(store).environmentObject(controller) }
        .confirmationDialog("Delete this project configuration?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete project", role: .destructive) { if let deleting { store.remove(deleting) }; deleting = nil }
        } message: { Text("This permanently removes the project configuration. Open windows and your project files will stay untouched. Use Archive if you might need this configuration later.") }
    }
    private func statistic(_ title: String, value: Int, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "%02d", value))
                .font(.system(size: 22, weight: .medium, design: .monospaced))
                .foregroundStyle(highlighted ? accent : .primary)
                .contentTransition(.numericText())
            Text(title).font(.system(size: 8, design: .monospaced)).tracking(0.5).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
    }
    private var brandIcon: some View {
        Image(nsImage: NSImage(contentsOf: Bundle.main.url(forResource: "DevHub-logo", withExtension: "png") ?? URL(fileURLWithPath: "Assets/DevHub-logo.png")) ?? NSImage())
            .resizable().scaledToFit().accessibilityLabel("DevHub logo")
    }
    func card(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(.secondary)
                    .frame(width: 24, height: 28).contentShape(Rectangle())
                    .help("Drag this grip onto another project to change its position")
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("projectGrid"))
                        .onChanged { value in
                            draggedProject = project.id
                            dragOffset = value.translation
                            dropTarget = cardFrames.first { $0.key != project.id && $0.value.contains(value.location) }?.key.uuidString
                        }
                        .onEnded { value in
                            let target = cardFrames.first { $0.key != project.id && $0.value.contains(value.location) }?.key
                            if let target { _ = store.moveProject(project.id, to: target) }
                            draggedProject = nil; dropTarget = nil; dragOffset = .zero
                        })
                Image(systemName: project.icon).foregroundStyle(accent).padding(10).background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                Spacer()
                Text(controller.active.contains(project.id) ? "● ACTIVE" : "○ STANDBY")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(controller.active.contains(project.id) ? accent : .secondary)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background((controller.active.contains(project.id) ? accent : Color.white).opacity(0.06), in: Capsule())
                Menu {
                    Button("Edit project") { editing = project }
                    Button("Save open windows") { controller.save(project) }
                    Button("Capture current layout") { controller.captureLayout(project, store: store) }.disabled(!controller.active.contains(project.id) || !controller.busy.isEmpty)
                    Divider()
                    Button("Move earlier") { store.move(project, by: -1) }.disabled(filtered.first?.id == project.id || !search.isEmpty)
                    Button("Move later") { store.move(project, by: 1) }.disabled(filtered.last?.id == project.id || !search.isEmpty)
                    Button(project.isArchived ? "Restore project" : "Archive project") { store.archive(project) }
                    Divider()
                    Button("Delete project", role: .destructive) { deleting = project }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 6) { Text(project.name).font(.system(size: 18, weight: .bold, design: .rounded)).lineLimit(1); Text(project.subtitle.isEmpty ? "Personal workspace" : project.subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { editing = project }
            HStack { Label("\(project.resources.filter(\.isEnabled).count)/\(project.resources.count) enabled", systemImage: "app.connected.to.app.below.fill"); Spacer(); Text("\(Set(project.resources.filter(\.isEnabled).map(\.monitor)).count) displays") }.font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            HStack(spacing: 8) {
                Button { Task { await controller.open(project) } } label: { Label(controller.busy.contains(project.id) ? "Opening" : "Open", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).disabled(controller.active.contains(project.id))
                Button { if controller.hidden.contains(project.id) { controller.show(project) } else { controller.hide(project) } } label: { Label(controller.hidden.contains(project.id) ? "Show" : "Hide", systemImage: controller.hidden.contains(project.id) ? "eye" : "eye.slash").frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(!controller.active.contains(project.id))
                Button { Task { await controller.close(project) } } label: { Label("Save & close", systemImage: "xmark").frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(!controller.active.contains(project.id))
            }.controlSize(.small).disabled(!controller.busy.isEmpty)
        }.padding(16)
        .background(LinearGradient(colors: [panel, panel.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(dropTarget == project.id.uuidString ? accent : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .background(GeometryReader { geometry in
            Color.clear.preference(key: ProjectCardFrames.self, value: [project.id: geometry.frame(in: .named("projectGrid"))])
        })
        .offset(draggedProject == project.id ? dragOffset : .zero)
        .zIndex(draggedProject == project.id ? 1 : 0)
        .accessibilityAction(named: Text("Edit project")) { editing = project }
    }
}

private struct ProjectCardFrames: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, new in new }) }
}
