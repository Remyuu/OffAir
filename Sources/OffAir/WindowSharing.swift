import AppKit
import CoreGraphics

/// How much of a window other processes may read, as the window server reports it.
public enum WindowSharingState: Int, Sendable, Equatable, CustomStringConvertible {
    /// Other processes cannot read the window. Screen sharing built on ScreenCaptureKit leaves it out.
    case none = 0
    /// Other processes can read the window. This is the default for every window.
    case readOnly = 1
    /// Other processes can read and modify the window.
    case readWrite = 2

    public var description: String {
        switch self {
        case .none: return "none"
        case .readOnly: return "readOnly"
        case .readWrite: return "readWrite"
        }
    }
}

/// One window of the current process, as the window server describes it.
public struct WindowServerEntry: Sendable, Equatable {
    public let windowNumber: Int
    public let sharingState: WindowSharingState?
    public let isOnScreen: Bool
    public let layer: Int
    /// Global display coordinates in points, origin at the top-left of the main display.
    public let bounds: CGRect
}

/// Read-only questions to the window server. None of them needs the Screen Recording permission,
/// because a process may always ask about its own windows.
public enum WindowServer {
    /// The sharing state the window server holds for a window, or `nil` if it does not know the window.
    public static func sharingState(ofWindowNumber number: Int) -> WindowSharingState? {
        guard number > 0,
              let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)) as? [[String: Any]],
              let entry = list.first,
              let raw = entry[kCGWindowSharingState as String] as? Int else { return nil }
        return WindowSharingState(rawValue: raw)
    }

    /// Every window that belongs to the current process.
    public static func windowsOfCurrentProcess(onScreenOnly: Bool = false) -> [WindowServerEntry] {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly] : [.optionAll]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? Int32) == me,
                  let number = w[kCGWindowNumber as String] as? Int else { return nil }
            var bounds = CGRect.zero
            if let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) { bounds = r }
            return WindowServerEntry(
                windowNumber: number,
                sharingState: (w[kCGWindowSharingState as String] as? Int).flatMap(WindowSharingState.init(rawValue:)),
                isOnScreen: (w[kCGWindowIsOnscreen as String] as? Bool) ?? false,
                layer: (w[kCGWindowLayer as String] as? Int) ?? 0,
                bounds: bounds)
        }
    }
}

public extension NSWindow {
    /// The sharing state the window server holds for this window right now, or `nil` while the
    /// window server does not know the window. A window is reported once it has been ordered in
    /// and the run loop has come around, not before.
    ///
    /// This asks the window server instead of reading `sharingType` back, because the two can disagree.
    /// Observed on macOS 27.2: once a window has been set to `.none`, `sharingType` reads `.none` forever,
    /// even after the window was made shareable again, and a second `.none` is silently dropped.
    var windowServerSharingState: WindowSharingState? {
        WindowServer.sharingState(ofWindowNumber: windowNumber)
    }

    /// `true` only when the window server confirms that other processes cannot read this window.
    /// Always `false` for a window that has not been on screen yet.
    var isHiddenFromScreenSharing: Bool {
        windowServerSharingState == WindowSharingState.none
    }

    /// Takes this window out of screen sharing and screenshots. You keep seeing it on your own display.
    ///
    /// Call this once, before the window is first shown, and do not change `sharingType` afterwards:
    /// hiding the same `NSWindow` a second time does not take effect (see ``windowServerSharingState``).
    /// To switch protection off and on, use ``OffAirWindow``.
    ///
    /// Check ``isHiddenFromScreenSharing`` after the window is on screen to see what the window server made of it.
    func hideFromScreenSharing() {
        sharingType = .none
    }
}
