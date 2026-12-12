import SwiftUI
typealias StoredState<Value> = SwiftUI.State<Value>
import AppKit

let accent = Color(red: 0.92, green: 0.23, blue: 0.30)
let panel = HubTheme.surface
@main struct DevHubApp: App {
    @StateObject private var store = ProjectStore()
    @StateObject private var controller = WorkspaceController()
    @StateObject private var shortcuts = ShortcutManager()
    var body: some Scene {
        WindowGroup {
            Dashboard().environmentObject(store).environmentObject(controller).environmentObject(shortcuts)
                .onAppear {
                    controller.recoverSessions(store.projects)
                    shortcuts.onAction = { action in Task { await controller.performShortcut(action, projects: store.projects) } }
                }
                .preferredColorScheme(.dark).tint(accent)
                .frame(minWidth: 380, minHeight: 420)
        }.windowStyle(.titleBar).defaultSize(width: 760, height: 840)
        Settings { AppSettings().environmentObject(store).environmentObject(shortcuts) }
    }
}
struct Dashboard: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var controller: WorkspaceController
    @EnvironmentObject var shortcuts: ShortcutManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StoredState<Project?> private var editing = nil
    @StoredState<String> private var search = ""
    @StoredState<Bool> private var showArchived = false
    @StoredState<Project?> private var deleting = nil
    @StoredState<Project?> private var closing = nil
    @StoredState<Project?> private var statusProject = nil
    @StoredState<String?> private var dropTarget = nil
    @StoredState<UUID?> private var draggedProject = nil
    @StoredState<CGSize> private var dragOffset = .zero
    @StoredState<[UUID: CGRect]> private var cardFrames = [:]
    var filtered: [Project] { store.projects.filter { $0.isArchived == showArchived && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) } }
    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = geometry.size.width < 500 ? 18 : 28
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 0) {
                    statistic("Projects", value: store.projects.filter { !$0.isArchived }.count)
                    statDivider
                    statistic("Open", value: store.projects.filter { controller.active.contains($0.id) }.count, highlighted: true)
                    statDivider
                    statistic("Displays", value: controller.screens.count)
                    statDivider
                    statistic("Resources", value: store.projects.reduce(0) { $0 + $1.resources.count })
                }.padding(.vertical, 15).background(CountsPanelDecoration())
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.3)))
                    .overlay(alignment: .topLeading) { Capsule().fill(accent.opacity(0.8)).frame(width: 42, height: 2).padding(.leading, 14).allowsHitTesting(false) }
                if let notice = controller.message ?? store.error {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle").foregroundStyle(accent)
                        Text(notice).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        Button { controller.message = nil; store.error = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss notice") }.buttonStyle(HubButtonStyle(kind: .quiet, compact: true))
                    }.padding(14).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        collectionTab("Projects", archived: false)
                        collectionTab("Archived", archived: true)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(HubTheme.secondary)
                        TextField("Search projects", text: $search).textFieldStyle(.plain).font(.system(size: 13))
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(HubTheme.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear search")
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 11)
                        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(HubTheme.border))
                }
                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: showArchived ? "archivebox" : "square.stack.3d.up").font(.system(size: 30, weight: .light)).foregroundStyle(HubTheme.secondary)
                        Text(search.isEmpty ? (showArchived ? "No archived projects" : "Make room for your next idea") : "No matching projects").font(.system(size: 16, weight: .semibold))
                        Text(search.isEmpty ? (showArchived ? "Projects you archive will appear here." : "Add your apps, links, and commands to get started.") : "Try another name or clear the search.").font(.system(size: 12)).foregroundStyle(HubTheme.secondary).multilineTextAlignment(.center)
                        if store.projects.isEmpty { Button("Create project") { editing = Project() }.buttonStyle(HubButtonStyle(kind: .primary)) }
                    }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(310, max(260, geometry.size.width - inset * 2))), spacing: 16)], spacing: 16) {
                            ForEach(filtered) { project in card(project) }
                        }.padding(.bottom, 4)
                    }.scrollIndicators(.hidden)
                }
            }.padding(inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .foregroundStyle(HubTheme.text).background(HubTheme.background)
        }
        .background(NeutralInitialFocus().frame(width: 0, height: 0))
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button { controller.switcherRequested = true } label: { Label("Switch project", systemImage: "rectangle.2.swap") }.help("Quick project switcher")
                SettingsLink { Label("Settings", systemImage: "gearshape") }.help("Settings · ⌘,")
                Button { editing = Project() } label: { Label("New project", systemImage: "plus") }.help("New project")
            }
        }
        .coordinateSpace(name: "projectGrid")
        .onPreferenceChange(ProjectCardFrames.self) { cardFrames = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshActiveProjects(store.projects)
        }
        .sheet(isPresented: $controller.switcherRequested) { ProjectSwitcher().environmentObject(store).environmentObject(controller) }
        .sheet(item: $statusProject) { project in ResourceStatusView(project: project).environmentObject(controller) }
        .sheet(item: $editing) { project in ProjectEditor(project: project).environmentObject(store).environmentObject(controller) }
        .confirmationDialog("Stop commands and close this project?", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } })) {
            Button("Stop commands and close", role: .destructive) {
                if let project = closing { Task { await controller.close(project) } }
                closing = nil
            }
            Button("Cancel", role: .cancel) { closing = nil }
        } message: { Text("Running commands in this project's active Terminal resources will be terminated. Other project windows will be saved and closed; apps may still ask about unsaved documents.") }
        .confirmationDialog("Delete this project configuration?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete project", role: .destructive) { if let deleting { store.remove(deleting) }; deleting = nil }
        } message: { Text("This permanently removes the project configuration. Open windows and your project files will stay untouched. Use Archive if you might need this configuration later.") }
    }
    private var statDivider: some View { Rectangle().fill(HubTheme.border).frame(width: 1, height: 28) }
    private func collectionTab(_ title: String, archived: Bool) -> some View {
        let count = store.projects.filter { $0.isArchived == archived }.count
        return Button { showArchived = archived } label: {
            HStack(spacing: 7) {
                Text(title).font(.system(size: 13, weight: showArchived == archived ? .semibold : .medium))
                Text("\(count)").font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color.white.opacity(0.055), in: Capsule())
            }.foregroundStyle(showArchived == archived ? accent : HubTheme.secondary)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(showArchived == archived ? accent.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityAddTraits(showArchived == archived ? .isSelected : [])
    }
    private func statistic(_ title: String, value: Int, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(value)").font(.system(size: 23, weight: .medium)).monospacedDigit()
                .foregroundStyle(highlighted && value > 0 ? accent : HubTheme.text).contentTransition(.numericText()).animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: value)
            Text(title).font(.system(size: 11)).foregroundStyle(HubTheme.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14)
    }
    func card(_ project: Project) -> some View {
        let displayCount = Set(project.resources.filter(\.isEnabled).map(\.monitor)).count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: project.icon).font(.system(size: 20)).foregroundStyle(accent)
                Spacer()
                Image(systemName: "line.3.horizontal").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 24, height: 28).contentShape(Rectangle())
                    .help("Click and drag to move this project")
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
                    .accessibilityLabel("Move project")
                Menu {
                    Button("Duplicate project") { if let copy = store.duplicate(project) { showArchived = false; editing = copy } }
                    if project.folderURLs.count == 1, let folder = project.folderURLs.first {
                        Button("Open project folder") { controller.openProjectFolder(folder) }
                    } else if !project.folderURLs.isEmpty {
                        Menu("Open project folder") { ForEach(project.folderURLs, id: \.path) { folder in Button(folder.path) { controller.openProjectFolder(folder) } } }
                    } else { Button("Open project folder") {}.disabled(true) }
                    Button("Resource status") { statusProject = project }
                    Button("Edit project") { editing = project }
                    Button("Save open windows") { controller.save(project) }
                    Button("Capture current layout") { controller.captureLayout(project, store: store) }.disabled(!controller.active.contains(project.id) || !controller.busy.isEmpty)
                    Divider()
                    Button(project.isArchived ? "Restore project" : "Archive project") { store.archive(project) }
                    Divider()
                    Button("Delete project", role: .destructive) { deleting = project }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).tint(HubTheme.secondary).frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 6) { Text(project.name).font(.system(size: 18, weight: .semibold)).lineLimit(1); Text(project.subtitle.isEmpty ? "Personal workspace" : project.subtitle).font(.system(size: 12)).foregroundStyle(HubTheme.secondary).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { editing = project }
            HStack { Label("\(project.resources.filter(\.isEnabled).count)/\(project.resources.count) enabled", systemImage: "app.connected.to.app.below.fill"); Spacer(); Text("\(displayCount) \(displayCount == 1 ? "display" : "displays")") }.font(.system(size: 11)).foregroundStyle(HubTheme.secondary)
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            HStack(spacing: 8) {
                Button { Task { await controller.open(project) } } label: { Label(controller.busy.contains(project.id) ? "Opening" : "Open", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(HubButtonStyle(kind: .primary, compact: true)).disabled(controller.active.contains(project.id))
                Button { if controller.hidden.contains(project.id) { controller.show(project) } else { controller.hide(project) } } label: { Label(controller.hidden.contains(project.id) ? "Show" : "Hide", systemImage: controller.hidden.contains(project.id) ? "eye" : "eye.slash").frame(maxWidth: .infinity) }.buttonStyle(HubButtonStyle(compact: true)).disabled(!controller.active.contains(project.id))
                Button { if project.resources.contains(where: { $0.isEnabled && $0.kind == .terminal }) { closing = project } else { Task { await controller.close(project) } } } label: { Label("Close", systemImage: "xmark").frame(maxWidth: .infinity) }.buttonStyle(HubButtonStyle(compact: true)).disabled(!controller.active.contains(project.id)).help("Save and close this project’s windows")
            }.disabled(!controller.busy.isEmpty)
        }.padding(18)
        .background(LinearGradient(colors: [HubTheme.raised.opacity(0.75), panel], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(accent.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(dropTarget == project.id.uuidString ? accent : .clear, lineWidth: 2))
        .modifier(ProjectCardMotion(busy: controller.busy.contains(project.id)))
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
