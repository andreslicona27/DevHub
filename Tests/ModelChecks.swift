import AppKit
import Foundation

@main struct ModelChecks {
    static func main() throws {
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
        let resource = Resource(kind: .terminal, name: "Server", target: "npm run dev", directory: "/tmp/project with spaces", monitor: 2, placement: .bottom)
        let project = Project(name: "Test", subtitle: "Workspace", resources: [resource])
        let data = try JSONEncoder().encode([project])
        let restored = try JSONDecoder().decode([Project].self, from: data)[0]
        precondition(restored.id == project.id && restored.resources[0].target == resource.target && restored.resources[0].placement == .bottom && restored.resources[0].monitor == 2)
        print("Passed: layout bounds, half-screen edges, negative monitor coordinates, and project persistence round trip.")
    }
}
