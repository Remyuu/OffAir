import AppKit

/// Keeps the *other* windows of your app out of screen sharing as well.
///
/// A window you hide is not the only place its content can appear. Context menus, save panels,
/// popovers and completion lists are separate windows, and they are shareable by default.
/// While the guard runs, every window the app opens is marked as not shareable, except the ones you exclude.
///
/// The guard only ever switches sharing off and never back on, so it cannot run into the re-hide
/// problem described on ``AppKit/NSWindow/windowServerSharingState``. Stopping it leaves already
/// guarded windows hidden.
///
/// - Important: Recorders built on the legacy capture APIs ignore this setting. Do not put
///   private content into menus or dialogs in the first place; ``OffAirTextView`` and ``OffAirWebView``
///   take care of the system-provided ones.
@MainActor
public final class OffAirGuard {
    public static let shared = OffAirGuard()

    public private(set) var isRunning = false

    /// Return `true` for windows the guard must leave shareable, in addition to the excluded ones.
    public var shouldLeaveShareable: ((NSWindow) -> Bool)?

    private let excluded = NSHashTable<NSWindow>.weakObjects()
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    private init() {}

    /// Starts guarding. Safe to call more than once.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sweep() }
        }
        // While a menu is open the run loop sits in event-tracking mode and the notification above
        // may not fire, so a timer in the common modes covers that case.
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sweep() }
        }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sweep()
    }

    /// Stops guarding new windows. Windows that were already hidden stay hidden.
    public func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// Leaves `window` shareable from now on. Use it for windows you want viewers to see.
    public func exclude(_ window: NSWindow) { excluded.add(window) }

    /// Puts `window` back under the guard.
    public func include(_ window: NSWindow) { excluded.remove(window) }

    func isExcluded(_ window: NSWindow) -> Bool {
        excluded.contains(window) || OffAirWindow.isManaged(window) || (shouldLeaveShareable?(window) ?? false)
    }

    /// Hides every window that is not excluded. Runs automatically while the guard is on.
    public func sweep() {
        guard isRunning else { return }
        for w in NSApp.windows where w.sharingType != .none && !isExcluded(w) {
            w.sharingType = .none
        }
    }

    /// How many on-screen windows of this app the window server still reports as shareable,
    /// not counting excluded ones. Zero means nothing but the excluded windows can be shared.
    public var exposedWindowCount: Int {
        let skip = Set(NSApp.windows.filter { isExcluded($0) }.map { $0.windowNumber })
        return WindowServer.windowsOfCurrentProcess(onScreenOnly: true).filter {
            !skip.contains($0.windowNumber) && $0.sharingState != WindowSharingState.none
        }.count
    }
}
