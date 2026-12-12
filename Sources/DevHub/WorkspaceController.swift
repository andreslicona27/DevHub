import AppKit
import ApplicationServices
import Darwin

@MainActor final class WorkspaceController: ObservableObject {
    @Published private var sessions = WorkspaceSessions()
    var active: Set<UUID> { sessions.active }
    var hidden: Set<UUID> { sessions.hidden }
    @Published var busy: Set<UUID> = []
    @Published var message: String?
    @Published var switcherRequested = false
    @Published var screens = NSScreen.screens
    @Published private(set) var reports: [UUID: [UUID: ResourceReport]] = [:]
    private var recovered = false
    private var lastJournal = SessionJournal()
    private let journalURL: URL
    private struct TerminalSession { let tty: String; let token: String; let resourceID: UUID }
    private var terminalTTYs: [UUID: [TerminalSession]] = [:]
    private var resourceWindows: [UUID: [UUID: [AXUIElement]]] = [:]
    private var owned: [UUID: [AXUIElement]] = [:]
    private var currentProjectID: UUID?
    init(journalURL: URL? = nil) {
        self.journalURL = journalURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DevHub/sessions.json")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveJournal() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.screens = NSScreen.screens }
        }
    }
    private func attribute(_ window: AXUIElement, _ key: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, key as CFString, &value) == .success else { return "" }
        return value as? String ?? ""
    }
    private func windowNumber(_ window: AXUIElement, pid: pid_t) -> UInt32? {
        var number: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, "AXWindowNumber" as CFString, &number) == .success, let number = number as? NSNumber { return number.uint32Value }
        var position: CFTypeRef?; var dimensions: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &dimensions) == .success,
              let position, let dimensions, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(dimensions) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero; var size = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let matches = list.filter { item in
            guard (item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (item[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return abs(frame.minX - point.x) < 1 && abs(frame.minY - point.y) < 1 && abs(frame.width - size.width) < 1 && abs(frame.height - size.height) < 1
        }
        guard matches.count == 1 else { return nil }
        return (matches[0][kCGWindowNumber as String] as? NSNumber)?.uint32Value
    }
    private func saveJournal() {
        guard recovered else { return }
        var journal = SessionJournal(active: active, hidden: hidden)
        for (projectID, resources) in resourceWindows {
            for (resourceID, windows) in resources {
                let receipts: [WindowReceipt] = windows.compactMap { window in
                    var pid: pid_t = 0
                    guard AXUIElementGetPid(window, &pid) == .success, let app = NSRunningApplication(processIdentifier: pid), let date = app.launchDate else { return nil }
                    let identifier = attribute(window, "AXIdentifier")
                    let title = attribute(window, kAXTitleAttribute)
                    if identifier.isEmpty && title.isEmpty, let previous = lastJournal.resources.first(where: { $0.projectID == projectID && $0.resourceID == resourceID })?.windows.first(where: { $0.pid == pid && $0.launchedAt == date }) { return previous }
                    return WindowReceipt(pid: pid, launchedAt: date, identifier: identifier, title: title, windowID: windowNumber(window, pid: pid))
                }
                let terminal = terminalTTYs[projectID]?.first { $0.resourceID == resourceID }
                journal.resources.append(ResourceReceipt(projectID: projectID, resourceID: resourceID, windows: receipts, tty: terminal?.tty, token: terminal?.token))
            }
        }
        do {
            try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: journalURL, options: .atomic)
            lastJournal = journal
        } catch { message = "Session tracking could not be saved. Check free disk space and DevHub's Application Support folder before quitting the app." }
    }
    func recoverSessions(_ projects: [Project]) {
        guard !recovered, trusted else { return }
        recovered = true
        guard FileManager.default.fileExists(atPath: journalURL.path) else { return }
        guard let data = try? Data(contentsOf: journalURL), let journal = try? JSONDecoder().decode(SessionJournal.self, from: data) else {
            message = "Previous session tracking could not be read. Existing windows were left untouched. Your project configurations are still available."
            return
        }
        lastJournal = journal
        for id in journal.active where projects.contains(where: { $0.id == id }) {
            sessions.opened(id)
            if journal.hidden.contains(id) { sessions.hid(id) }
        }
        var claimed: [AXUIElement] = []
        for receipt in journal.resources {
            guard active.contains(receipt.projectID), projects.contains(where: { $0.id == receipt.projectID && $0.resources.contains(where: { $0.id == receipt.resourceID }) }) else { continue }
            var matches: [AXUIElement] = []
            for saved in receipt.windows {
                guard let app = NSRunningApplication(processIdentifier: saved.pid), app.launchDate == saved.launchedAt else { continue }
                let candidates = windows(app).filter { candidate in
                    guard !claimed.contains(where: { CFEqual($0, candidate) }) else { return false }
                    if let token = receipt.token { return attribute(candidate, kAXTitleAttribute).contains(token) }
                    guard let savedID = saved.windowID else { return false }
                    return windowNumber(candidate, pid: saved.pid) == savedID
                }
                if candidates.count == 1 { matches.append(candidates[0]); claimed.append(candidates[0]) }
            }
            resourceWindows[receipt.projectID, default: [:]][receipt.resourceID] = matches
            owned[receipt.projectID, default: []].append(contentsOf: matches)
            if let tty = receipt.tty, let token = receipt.token { terminalTTYs[receipt.projectID, default: []].append(TerminalSession(tty: tty, token: token, resourceID: receipt.resourceID)) }
            reports[receipt.projectID, default: [:]][receipt.resourceID] = ResourceReport(state: matches.isEmpty ? .untracked : .ready, detail: matches.isEmpty ? "Could not identify the previous window confidently. It was left untouched. Close it directly before ending this session." : "Reconnected to the existing window after restarting DevHub.")
        }
    }
    var trusted: Bool { AXIsProcessTrusted() }
    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if !trusted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    private func windows(_ app: NSRunningApplication) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
    private func isOpen(_ window: AXUIElement) -> Bool {
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &role) == .success
    }
    @discardableResult private func liveWindows(_ project: Project) -> [AXUIElement] {
        let live = (owned[project.id] ?? []).filter { window in
            var pid: pid_t = 0
            // Screen lock and wake can temporarily make AX unavailable. Keep handles
            // unless the owning process exited or macOS explicitly invalidated them.
            if AXUIElementGetPid(window, &pid) == .success,
               NSRunningApplication(processIdentifier: pid)?.isTerminated != false { return false }
            var role: CFTypeRef?
            return AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &role) != .invalidUIElement
        }
        owned[project.id] = live
        return live
    }
    func refreshActiveProjects(_ projects: [Project], prune: Bool = true) {
        recoverSessions(projects)
        // Activity ends only through Close, never because the screen locked.
        if prune { sessions.retain(Set(projects.map(\.id))) }
        guard trusted else { return }
        for project in projects where active.contains(project.id) {
            let windows = managedWindows(project)
            for resource in project.resources where resource.isEnabled && reports[project.id]?[resource.id]?.state == .ready {
                let tracked = resourceWindows[project.id]?[resource.id] ?? []
                if !tracked.isEmpty && !tracked.contains(where: { candidate in windows.contains { CFEqual($0, candidate) } }) {
                    reports[project.id, default: [:]][resource.id] = ResourceReport(state: .closed, detail: "The tracked window was closed. Retry opens only this resource.")
                }
            }
            guard !windows.isEmpty else { continue }
            var hasHidden = false
            var allReadable = true
            for window in windows {
                var minimized: CFTypeRef?
                var pid: pid_t = 0
                if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) != .success { allReadable = false; continue }
                if (minimized as? Bool) == true { hasHidden = true }
                if AXUIElementGetPid(window, &pid) == .success, NSRunningApplication(processIdentifier: pid)?.isHidden == true { hasHidden = true }
            }
            if hasHidden { sessions.hid(project.id) }
            else if allReadable { sessions.showed(project.id) }
        }
    }
    private func managedWindows(_ project: Project) -> [AXUIElement] {
        let live = liveWindows(project)
        return project.resources.filter(\.isEnabled).flatMap { resource in
            (resourceWindows[project.id]?[resource.id] ?? []).filter { candidate in live.contains { CFEqual($0, candidate) } }
        }
    }
    private func restore(_ window: AXUIElement) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let wasHidden = app.isHidden
        if wasHidden { app.unhide() }
        var minimized: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
        guard result == .success else { return false }
        let wasMinimized = (minimized as? Bool) == true
        // Leave already visible windows in place, without changing focus or layout.
        guard wasMinimized || wasHidden else { return true }
        if wasMinimized && AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) != .success { return false }
        app.activate(options: [])
        return AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
    }
    private func explanation(_ error: Error) -> String {
        let value = error as NSError
        if value.domain == "DevHub" { return value.localizedDescription }
        if value.domain == "DevHub.Automation" {
            return "macOS could not complete the app automation. In System Settings → Privacy & Security → Automation, allow DevHub to control Safari or Terminal, then try again. If a dialog is open in that app, finish it first."
        }
        return "This resource could not be opened. Check that its application is installed, its file or folder still exists, and its link is valid. Try opening it directly, then retry in DevHub."
    }
    private func appWindows(_ url: URL?) -> [AXUIElement] {
        guard let url else { return [] }
        return NSWorkspace.shared.runningApplications
            .filter { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
            .flatMap { windows($0) }
    }
    private func quote(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    private func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    @discardableResult private func script(_ source: String) throws -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { throw NSError(domain: "DevHub.Automation", code: (error[NSAppleScript.errorNumber] as? Int) ?? 1) }
        return result
    }
    func open(_ project: Project, retryResource: UUID? = nil) async {
        guard busy.isEmpty else { message = "Wait for the current workspace operation to finish."; return }
        guard !active.contains(project.id) || retryResource != nil else { message = "This project is already active. Use Show to restore hidden windows, or Save & close before opening a new session."; return }
        guard trusted else {
            message = "macOS has not granted window control to this copy of DevHub. Move this app to Applications and quit any other copies. In System Settings → Privacy & Security → Accessibility, remove the existing DevHub entry with the minus button, add DevHub from Applications, and enable it. Then quit and reopen DevHub. Current app: \(Bundle.main.bundleURL.path)"
            return
        }
        guard project.resources.contains(where: \.isEnabled) else { message = "This project has no active resources. Edit the project and check Active beside a resource before opening it."; return }
        let requested = project.resources.filter { $0.isEnabled && (retryResource == nil || $0.id == retryResource) }
        let problems = requested.compactMap { resource -> String? in
            guard let problem = resource.preflightProblem() else { return nil }
            reports[project.id, default: [:]][resource.id] = ResourceReport(state: .failed, detail: problem)
            return "\(resource.name): \(problem)"
        }
        guard problems.isEmpty else { message = "Nothing was launched. Fix these resource settings first:\n\n" + problems.joined(separator: "\n"); return }
        let live = liveWindows(project)
        busy.insert(project.id)
        defer { busy.remove(project.id); saveJournal() }
        var tracked = live
        var launched = false
        var failures: [String] = []
        for resource in project.resources where resource.isEnabled && (retryResource == nil || resource.id == retryResource) {
            let remaining = (resourceWindows[project.id]?[resource.id] ?? []).filter { candidate in
                live.contains { CFEqual($0, candidate) }
            }
            resourceWindows[project.id, default: [:]][resource.id] = remaining
            if !remaining.isEmpty {
                for window in remaining {
                    if !restore(window) { failures.append("\(resource.name): the window could not be shown. Finish any open dialog in the app, check Accessibility permission, then press Open again.") }
                }
                continue
            }
            if retryResource != nil && reports[project.id]?[resource.id]?.canRetry != true { continue }
            reports[project.id, default: [:]][resource.id] = ResourceReport(state: .opening, detail: "Opening resource…")
            terminalTTYs[project.id]?.removeAll { $0.resourceID == resource.id }
            let expectedApp: URL?
            switch resource.kind {
            case .terminal: expectedApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
            case .application: expectedApp = URL(fileURLWithPath: resource.appPath)
            case .website:
                if !resource.appPath.isEmpty { expectedApp = URL(fileURLWithPath: resource.appPath) }
                else if let url = URL(string: resource.target), ["http", "https"].contains(url.scheme ?? "") { expectedApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") }
                else if let url = URL(string: resource.target) { expectedApp = NSWorkspace.shared.urlForApplication(toOpen: url) }
                else { expectedApp = nil }
            }
            let before = appWindows(expectedApp)
            do {
                switch resource.kind {
                case .terminal:
                    if !resource.directory.isEmpty {
                        var isDirectory: ObjCBool = false
                        guard FileManager.default.fileExists(atPath: resource.directory, isDirectory: &isDirectory), isDirectory.boolValue else { throw failure("The working folder is missing. Edit this resource and choose an existing folder.") }
                    }
                    guard !resource.target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw failure("No command is configured. Edit this resource and enter the command to run.") }
                    let command = (resource.directory.isEmpty ? "" : "cd " + shellQuote(resource.directory) + " && ") + resource.target
                    let token = "DevHub · \(project.name) · \(UUID().uuidString)"
                    let result = try script("tell application \"Terminal\"\nactivate\nset projectTab to do script \(quote(command))\nset custom title of projectTab to \(quote(token))\nreturn tty of projectTab\nend tell")
                    if let tty = result?.stringValue { terminalTTYs[project.id, default: []].append(TerminalSession(tty: tty, token: token, resourceID: resource.id)) }
                case .website:
                    guard let url = URL(string: resource.target), ["https", "http", "notion", "spotify"].contains(url.scheme?.lowercased() ?? ""), (!["https", "http"].contains(url.scheme?.lowercased() ?? "") || url.host?.isEmpty == false) else { throw failure("Enter a valid http, https, notion, or spotify URL") }
                    if resource.appPath.isEmpty && ["https", "http"].contains(url.scheme ?? "") {
                        try script("tell application \"Safari\"\nmake new document with properties {URL:\(quote(url.absoluteString))}\nactivate\nend tell")
                    } else if !resource.appPath.isEmpty {
                        let config = NSWorkspace.OpenConfiguration()
                        _ = try await NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: resource.appPath), configuration: config)
                    } else { if !NSWorkspace.shared.open(url) { throw failure("No application can open this URL") } }
                case .application:
                    guard FileManager.default.fileExists(atPath: resource.appPath) else { throw failure("Choose an installed application") }
                    let config = NSWorkspace.OpenConfiguration()
                    if resource.target.isEmpty { _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: resource.appPath), configuration: config) }
                    else {
                        guard FileManager.default.fileExists(atPath: resource.target) else { throw failure("The file or project folder does not exist") }
                        _ = try await NSWorkspace.shared.open([URL(fileURLWithPath: resource.target)], withApplicationAt: URL(fileURLWithPath: resource.appPath), configuration: config)
                    }
                }
                launched = true
                var added: [AXUIElement] = []
                for attempt in 0..<60 {
                    if attempt > 0 { try await Task.sleep(for: .milliseconds(50)) }
                    added = appWindows(expectedApp)
                        .filter { candidate in !before.contains { CFEqual($0, candidate) } }
                    if !added.isEmpty { break }
                }
                if added.isEmpty { failures.append("\(resource.name): opened, but no new controllable window appeared. The app may have reused an existing window.") }
                reports[project.id, default: [:]][resource.id] = ResourceReport(state: added.isEmpty ? .untracked : .ready, detail: added.isEmpty ? "The app opened without a new trackable window. Check it directly; retry is disabled to avoid duplicate launches." : "Window opened and tracked.")
                resourceWindows[project.id, default: [:]][resource.id] = added
                for window in added {
                    if !tracked.contains(where: { CFEqual($0, window) }) { tracked.append(window) }
                    if !place(window, resource: resource) {
                        reports[project.id, default: [:]][resource.id] = ResourceReport(state: .ready, detail: "The window is open, but its position could not be applied. Arrange it manually or check Accessibility permission.")
                        failures.append("\(resource.name): this window could not be resized or moved.")
                    }
                }
                owned[project.id] = tracked
                sessions.opened(project.id)
                saveJournal()
            } catch {
                let detail = explanation(error)
                let appeared = appWindows(expectedApp).filter { candidate in !before.contains { CFEqual($0, candidate) } }
                resourceWindows[project.id, default: [:]][resource.id] = appeared
                tracked.append(contentsOf: appeared)
                reports[project.id, default: [:]][resource.id] = ResourceReport(state: appeared.isEmpty ? .failed : .untracked, detail: detail)
                if !appeared.isEmpty { launched = true }
                failures.append("\(resource.name): \(detail)")
            }
        }
        owned[project.id] = tracked
        if launched || !tracked.isEmpty { sessions.opened(project.id); currentProjectID = project.id }
        if !failures.isEmpty { message = failures.joined(separator: "\n\n") }
    }
    func performShortcut(_ action: String, projects: [Project]) async {
        if action == "switcher" { switcherRequested = true; NSApp.activate(ignoringOtherApps: true); return }
        guard busy.isEmpty else { message = "A workspace operation is still running. Try the shortcut again when it finishes."; return }
        let available = projects.filter { active.contains($0.id) }
        let current = available.first { $0.id == currentProjectID } ?? available.first { active.contains($0.id) }
        if action == "toggle" {
            guard let current else { message = "Open a project before using Hide / Show current project."; return }
            if hidden.contains(current.id) { show(current) } else { hide(current) }
            return
        }
        guard action == "next" || action == "previous" else { return }
        guard let id = sessions.cycleTarget(projects: projects, current: current?.id, forward: action == "next"),
              let target = available.first(where: { $0.id == id }) else {
            message = "Open a project first. These shortcuts only cycle between projects that are already open."
            return
        }
        guard trusted else { message = "Enable DevHub in System Settings → Privacy & Security → Accessibility before switching project windows."; return }
        if current?.id != target.id, let current, active.contains(current.id), !hidden.contains(current.id) {
            // Do not open a second workspace over windows that failed to hide.
            guard hide(current) else { return }
        }
        show(target)
    }

    func openProjectFolder(_ folder: URL) {
        if !NSWorkspace.shared.open(folder) { message = "The project folder could not be opened. Check that it still exists and that you have permission to access it." }
    }
    func switchToOpenProject(_ target: Project, projects: [Project]) {
        guard busy.isEmpty, active.contains(target.id) else { return }
        if let current = projects.first(where: { $0.id == currentProjectID }), current.id != target.id, !hidden.contains(current.id) {
            guard hide(current) else { return }
        }
        show(target)
    }
    func openResource(_ resource: Resource, project: Project) async {
        guard resource.isEnabled, reports[project.id]?[resource.id]?.state != .untracked else { return }
        if reports[project.id]?[resource.id] == nil { reports[project.id, default: [:]][resource.id] = ResourceReport(state: .closed, detail: "Not opened yet.") }
        await open(project, retryResource: resource.id)
    }
    func hideResource(_ resource: Resource, project: Project) {
        var subset = project; subset.resources = [resource]
        hide(subset)
        refreshActiveProjects([project], prune: false)
    }
    func showResource(_ resource: Resource, project: Project) {
        var subset = project; subset.resources = [resource]
        show(subset)
        refreshActiveProjects([project], prune: false)
    }
    func closeResource(_ resource: Resource, project: Project) async {
        var subset = project; subset.resources = [resource]
        await close(subset, resourceOnly: true)
        refreshActiveProjects([project], prune: false)
    }
    func captureLayout(_ project: Project, store: ProjectStore) {
        guard busy.isEmpty else { message = "Wait until the workspace operation finishes before capturing a layout."; return }
        guard trusted, !screens.isEmpty else { message = "Connect a display and enable DevHub’s Accessibility permission before capturing a layout."; return }
        guard var updated = store.projects.first(where: { $0.id == project.id }) else { return }
        let live = liveWindows(project)
        var captured = 0
        var skipped: [String] = []
        let displayFrames = screens.map { screen in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: screens[0].frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        }
        for index in updated.resources.indices where updated.resources[index].isEnabled {
            let resource = updated.resources[index]
            let candidates = (resourceWindows[project.id]?[resource.id] ?? []).filter { candidate in live.contains { CFEqual($0, candidate) } }
            guard candidates.count == 1, let window = candidates.first else { skipped.append(resource.name); continue }
            var position: CFTypeRef?; var sizeValue: CFTypeRef?; var minimized: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
            guard (minimized as? Bool) == false,
                  AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
                  AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
                  let position, let sizeValue, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { skipped.append(resource.name); continue }
            var point = CGPoint.zero; var size = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(sizeValue as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { skipped.append(resource.name); continue }
            let rect = CGRect(origin: point, size: size)
            func area(_ frame: CGRect) -> CGFloat { let overlap = rect.intersection(frame); return overlap.isNull ? 0 : overlap.width * overlap.height }
            guard let monitor = displayFrames.indices.max(by: { area(displayFrames[$0]) < area(displayFrames[$1]) }), area(displayFrames[monitor]) > 0 else { skipped.append(resource.name); continue }
            let layout = SavedWindowLayout(rect: rect, screen: displayFrames[monitor])
            guard layout.isValid else { skipped.append(resource.name); continue }
            updated.resources[index].monitor = monitor
            updated.resources[index].savedLayout = layout
            captured += 1
        }
        guard captured > 0 else { message = "No layout could be captured. Show this project's windows first. Each active resource needs exactly one window opened and tracked by DevHub."; return }
        guard store.save(updated) else { return }
        message = "Captured and saved \(captured) window positions for \(updated.name). They will be used next time you open the project."
        if !skipped.isEmpty { message = (message ?? "") + " Unchanged: \(skipped.joined(separator: ", ")). Show their windows or use one window per resource, then capture again." }
    }

    private func failure(_ text: String) -> NSError { NSError(domain: "DevHub", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
    private func place(_ window: AXUIElement, resource: Resource) -> Bool {
        guard !screens.isEmpty else { return false }
        let screen = screens.indices.contains(resource.monitor) ? screens[resource.monitor] : screens[0]
        let primaryHeight = screens[0].frame.maxY
        let f = screen.visibleFrame
        let axFrame = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        let rect = resource.savedLayout?.rect(in: axFrame) ?? resource.placement.rect(in: axFrame)
        var point = rect.origin; var size = rect.size
        guard let p = AXValueCreate(.cgPoint, &point), let s = AXValueCreate(.cgSize, &size) else { return false }
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        let a = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
        let b = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        return a == .success && b == .success
    }
    // Use the application's own Save command; Save As and conflict dialogs remain interactive.
    private func requestSave(_ window: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier != "com.apple.Terminal" else { return }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        let app = AXUIElementCreateApplication(pid)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success, let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return }
        func findSave(_ element: AXUIElement, depth: Int) -> Bool {
            guard depth < 5 else { return false }
            var key: CFTypeRef?; var modifiers: CFTypeRef?; var enabled: CFTypeRef?
            AXUIElementCopyAttributeValue(element, "AXMenuItemCmdChar" as CFString, &key)
            AXUIElementCopyAttributeValue(element, "AXMenuItemCmdModifiers" as CFString, &modifiers)
            AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enabled)
            if (key as? String)?.lowercased() == "s", (modifiers as? NSNumber)?.intValue == 0, (enabled as? Bool) == true {
                return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
            }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
            for child in children as? [AXUIElement] ?? [] { if findSave(child, depth: depth + 1) { return true } }
            return false
        }
        _ = findSave(bar as! AXUIElement, depth: 0)
    }
    private func canSave(_ window: AXUIElement, project: Project) -> Bool {
        project.resources.filter { $0.isEnabled && $0.kind == .application }.contains { resource in
            (resourceWindows[project.id]?[resource.id] ?? []).contains { CFEqual($0, window) }
        }
    }
    func save(_ project: Project) {
        guard busy.isEmpty else { return }
        for window in managedWindows(project) where canSave(window, project: project) { requestSave(window) }
    }
    func show(_ project: Project) {
        guard busy.isEmpty, active.contains(project.id) else { return }
        guard trusted else { message = "Window control is unavailable. Unlock your Mac and check DevHub’s Accessibility permission, then try Show again."; return }
        let windows = managedWindows(project)
        var failed = false
        for window in windows { if !restore(window) { failed = true } }
        if failed || windows.isEmpty {
            message = "Some project windows could not be shown. Unlock your Mac, finish any open app dialogs, and try Show again. If you closed the windows manually, use Save & close to end this session before opening it again."
        } else { sessions.showed(project.id); currentProjectID = project.id }
        saveJournal()
    }
    @discardableResult func hide(_ project: Project) -> Bool {
        guard busy.isEmpty, active.contains(project.id) else { return false }
        guard trusted else { message = "Window control is unavailable. Unlock your Mac and check DevHub’s Accessibility permission, then try Hide again."; return false }
        let windows = managedWindows(project)
        var failed = false
        var didHide = false
        for window in windows {
            if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) != .success { failed = true } else { didHide = true }
        }
        if didHide { sessions.hid(project.id); currentProjectID = project.id }
        if windows.isEmpty { message = "No controllable project windows are available. Use Save & close to end this session if the windows were closed manually." }
        if failed { message = "Some windows could not be hidden. Finish any open dialogs in those apps and check DevHub’s Accessibility permission, then try Hide again." }
        saveJournal()
        return !failed && !windows.isEmpty
    }
    private func stopForegroundProcess(tty: String) throws {
        // macOS does not allow tcgetpgrp on another process's controlling terminal.
        // ps marks foreground jobs with + and limits this query to the verified TTY.
        guard tty.hasPrefix("/dev/tty") else { throw failure("Invalid terminal device") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-t", URL(fileURLWithPath: tty).lastPathComponent, "-o", "pgid=,stat="]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return } // Session may already have exited.
        let groups = Set((String(data: data, encoding: .utf8) ?? "").split(separator: "\n").compactMap { line -> pid_t? in
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            guard fields.count == 2, fields[1].contains("+"), let group = Int32(fields[0]), group > 1, group != getpgrp() else { return nil }
            return group
        })
        for group in groups {
            if Darwin.kill(-group, SIGTERM) != 0 && errno != ESRCH { throw failure("The terminal command could not be stopped. Open its Terminal window and stop the command there before closing it.") }
        }
    }
    func close(_ project: Project, resourceOnly: Bool = false) async {
        guard busy.isEmpty else { return }
        guard trusted else { message = "Window control is unavailable. Unlock your Mac and check DevHub’s Accessibility permission before closing this project."; return }
        busy.insert(project.id)
        defer { busy.remove(project.id); saveJournal() }
        let live = managedWindows(project)
        var failures: [String] = []
        // Only target terminal sessions created by this project, never unrelated terminals.
        for session in terminalTTYs[project.id] ?? [] where project.resources.contains(where: { $0.id == session.resourceID && $0.isEnabled }) {
            let tty = session.tty
            do {
                let tabCount = try script("tell application \"Terminal\"\nrepeat with w in windows\nrepeat with t in tabs of w\nif tty of t is \(quote(tty)) and custom title of t is \(quote(session.token)) then return count of tabs of w\nend repeat\nend repeat\nreturn 0\nend tell")?.int32Value ?? 0
                if tabCount == 0 { continue }
                guard tabCount == 1 else {
                    failures.append("A terminal session is unavailable or shares a window with other tabs. It was left untouched; move it to its own window and try Close again.")
                    continue
                }
                try stopForegroundProcess(tty: tty)
                try? await Task.sleep(for: .milliseconds(100))
                let closed = try script("tell application \"Terminal\"\nrepeat with w in windows\nrepeat with t in tabs of w\nif tty of t is \(quote(tty)) and custom title of t is \(quote(session.token)) then\nif (count of tabs of w) is 1 then\nset previousCleanCommands to clean commands of t\nset clean commands of t to (previousCleanCommands & processes of t)\ntry\nclose w saving no\non error errorText number errorNumber\ntry\nset clean commands of t to previousCleanCommands\nend try\nerror errorText number errorNumber\nend try\nreturn true\nelse\nreturn false\nend if\nend if\nend repeat\nend repeat\nreturn true\nend tell")?.booleanValue == true
                if !closed { failures.append("A project terminal now shares a window with other tabs. Its command was stopped; close that tab manually to keep your other tabs open.") }
            } catch { failures.append("Terminal: \(explanation(error))") }
        }
        for window in live where isOpen(window) {
            var pid: pid_t = 0
            AXUIElementGetPid(window, &pid)
            if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.Terminal" { continue }
            if canSave(window, project: project) { requestSave(window) }
            // Give the app a chance to present Save As or another save dialog before closing.
            try? await Task.sleep(for: .milliseconds(150))
            var sheets: CFTypeRef?
            AXUIElementCopyAttributeValue(window, "AXSheets" as CFString, &sheets)
            if !(sheets as? [AXUIElement] ?? []).isEmpty { continue }
            var button: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success, let button, CFGetTypeID(button) == AXUIElementGetTypeID() {
                if AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) != .success { failures.append("A window could not be closed. Finish any save prompt or open dialog in that app, then try again.") }
            } else if isOpen(window) {
                failures.append("An app does not offer a controllable close button. Close its project window directly in that app.")
            }
        }
        try? await Task.sleep(for: .milliseconds(300))
        let remaining = liveWindows(project)
        let selectedIDs = Set(project.resources.map(\.id))
        let otherResourceStillOpen = resourceOnly && reports[project.id, default: [:]].contains { key, report in
            !selectedIDs.contains(key) && [.ready, .untracked, .opening].contains(report.state)
        }
        if remaining.isEmpty && failures.isEmpty && !otherResourceStillOpen {
            sessions.closed(project.id)
            for resource in project.resources where resource.isEnabled { reports[project.id, default: [:]][resource.id] = ResourceReport(state: .closed, detail: "Session closed.") }
            if currentProjectID == project.id { currentProjectID = nil }
            terminalTTYs.removeValue(forKey: project.id)
            resourceWindows.removeValue(forKey: project.id)
            if live.isEmpty { message = "The DevHub session has ended. Any windows the app could not track may still be open; close those directly in their apps." }
        } else if resourceOnly && managedWindows(project).isEmpty && failures.isEmpty {
            for resource in project.resources { reports[project.id, default: [:]][resource.id] = ResourceReport(state: .closed, detail: "Resource closed.") }
        } else if failures.isEmpty {
            message = "Some project windows are still open. Finish their save or close dialogs, then press Save & close again. Inactive resources are left untouched; re-enable them to close their windows through DevHub."
        }
        if !failures.isEmpty { message = failures.joined(separator: "\n") }
    }
}
