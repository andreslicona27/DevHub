import AppKit
import SwiftUI

/// The dashboard starts with a neutral responder instead of focusing its first button.
struct DashboardWindowPresentation: NSViewRepresentable {
    func makeNSView(context: Context) -> DashboardWindowView { DashboardWindowView() }
    func updateNSView(_ nsView: DashboardWindowView, context: Context) {}
}
final class DashboardWindowView: NSView {
    private var keyObserver: NSObjectProtocol?
    private var titlebarMonitor: Any?
    private weak var configuredWindow: NSWindow?
    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, configuredWindow !== window else { return }
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        configuredWindow = window
        // Keep the native titlebar for dragging and the system double-click action,
        // but remove its duplicate title and separate grey background.
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = NSColor(HubTheme.background)
        window.initialFirstResponder = self
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            if let type = NSApp.currentEvent?.type, [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) { return }
            Task { @MainActor in self?.setNeutralFocus() }
        }
        if let titlebarMonitor { NSEvent.removeMonitor(titlebarMonitor) }
        titlebarMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleTitlebarClick(event) ?? false }
            return handled ? nil : event
        }
        DispatchQueue.main.async { [weak self] in self?.setNeutralFocus() }
    }
    private func handleTitlebarClick(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, event.clickCount == 2,
              window.attachedSheet == nil, event.locationInWindow.x > 90,
              event.locationInWindow.y >= window.frame.height - 28 else { return false }
        WindowDoubleClick.perform(on: window)
        return true
    }
    private func setNeutralFocus() {
        guard let window, window.isKeyWindow, window.attachedSheet == nil else { return }
        // Preserve a text field the user was already editing.
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor { return }
        // Mouse clicks should still focus the control the user actually clicked.
        if let type = NSApp.currentEvent?.type, [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) { return }
        window.makeFirstResponder(self)
    }
    deinit {
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        if let titlebarMonitor { NSEvent.removeMonitor(titlebarMonitor) }
    }
}

@MainActor enum WindowDoubleClick {
    static func perform(on window: NSWindow) {
        switch (UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize").lowercased() {
        case "minimize": window.performMiniaturize(nil)
        case "none": break
        default: window.performZoom(nil)
        }
    }
}
