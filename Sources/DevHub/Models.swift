import AppKit
import SwiftUI

enum ResourceKind: String, Codable, CaseIterable { case application = "Application", website = "Website", terminal = "Terminal" }
enum Placement: String, Codable, CaseIterable {
    case floating = "Small floating window"
    case full = "Fill screen", left = "Left half", right = "Right half", top = "Top half", bottom = "Bottom half", topLeft = "Top left", topRight = "Top right", bottomLeft = "Bottom left", bottomRight = "Bottom right"
    func rect(in frame: CGRect) -> CGRect {
        var r = frame
        switch self {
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
    var kind: ResourceKind = .application
    var name = ""
    var target = ""
    var appPath = ""
    var directory = ""
    var monitor = 0
    var placement: Placement = .full
}
struct Project: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var subtitle = ""
    var resources: [Resource] = []
}
@MainActor final class ProjectStore: ObservableObject {
    @Published var projects: [Project] = []
    @Published var error: String?
    private let url: URL
    init() {
        url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DevHub/projects.json")
        do { if FileManager.default.fileExists(atPath: url.path) { projects = try JSONDecoder().decode([Project].self, from: Data(contentsOf: url)) } }
        catch { self.error = "Could not read saved projects: \(error.localizedDescription)" }
    }
    func save(_ project: Project) {
        if let i = projects.firstIndex(where: { $0.id == project.id }) { projects[i] = project } else { projects.append(project) }
        persist()
    }
    func remove(_ project: Project) { projects.removeAll { $0.id == project.id }; persist() }
    private func persist() {
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(projects).write(to: url, options: .atomic) }
        catch { self.error = "Could not save projects: \(error.localizedDescription)" }
    }
}
