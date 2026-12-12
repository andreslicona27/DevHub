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
        precondition(sessions.cycleTarget(projects: [a, b, c, d], current: a.id, forward: true) == c.id)
        precondition(sessions.cycleTarget(projects: [a, b, c, d], current: a.id, forward: false) == c.id)
        precondition(sessions.cycleTarget(projects: [a, b, c, d], current: c.id, forward: true) == a.id)
        precondition(sessions.cycleTarget(projects: [b, d], current: nil, forward: true) == nil)
        precondition(sessions.cycleTarget(projects: [a, b], current: a.id, forward: true) == a.id)
        precondition(sessions.cycleTarget(projects: [a, b, c], current: nil, forward: false) == c.id)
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
        // Captured layouts use normalized monitor coordinates and survive resolution changes.
        let capturedRect = CGRect(x: screen.minX + 120, y: screen.minY + 80, width: 900, height: 600)
        let layout = SavedWindowLayout(rect: capturedRect, screen: screen)
        precondition(layout.isValid && layout.rect(in: screen) == capturedRect)
        let doubledScreen = CGRect(x: 0, y: 0, width: screen.width * 2, height: screen.height * 2)
        let doubled = layout.rect(in: doubledScreen)
        precondition(abs(doubled.width - 1800) < 0.001 && abs(doubled.minX - 240) < 0.001)
        var capturedProject = first
        capturedProject.resources[0].savedLayout = layout
        let backup = ProjectBackup(projects: [capturedProject, second])
        let backupData = try backup.data()
        let decoded = try ProjectBackup.read(backupData)
        precondition(decoded.projects[0].resources[0].savedLayout == layout)
        let legacyBackup = try ProjectBackup.read(data)
        precondition(legacyBackup.projects.count == 1)
        let beforeImport = store.projects.count
        precondition(store.importCopies(decoded))
        precondition(store.projects.count == beforeImport + 2)
        let copies = Array(store.projects.suffix(2))
        precondition(copies[0].id != capturedProject.id && copies[0].resources[0].id != capturedProject.resources[0].id)
        precondition(copies[0].name != first.name && copies[0].resources[0].savedLayout == layout)
        precondition(Set(store.projects.map(\.id)).count == store.projects.count)
        precondition(Set(store.projects.map(\.name)).count == store.projects.count)
        func rejectsBackup(_ data: Data) {
            do { _ = try ProjectBackup.read(data); preconditionFailure("Invalid backup must be rejected") } catch {}
        }
        rejectsBackup(Data("not a backup".utf8))
        var future = backup
        future.formatVersion = 99
        rejectsBackup(try future.data())
        rejectsBackup(try ProjectBackup(projects: [first, first]).data())
        rejectsBackup(Data(repeating: 32, count: 10_000_001))
        let defaultShortcut = ShortcutBinding()
        precondition(defaultShortcut.isValid && defaultShortcut.label == "⌃⌘A")
        var invalidShortcut = defaultShortcut
        invalidShortcut.command = false; invalidShortcut.control = false
        precondition(!invalidShortcut.isValid)
        invalidShortcut.command = true; invalidShortcut.keyCode = 999
        precondition(!invalidShortcut.isValid)
        let restoredShortcut = try JSONDecoder().decode(ShortcutBinding.self, from: JSONEncoder().encode(defaultShortcut))
        precondition(restoredShortcut == defaultShortcut)
        let backupStore = ProjectStore(url: directory.appendingPathComponent("automatic/projects.json"))
        var changing = Project(name: "First version")
        precondition(backupStore.save(changing))
        for number in 0..<14 { changing.name = "Version \(number)"; precondition(backupStore.save(changing)) }
        precondition(backupStore.automaticBackups.count == 10)
        let newestBackup = try ProjectBackup.read(Data(contentsOf: backupStore.automaticBackups[0]))
        precondition(newestBackup.projects[0].name == "Version 12")
        let backupsBeforeNoChange = backupStore.automaticBackups
        precondition(backupStore.save(changing) && backupStore.automaticBackups == backupsBeforeNoChange)
        let receipt = WindowReceipt(pid: 123, launchedAt: Date(timeIntervalSince1970: 123), identifier: "window-id", title: "Project", windowID: 77)
        let journal = SessionJournal(active: [a.id], hidden: [a.id], resources: [ResourceReceipt(projectID: a.id, resourceID: first.resources[0].id, windows: [receipt], tty: "/dev/ttys999", token: "unique-token")])
        let roundTrip = try JSONDecoder().decode(SessionJournal.self, from: JSONEncoder().encode(journal))
        precondition(roundTrip.active == [a.id] && roundTrip.hidden == [a.id] && roundTrip.resources[0].windows[0].launchedAt == receipt.launchedAt && roundTrip.resources[0].token == "unique-token" && roundTrip.resources[0].windows[0].windowID == 77)
        precondition(ResourceReport(state: .failed, detail: "Test").canRetry)
        precondition(!ResourceReport(state: .untracked, detail: "Test").canRetry)
        precondition(!ResourceReport(state: .ready, detail: "Test").canRetry)
        let duplicateStore = ProjectStore(url: directory.appendingPathComponent("duplicates.json"))
        precondition(duplicateStore.save(capturedProject))
        let copy = duplicateStore.duplicate(capturedProject)!
        let secondCopy = duplicateStore.duplicate(capturedProject)!
        precondition(copy.id != capturedProject.id && copy.resources[0].id != capturedProject.resources[0].id)
        precondition(copy.resources[0].savedLayout == layout && copy.name != secondCopy.name)
        precondition(!copy.isArchived)
        var invalid = Resource(kind: .terminal, name: "Command", target: "", directory: directory.path)
        precondition(invalid.preflightProblem() != nil)
        invalid.target = "echo test"
        precondition(invalid.preflightProblem() == nil)
        invalid.directory = directory.appendingPathComponent("missing").path
        precondition(invalid.preflightProblem() != nil)
        invalid.isEnabled = false
        precondition(invalid.preflightProblem() == nil)
        let invalidURL = Resource(kind: .website, name: "Web", target: "wrong://example")
        precondition(invalidURL.preflightProblem() != nil)
        let validURL = Resource(kind: .website, name: "Web", target: "https://example.com")
        precondition(validURL.preflightProblem() == nil)
        let folderProject = Project(name: "Folders", resources: [Resource(kind: .terminal, name: "Server", target: "echo test", directory: directory.path)])
        precondition(folderProject.folderURLs.map(\.path) == [directory.path])
        // A failed write must not change the in-memory list or erase a damaged file.
        let corrupt = directory.appendingPathComponent("broken.json")
        try Data("broken".utf8).write(to: corrupt)
        let blocked = ProjectStore(url: corrupt)
        precondition(!blocked.save(first) && blocked.projects.isEmpty)
        let original = try String(contentsOf: corrupt, encoding: .utf8)
        precondition(original == "broken")
        let unwritable = ProjectStore(url: directory)
        precondition(!unwritable.save(first) && unwritable.projects.isEmpty)
        print("Passed: project duplication, preflight validation, project folders, automatic backup retention, session journal, safe retry eligibility, captured layouts, backup round trip/import copies/invalid-file rejection, shortcut validation, thirds layouts, drag reorder in both directions, session lock/wake lifecycle, persistence, migration, archive/restore, resource toggles, icons, deletion, and failed-save protection.")
    }
}
