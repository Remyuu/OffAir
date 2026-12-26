import AppKit

/// Coming forward and stepping back.
///
/// OffAir has no Dock icon and no menu bar, so nothing on screen tells you when it is the active app.
/// It therefore comes forward only for what needs it, a file panel or a window of its own,
/// and afterwards hands the front position back to the app that had it.
@MainActor
enum Foreground {
    private static var previous: NSRunningApplication?

    /// Brings OffAir forward and remembers which app was in front.
    static func take() {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous = front
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Hands the front position back, unless a window of OffAir's own is still open.
    static func giveBack() {
        guard NSApp.isActive, let app = previous, !app.isTerminated else { return }
        let ownWindowOpen = NSApp.windows.contains { $0.isVisible && !($0 is IslandPanel) && $0.canBecomeKey }
        guard !ownWindowOpen else { return }
        previous = nil
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: app)
            app.activate(from: .current, options: [])
        } else {
            app.activate(options: [])
        }
    }

    /// The user went to another app by themself: there is nothing to hand back any more.
    static func forget() { previous = nil }
}
