import AppKit
import Carbon.HIToolbox

enum CaptureMode: UInt32, CaseIterable {
    case region = 1, display = 2

    var title: String { self == .region ? Strings.taskRegion : Strings.taskFullAnswer }
    var key: String { String(rawValue) }
    var preference: String { self == .region ? "regionShortcut" : "displayShortcut" }
}

/// Registers just the chosen chords with Carbon. A press starts one capture, even if held down.
@MainActor
final class CaptureShortcuts: NSObject {
    enum Binding: Int, CaseIterable {
        case off, commandShift, controlOption
        func label(_ mode: CaptureMode) -> String {
            self == .off ? Strings.shortcutOff : (self == .commandShift ? "⇧⌘" : "⌃⌥") + mode.key
        }
    }

    private static let signature: OSType = 0x4f414952 // OAIR
    private var handler: EventHandlerRef?
    private var keys: [CaptureMode: EventHotKeyRef] = [:]
    private var held: Set<CaptureMode> = []
    private var conflicts: Set<CaptureMode> = []
    private let defaults: UserDefaults
    private let action: (CaptureMode) -> Void

    init(defaults: UserDefaults = .standard, action: @escaping (CaptureMode) -> Void) {
        self.defaults = defaults
        self.action = action
    }

    func restore() {
        for mode in CaptureMode.allCases {
            // The original area setting was a Boolean. Its true value maps to ⇧⌘1.
            let binding = Binding(rawValue: defaults.integer(forKey: mode.preference)) ?? .off
            if binding != .off { register(mode, binding) }
        }
    }

    func disable() {
        for mode in CaptureMode.allCases { register(mode, .off) }
    }

    private func installHandler() -> Bool {
        if handler != nil { return true }
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard read == noErr else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                guard id.signature == CaptureShortcuts.signature, let mode = CaptureMode(rawValue: id.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let owner = Unmanaged<CaptureShortcuts>.fromOpaque(data).takeUnretainedValue()
                owner.handle(mode, pressed: GetEventKind(event) == kEventHotKeyPressed)
                return noErr
            }
        }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return status == noErr
    }

    func handle(_ mode: CaptureMode, pressed: Bool) {
        if !pressed { held.remove(mode) }
        else if held.insert(mode).inserted { action(mode) }
    }

    @discardableResult
    private func register(_ mode: CaptureMode, _ binding: Binding) -> Bool {
        var newKey: EventHotKeyRef?
        if binding != .off {
            let code = mode == .region ? kVK_ANSI_1 : kVK_ANSI_2
            let flags = binding == .commandShift ? cmdKey | shiftKey : controlKey | optionKey
            let id = EventHotKeyID(signature: Self.signature, id: mode.rawValue)
            guard installHandler(),
                  RegisterEventHotKey(UInt32(code), UInt32(flags), id, GetApplicationEventTarget(), 0, &newKey) == noErr else {
                conflicts.insert(mode)
                return false
            }
        }
        if let old = keys[mode] { UnregisterEventHotKey(old) }
        keys[mode] = newKey
        held.remove(mode)
        conflicts.remove(mode)
        defaults.set(binding.rawValue, forKey: mode.preference)
        return true
    }

    func menu() -> NSMenu {
        let menu = NSMenu(title: Strings.taskShortcut)
        for mode in CaptureMode.allCases {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            let title = mode.title + (conflicts.contains(mode) ? " · " + Strings.taskConflict : "")
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            let current = keys[mode] == nil ? 0 : defaults.integer(forKey: mode.preference)
            for binding in Binding.allCases {
                let item = NSMenuItem(title: binding.label(mode), action: #selector(choose(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = mode
                item.tag = binding.rawValue
                item.state = item.tag == current ? .on : .off
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? CaptureMode, let binding = Binding(rawValue: sender.tag) else { return }
        if sender.state == .on && binding != .off { return }
        if !register(mode, binding) { NSSound.beep() }
    }

    deinit {
        for key in keys.values { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
