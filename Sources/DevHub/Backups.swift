import Foundation

struct ProjectBackup: Codable {
    var formatVersion = 1
    var exportedAt = Date()
    var projects: [Project]

    static func read(_ data: Data) throws -> ProjectBackup {
        guard data.count <= 10_000_000 else { throw BackupProblem.tooLarge }
        let decoder = JSONDecoder()
        let backup: ProjectBackup
        if let envelope = try? decoder.decode(ProjectBackup.self, from: data) { backup = envelope }
        else if let projects = try? decoder.decode([Project].self, from: data) { backup = ProjectBackup(projects: projects) }
        else { throw BackupProblem.invalid }
        guard backup.formatVersion == 1 else { throw BackupProblem.version }
        guard backup.projects.count <= 1000,
              Set(backup.projects.map(\.id)).count == backup.projects.count,
              backup.projects.allSatisfy({ project in
                  !project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && project.resources.count <= 1000 &&
                  Set(project.resources.map(\.id)).count == project.resources.count &&
                  project.resources.allSatisfy { $0.savedLayout?.isValid != false }
              }) else { throw BackupProblem.invalid }
        return backup
    }
    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
enum BackupProblem: Error, LocalizedError {
    case invalid, version, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalid: return "This file is not a valid DevHub project backup. Choose an exported DevHub JSON file. Your projects have not changed."
        case .version: return "This backup uses a newer format. Update DevHub before importing it. Your projects have not changed."
        case .tooLarge: return "This file is too large for a project backup. Choose a DevHub JSON file smaller than 10 MB."
        }
    }
}

extension ProjectStore {
    /// Import as copies so no existing configuration or running session is overwritten.
    @discardableResult func importCopies(_ backup: ProjectBackup) -> Bool {
        var copies = backup.projects
        var names = Set(projects.map(\.name))
        for index in copies.indices {
            copies[index].id = UUID()
            let base = copies[index].name
            var name = base
            var suffix = 1
            while names.contains(name) { name = "\(base) (imported \(suffix))"; suffix += 1 }
            copies[index].name = name
            names.insert(name)
            for resource in copies[index].resources.indices { copies[index].resources[resource].id = UUID() }
        }
        return saveAll(projects + copies)
    }
}
