import AppKit

extension Resource {
    func preflightProblem() -> String? {
        guard isEnabled else { return nil }
        switch kind {
        case .application:
            guard FileManager.default.fileExists(atPath: appPath), appPath.hasSuffix(".app") else { return "Choose an installed application." }
            if !target.isEmpty && !FileManager.default.fileExists(atPath: target) { return "The project file or folder is missing. Choose an existing path." }
        case .website:
            guard let url = URL(string: target), let scheme = url.scheme?.lowercased(), ["http", "https", "notion", "spotify"].contains(scheme), (!["http", "https"].contains(scheme) || url.host?.isEmpty == false) else { return "Enter a valid website or supported app link." }
            if !appPath.isEmpty && !FileManager.default.fileExists(atPath: appPath) { return "The selected browser or application is missing." }
        case .terminal:
            if target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a terminal command." }
            if !directory.isEmpty {
                var isDirectory: ObjCBool = false
                if !FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) || !isDirectory.boolValue { return "The terminal working folder is missing. Choose an existing folder." }
            }
        }
        return nil
    }
}
extension Project {
    var folderURLs: [URL] {
        var paths = Set<String>()
        for resource in resources {
            let path = resource.kind == .terminal ? resource.directory : (resource.kind == .application ? resource.target : "")
            guard !path.isEmpty else { continue }
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else { continue }
            let url = URL(fileURLWithPath: path)
            paths.insert(directory.boolValue ? url.path : url.deletingLastPathComponent().path)
        }
        return paths.sorted().map { URL(fileURLWithPath: $0) }
    }
}
extension ProjectStore {
    @discardableResult func duplicate(_ project: Project) -> Project? {
        var copy = project
        copy.id = UUID()
        copy.isArchived = false
        let names = Set(projects.map(\.name))
        var suffix = 1
        copy.name = project.name + " copy"
        while names.contains(copy.name) { suffix += 1; copy.name = project.name + " copy \(suffix)" }
        for index in copy.resources.indices { copy.resources[index].id = UUID() }
        return save(copy) ? copy : nil
    }
}
