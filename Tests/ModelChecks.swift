import AppKit
import Foundation

@main struct ModelChecks {
    @MainActor static func main() throws {
        let screen = CGRect(x: -1920, y: 25, width: 1920, height: 1055)
        for placement in Placement.allCases {
            let rect = placement.rect(in: screen)
            precondition(screen.contains(rect), "Layout must stay within the display")
            precondition(rect.width > 0 && rect.height > 0)
        }
        let floating = Placement.floating.rect(in: screen)
        precondition(floating.width <= 720 && floating.height <= 520)
        precondition(floating.midX == screen.midX && floating.midY == screen.midY)
        let top = Placement.top.rect(in: screen)
        let bottom = Placement.bottom.rect(in: screen)
        precondition(top.maxY == bottom.minY && bottom.maxY == screen.maxY)
        let left = Placement.left.rect(in: screen)
        let right = Placement.right.rect(in: screen)
        precondition(left.maxX == right.minX && right.maxX == screen.maxX)
        let thirds = [Placement.leftThird, .centerThird, .rightThird].map { $0.rect(in: screen) }
        precondition(abs(thirds[0].maxX - thirds[1].minX) < 0.001)
        precondition(abs(thirds[1].maxX - thirds[2].minX) < 0.001)
        precondition(abs(thirds[2].maxX - screen.maxX) < 0.001)
        let rows = [Placement.topThird, .middleThird, .bottomThird].map { $0.rect(in: screen) }
        precondition(abs(rows[0].maxY - rows[1].minY) < 0.001)
        precondition(abs(rows[1].maxY - rows[2].minY) < 0.001)
        precondition(abs(rows[2].maxY - screen.maxY) < 0.001)
        precondition(abs(Placement.leftTwoThirds.rect(in: screen).maxX - thirds[2].minX) < 0.001)
        precondition(abs(Placement.bottomTwoThirds.rect(in: screen).minY - rows[0].maxY) < 0.001)
        let resource = Resource(kind: .terminal, name: "Server", target: "npm run dev", directory: "/tmp/project with spaces", monitor: 2, placement: .bottom)
        let project = Project(name: "Test", subtitle: "Workspace", resources: [resource])
        let data = try JSONEncoder().encode([project])
        let restored = try JSONDecoder().decode([Project].self, from: data)[0]
        precondition(restored.id == project.id && restored.resources[0].target == resource.target && restored.resources[0].placement == .bottom && restored.resources[0].monitor == 2)
        // Old project files have no archive, icon, or resource-enabled fields.
        var legacy = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        legacy[0].removeValue(forKey: "isArchived")
        legacy[0].removeValue(forKey: "icon")
        var oldResources = legacy[0]["resources"] as! [[String: Any]]
        oldResources[0].removeValue(forKey: "isEnabled")
        legacy[0]["resources"] = oldResources
        let migrated = try JSONDecoder().decode([Project].self, from: JSONSerialization.data(withJSONObject: legacy))[0]
        precondition(!migrated.isArchived && migrated.resources[0].isEnabled && Project.icons.contains(migrated.icon))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("projects.json")
        let store = ProjectStore(url: file)
        var first = project
        first.resources[0].isEnabled = false
        first.icon = "bolt.fill"
        let second = Project(name: "Second")
        let third = Project(name: "Third")
        precondition(store.save(first) && store.save(second) && store.save(third))
        store.archive(second)
        store.move(third, by: -1)
        precondition(store.projects.map(\.id) == [third.id, second.id, first.id])
        let loaded = ProjectStore(url: file)
        precondition(loaded.projects[1].isArchived && !loaded.projects[2].resources[0].isEnabled && loaded.projects[2].icon == "bolt.fill")
        loaded.archive(loaded.projects[1])
        precondition(!loaded.projects[1].isArchived)
        loaded.remove(third)
        precondition(ProjectStore(url: file).projects.count == 2)
        // Dragging moves directly to a slot, including filtered views and both directions.
        let reorderFile = directory.appendingPathComponent("order.json")
        let reorder = ProjectStore(url: reorderFile)
        let a = Project(name: "A"), b = Project(name: "B"), c = Project(name: "C"), d = Project(name: "D")
        [a, b, c, d].forEach { _ = reorder.save($0) }
        reorder.archive(b)
        precondition(reorder.moveProject(a.id, to: d.id))
        precondition(reorder.projects.map(\.id) == [c.id, b.id, d.id, a.id])
        precondition(reorder.moveProject(a.id, to: c.id))
        precondition(reorder.projects.map(\.id) == [a.id, b.id, c.id, d.id])
        precondition(!reorder.moveProject(a.id, to: b.id))
        precondition(!reorder.moveProject(UUID(), to: a.id))
        precondition(!reorder.moveProject(a.id, to: a.id))
        precondition(ProjectStore(url: reorderFile).projects.map(\.id) == [a.id, b.id, c.id, d.id])
        // Lock/wake refresh retains session state; only explicit Close ends activity.
        var sessions = WorkspaceSessions()
        sessions.opened(a.id)
        sessions.opened(c.id)
        sessions.hid(a.id)
        sessions.retain([a.id, c.id])
        precondition(sessions.active == [a.id, c.id] && sessions.hidden == [a.id])
        sessions.showed(a.id)
        precondition(sessions.active.contains(a.id) && sessions.hidden.isEmpty)
        sessions.hid(a.id)
        sessions.closed(a.id)
        precondition(!sessions.active.contains(a.id) && !sessions.hidden.contains(a.id))
        sessions.hid(d.id)
        precondition(!sessions.hidden.contains(d.id))
        sessions.retain([])
        precondition(sessions.active.isEmpty)
        // A failed write must not change the in-memory list or erase a damaged file.
        let corrupt = directory.appendingPathComponent("broken.json")
        try Data("broken".utf8).write(to: corrupt)
        let blocked = ProjectStore(url: corrupt)
        precondition(!blocked.save(first) && blocked.projects.isEmpty)
        let original = try String(contentsOf: corrupt, encoding: .utf8)
        precondition(original == "broken")
        let unwritable = ProjectStore(url: directory)
        precondition(!unwritable.save(first) && unwritable.projects.isEmpty)
        print("Passed: thirds layouts, drag reorder in both directions, session lock/wake lifecycle, persistence, migration, archive/restore, resource toggles, icons, deletion, and failed-save protection.")
    }
}
