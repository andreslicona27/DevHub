import AppKit
import SwiftUI

enum ResourceKind: String, Codable, CaseIterable { case application = "Application", website = "Website", terminal = "Terminal" }
enum Placement: String, Codable, CaseIterable {
    case leftThird = "Left third", centerThird = "Center third", rightThird = "Right third"
    case topThird = "Top third", middleThird = "Middle third", bottomThird = "Bottom third"
    case leftTwoThirds = "Left two thirds", rightTwoThirds = "Right two thirds"
    case topTwoThirds = "Top two thirds", bottomTwoThirds = "Bottom two thirds"
    case floating = "Small floating window"
    case full = "Fill screen", left = "Left half", right = "Right half", top = "Top half", bottom = "Bottom half", topLeft = "Top left", topRight = "Top right", bottomLeft = "Bottom left", bottomRight = "Bottom right"
    func rect(in frame: CGRect) -> CGRect {
        var r = frame
        switch self {
        case .leftThird, .centerThird, .rightThird:
            r.size.width = frame.width / 3
            let index: CGFloat = self == .leftThird ? 0 : (self == .centerThird ? 1 : 2)
            r.origin.x += index * r.width
        case .topThird, .middleThird, .bottomThird:
            r.size.height = frame.height / 3
            let index: CGFloat = self == .topThird ? 0 : (self == .middleThird ? 1 : 2)
            r.origin.y += index * r.height
        case .leftTwoThirds, .rightTwoThirds:
            r.size.width = frame.width * 2 / 3
            if self == .rightTwoThirds { r.origin.x += frame.width / 3 }
        case .topTwoThirds, .bottomTwoThirds:
            r.size.height = frame.height * 2 / 3
            if self == .bottomTwoThirds { r.origin.y += frame.height / 3 }
        case .floating:
            r.size = CGSize(width: min(720, frame.width * 0.6), height: min(520, frame.height * 0.65))
            r.origin = CGPoint(x: frame.midX - r.width / 2, y: frame.midY - r.height / 2)
        case .full: break
        case .left: r.size.width /= 2
        case .right: r.size.width /= 2; r.origin.x += r.width
        case .top: r.size.height /= 2
        case .bottom: r.size.height /= 2; r.origin.y += r.height
        case .topLeft: r.size.width /= 2; r.size.height /= 2
        case .topRight: r.size.width /= 2; r.size.height /= 2; r.origin.x += r.width
        case .bottomLeft: r.size.width /= 2; r.size.height /= 2; r.origin.y += r.height
        case .bottomRight: r.size.width /= 2; r.size.height /= 2; r.origin.x += r.width; r.origin.y += r.height
        }
        return r
    }
}
struct Resource: Codable, Identifiable {
    var id = UUID()
    var isEnabled = true
    var kind: ResourceKind = .application
    var name = ""
    var target = ""
    var appPath = ""
    var directory = ""
    var monitor = 0
    var placement: Placement = .full
    var savedLayout: SavedWindowLayout? = nil
}
struct Project: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var subtitle = ""
    var resources: [Resource] = []
    var isArchived = false
    var icon = "square.stack.3d.up.fill"
    static let icons = ["square.stack.3d.up.fill", "terminal.fill", "curlybraces", "globe", "hammer.fill", "paintbrush.fill", "gamecontroller.fill", "sparkles", "brain.head.profile", "camera.fill", "bolt.fill", "leaf.fill"]
}
extension Resource {
    enum CodingKeys: String, CodingKey { case id, isEnabled, kind, name, target, appPath, directory, monitor, placement, savedLayout }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        kind = try c.decode(ResourceKind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        target = try c.decode(String.self, forKey: .target)
        appPath = try c.decode(String.self, forKey: .appPath)
        directory = try c.decode(String.self, forKey: .directory)
        monitor = try c.decode(Int.self, forKey: .monitor)
        placement = try c.decode(Placement.self, forKey: .placement)
        savedLayout = try c.decodeIfPresent(SavedWindowLayout.self, forKey: .savedLayout)
        if savedLayout?.isValid == false { throw DecodingError.dataCorruptedError(forKey: .savedLayout, in: c, debugDescription: "Invalid saved layout") }
    }
}
extension Project {
    enum CodingKeys: String, CodingKey { case id, name, subtitle, resources, isArchived, icon }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        subtitle = try c.decode(String.self, forKey: .subtitle)
        resources = try c.decode([Resource].self, forKey: .resources)
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        let savedIcon = try c.decodeIfPresent(String.self, forKey: .icon) ?? Self.icons[0]
        icon = Self.icons.contains(savedIcon) ? savedIcon : Self.icons[0]
    }
}
@MainActor final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published var error: String?
    private let url: URL
    private var canWrite = true
    var backupDirectory: URL { url.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true) }
    var automaticBackups: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DevHub/projects.json")
        do { if FileManager.default.fileExists(atPath: self.url.path) { projects = try JSONDecoder().decode([Project].self, from: Data(contentsOf: self.url)) } }
        catch {
            canWrite = false
            self.error = "Your saved projects could not be read. Your original file has been kept untouched. Check projects.json in Application Support/DevHub or restore a backup, then reopen DevHub."
        }
    }
    @discardableResult func save(_ project: Project) -> Bool {
        var updated = projects
        if let i = updated.firstIndex(where: { $0.id == project.id }) { updated[i] = project } else { updated.append(project) }
        return persist(updated)
    }
    func remove(_ project: Project) { _ = persist(projects.filter { $0.id != project.id }) }
    func archive(_ project: Project) { var updated = project; updated.isArchived.toggle(); save(updated) }
    func move(_ project: Project, by offset: Int) {
        let peers = projects.indices.filter { projects[$0].isArchived == project.isArchived }
        guard let position = peers.firstIndex(where: { projects[$0].id == project.id }), peers.indices.contains(position + offset) else { return }
        var updated = projects
        updated.swapAt(peers[position], peers[position + offset])
        _ = persist(updated)
    }
    /// Move to the target's slot while keeping other collections in place.
    @discardableResult func moveProject(_ id: UUID, to target: UUID) -> Bool {
        guard id != target, let source = projects.first(where: { $0.id == id }),
              let destination = projects.first(where: { $0.id == target }), source.isArchived == destination.isArchived else { return false }
        let slots = projects.indices.filter { projects[$0].isArchived == source.isArchived }
        var peers = slots.map { projects[$0] }
        guard let from = peers.firstIndex(where: { $0.id == id }), let to = peers.firstIndex(where: { $0.id == target }) else { return false }
        let moved = peers.remove(at: from)
        peers.insert(moved, at: to)
        var updated = projects
        for (index, slot) in slots.enumerated() { updated[slot] = peers[index] }
        return persist(updated)
    }
    @discardableResult func saveAll(_ updated: [Project]) -> Bool { persist(updated) }
    private func persist(_ updated: [Project]) -> Bool {
        guard canWrite else { error = "Save is unavailable until your existing project file can be read. Restore that file and reopen DevHub; it has not been overwritten."; return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(updated)
            if FileManager.default.fileExists(atPath: url.path) {
                let previous = try Data(contentsOf: url)
                let previousProjects = try JSONDecoder().decode([Project].self, from: previous)
                if try encoder.encode(previousProjects) != data {
                    try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
                    let stamp = String(format: "%020.6f", Date().timeIntervalSince1970)
                    try previous.write(to: backupDirectory.appendingPathComponent("projects-\(stamp)-\(UUID().uuidString).json"), options: .atomic)
                }
            }
            try data.write(to: url, options: .atomic)
            for old in automaticBackups.dropFirst(10) { try? FileManager.default.removeItem(at: old) }
            projects = updated
            error = nil
            return true
        } catch {
            self.error = "Your changes could not be saved. Check that your disk has free space and that DevHub can write to Application Support/DevHub, then try again. Your previous saved projects are unchanged."
            return false
        }
    }
}

