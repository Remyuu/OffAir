import Carbon.HIToolbox
import Foundation

/// Opt-in system hotkey. Only this chord is registered. No keyboard event monitor is installed.
@MainActor
final class RegionShortcut {
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private static let signature: OSType = 0x4f414952 // OAIR
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }
    var isEnabled: Bool { hotKey != nil }

    func enable() -> Bool {
        if isEnabled { return true }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard read == noErr else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                guard id.signature == RegionShortcut.signature, id.id == 1 else { return OSStatus(eventNotHandledErr) }
                Unmanaged<RegionShortcut>.fromOpaque(data).takeUnretainedValue().action()
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return false }
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_1), UInt32(cmdKey | shiftKey),
                                        EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        if result != noErr { disable() }
        return isEnabled
    }

    func disable() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
