import Foundation

struct WindowReceipt: Codable {
    var pid: Int32
    var launchedAt: Date
    var identifier: String
    var title: String
    var windowID: UInt32? = nil
}
struct ResourceReceipt: Codable {
    var projectID: UUID
    var resourceID: UUID
    var windows: [WindowReceipt]
    var tty: String?
    var token: String?
}
struct SessionJournal: Codable {
    var active: Set<UUID> = []
    var hidden: Set<UUID> = []
    var resources: [ResourceReceipt] = []
}
struct ResourceReport {
    enum State: String { case opening = "Opening", ready = "Open", failed = "Needs attention", untracked = "Opened, untracked", closed = "Closed" }
    var state: State
    var detail: String
    var canRetry: Bool { state == .failed || state == .closed }
}