/// Session activity is a user-controlled lifecycle, independent of AX availability.
struct WorkspaceSessions {
    private(set) var active: Set<UUID> = []
    private(set) var hidden: Set<UUID> = []
    func cycleTarget(projects: [Project], current: UUID?, forward: Bool) -> UUID? {
        let open = projects.map(\.id).filter { active.contains($0) }
        guard !open.isEmpty else { return nil }
        guard let current, let index = open.firstIndex(of: current) else { return forward ? open.first : open.last }
        return open[(index + (forward ? 1 : -1) + open.count) % open.count]
    }
    mutating func opened(_ id: UUID) { active.insert(id); hidden.remove(id) }
    mutating func hid(_ id: UUID) { if active.contains(id) { hidden.insert(id) } }
    mutating func showed(_ id: UUID) { hidden.remove(id) }
    mutating func closed(_ id: UUID) { active.remove(id); hidden.remove(id) }
    mutating func retain(_ ids: Set<UUID>) { active.formIntersection(ids); hidden.formIntersection(ids) }
}

struct SavedWindowLayout: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= 1.00001 && y + height <= 1.00001
    }
    init(rect: CGRect, screen: CGRect) {
        let clipped = rect.intersection(screen)
        x = (clipped.minX - screen.minX) / screen.width
        y = (clipped.minY - screen.minY) / screen.height
        width = clipped.width / screen.width
        height = clipped.height / screen.height
    }
    func rect(in screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + x * screen.width, y: screen.minY + y * screen.height, width: width * screen.width, height: height * screen.height)
    }
}
