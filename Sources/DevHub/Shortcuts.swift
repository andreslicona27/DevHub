import AppKit
import Carbon
import SwiftUI

struct ShortcutBinding: Codable, Equatable {
    var keyCode: UInt32 = 0
    var command = true
    var control = true
    var option = false
    var shift = false
    static let keys: [(String, UInt32)] = [
        ("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3), ("G", 5), ("H", 4), ("I", 34), ("J", 38), ("K", 40), ("L", 37), ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12), ("R", 15), ("S", 1), ("T", 17), ("U", 32), ("V", 9), ("W", 13), ("X", 7), ("Y", 16), ("Z", 6),
        ("0", 29), ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26), ("8", 28), ("9", 25), ("←", 123), ("→", 124), ("↓", 125), ("↑", 126)
    ]
    var isValid: Bool { (command || control) && Self.keys.contains { $0.1 == keyCode } }
    var modifiers: UInt32 {
        (command ? UInt32(cmdKey) : 0) | (control ? UInt32(controlKey) : 0) | (option ? UInt32(optionKey) : 0) | (shift ? UInt32(shiftKey) : 0)
    }
    var label: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + (Self.keys.first { $0.1 == keyCode }?.0 ?? "?")
    }
}

@MainActor final class ShortcutManager: ObservableObject {
    @Published private(set) var bindings: [String: ShortcutBinding] = [:]
    @Published var message: String?
    var onAction: ((String) -> Void)?
    private var references: [String: EventHotKeyRef] = [:]
    private var actions: [UInt32: String] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?
    private var localMonitor: Any?
    private var lastAction: (String, TimeInterval)?
    private let defaults: UserDefaults
    private let storageKey = "DevHub.shortcuts.v1"
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x44485642 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<ShortcutManager>.fromOpaque(context).takeUnretainedValue()
            let hotkeyID = id.id
            Task { @MainActor in if let action = manager.actions[hotkeyID] { manager.dispatch(action) } }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { message = "Global shortcuts are unavailable. Reopen DevHub and try again."; return }
        // AppKit can deliver a foreground key directly instead of a Carbon hotkey.
        // Match only explicitly assigned combinations; never observe normal typing globally.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self, !event.isARepeat else { return false }
                let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
                if let action = self.bindings.first(where: { _, binding in
                    binding.keyCode == UInt32(event.keyCode) &&
                    binding.command == flags.contains(.command) && binding.control == flags.contains(.control) &&
                    binding.option == flags.contains(.option) && binding.shift == flags.contains(.shift)
                })?.key { self.dispatch(action); return true }
                return false
            }
            return handled ? nil : event
        }
        if let data = defaults.data(forKey: storageKey) {
            guard let saved = try? JSONDecoder().decode([String: ShortcutBinding].self, from: data), saved.count <= 1000 else {
                message = "Saved shortcuts could not be read. Set them again here; your project configurations are unchanged."
                return
            }
            bindings = saved
            for (action, binding) in saved.sorted(by: { $0.key < $1.key }) {
                if !binding.isValid || !register(binding, action: action) { message = "Some saved shortcuts could not be activated. Another app or macOS may use those keys. Choose another combination and press Assign." }
            }
        }
    }
    private func dispatch(_ action: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if let previous = lastAction, previous.0 == action, now - previous.1 < 0.25 { return }
        lastAction = (action, now)
        onAction?(action)
    }
    private func register(_ binding: ShortcutBinding, action: String) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(binding.keyCode, binding.modifiers, EventHotKeyID(signature: 0x44485642, id: id), GetEventDispatcherTarget(), 0, &ref) == noErr, let ref else { return false }
        if let old = references[action] { UnregisterEventHotKey(old) }
        references[action] = ref
        actions = actions.filter { $0.value != action }
        actions[id] = action
        return true
    }
    func assign(_ binding: ShortcutBinding, action: String) {
        guard handler != nil else { message = "Global shortcuts are unavailable. Reopen DevHub and try again."; return }
        guard binding.isValid else { message = "Include Command or Control and choose a key. This keeps normal typing available in your other apps."; return }
        guard !bindings.contains(where: { $0.key != action && $0.value == binding }) else { message = "That combination is already assigned in DevHub. Remove its other assignment or choose different keys."; return }
        if bindings[action] == binding && references[action] != nil { message = "This shortcut is already assigned."; return }
        guard register(binding, action: action) else { message = "That shortcut is unavailable, possibly because macOS or another app uses it. Choose another combination. Your previous shortcut is unchanged."; return }
        bindings[action] = binding
        persist()
        message = "Shortcut assigned: \(binding.label)."
    }
    func remove(_ action: String) {
        if let ref = references.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        actions = actions.filter { $0.value != action }
        bindings.removeValue(forKey: action)
        persist()
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(bindings) { defaults.set(data, forKey: storageKey) }
    }
    func synchronize(projects: [Project]) {
        let allowed = Set(["next", "previous", "toggle"] + projects.filter { !$0.isArchived }.map { "project:\($0.id.uuidString)" })
        for action in Array(bindings.keys) where !allowed.contains(action) { remove(action) }
    }
}
