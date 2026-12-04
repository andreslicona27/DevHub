import AppKit
import SwiftUI

/// Start without selecting a control; macOS handles all subsequent focus normally.
struct NeutralInitialFocus: NSViewRepresentable {
    func makeNSView(context: Context) -> NeutralInitialFocusView { NeutralInitialFocusView() }
    func updateNSView(_ nsView: NeutralInitialFocusView, context: Context) {}
}
final class NeutralInitialFocusView: NSView {
    private weak var configuredWindow: NSWindow?
    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, configuredWindow !== window else { return }
        configuredWindow = window
        window.initialFirstResponder = self
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, window.attachedSheet == nil else { return }
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor { return }
            window.makeFirstResponder(self)
        }
    }
}
