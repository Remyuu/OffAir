import AppKit

/// A window whose protection can be switched on and off, with the result verified against the window server.
///
/// `NSWindow.sharingType = .none` is enough to hide a window once. Switching it back and forth is not:
/// on macOS 27.2 a window that was hidden, made shareable and hidden again stays shareable, while
/// `sharingType` still reads `.none`. `OffAirWindow` avoids the problem by never changing the setting of
/// an existing window. Each underlying `NSWindow` gets its sharing type once, when it is created, and a
/// change of ``isProtected`` moves your content into a fresh window at the same place.
///
/// Because of that, ``window`` can change. Keep a reference to the `OffAirWindow`, not to its `NSWindow`,
/// and use ``onWindowReplaced`` if you hold per-window state of your own.
///
/// ```swift
/// let pane = OffAirWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320))
/// pane.window.title = "Notes"
/// pane.contentView = myView
/// pane.onStatusChange = { status in print(status.level) }
/// pane.show()
/// ```
@MainActor
public final class OffAirWindow: NSObject {
    /// The current underlying window. It is replaced whenever ``isProtected`` changes.
    public private(set) var window: NSWindow

    /// The verified state, refreshed every ``verificationInterval`` seconds and after each change.
    public private(set) var status: OffAirStatus

    /// Called on the main thread whenever ``status`` changes.
    public var onStatusChange: ((OffAirStatus) -> Void)?

    /// Called after your content has moved from `old` to `new`.
    public var onWindowReplaced: ((_ old: NSWindow, _ new: NSWindow) -> Void)?

    /// Called when the user or your code closes the window.
    public var onClose: (() -> Void)?

    /// Hide the content while the window is minimised, so the Dock thumbnail does not carry it. Default `true`.
    public var hidesContentWhenMiniaturized = true

    /// Hide the content for as long as protection is requested but not confirmed (``OffAirStatus/Level/failing``).
    /// With this on, a failure costs you the view of your content instead of showing it to your viewers. Default `false`.
    public var hidesContentWhileFailing = false { didSet { applyFailClosed() } }

    /// Seconds between two checks with the window server. Default 1.
    public var verificationInterval: TimeInterval = 1 { didSet { restartTimer() } }

    private let windowClass: NSWindow.Type
    private var wantProtected: Bool
    private var windowIsHidden: Bool
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var contentHiddenForMiniaturize = false
    private var contentHiddenForFailure = false
    private var unknownSince: Date?
    private var recheckPending = false
    private static let managed = NSHashTable<NSWindow>.weakObjects()

    /// Creates the window without showing it.
    ///
    /// - Parameters:
    ///   - contentRect: Content rectangle in screen coordinates, as for `NSWindow`.
    ///   - styleMask: Style of the window. The same style is used again when the window is replaced.
    ///   - isProtected: Start hidden from screen sharing. Default `true`.
    ///   - windowClass: `NSWindow` or a subclass such as `NSPanel`.
    public init(contentRect: NSRect,
                styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable],
                isProtected: Bool = true,
                windowClass: NSWindow.Type = NSWindow.self) {
        self.windowClass = windowClass
        wantProtected = isProtected
        windowIsHidden = isProtected
        window = OffAirWindow.makeWindow(windowClass, contentRect: contentRect, styleMask: styleMask, hidden: isProtected)
        status = OffAirStatus(isRequested: isProtected)
        super.init()
        observe(window)
        restartTimer()
        refreshStatus()
    }

    deinit {
        timer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: Content

    /// The content view. It moves along when the underlying window is replaced.
    public var contentView: NSView? {
        get { window.contentView }
        set { window.contentView = newValue }
    }

    /// The content view controller. It moves along when the underlying window is replaced.
    public var contentViewController: NSViewController? {
        get { window.contentViewController }
        set { window.contentViewController = newValue }
    }

    // MARK: Protection

    /// Whether the window should be hidden from screen sharing.
    ///
    /// Setting this replaces the underlying window. Read ``status`` for the verified result.
    /// The change is refused while the window is in full screen; leave full screen first.
    public var isProtected: Bool {
        get { wantProtected }
        set { setProtected(newValue) }
    }

    /// Switches protection and reports whether the change was carried out.
    @discardableResult
    public func setProtected(_ on: Bool) -> Bool {
        if on != windowIsHidden {
            if window.styleMask.contains(.fullScreen) { return false }
            replaceWindow(hidden: on)
        }
        wantProtected = on
        refreshStatus()
        return true
    }

    /// Asks the window server again and updates ``status``. Called automatically on a timer.
    public func refreshStatus() {
        var problems: [OffAirStatus.Problem] = []
        if wantProtected {
            switch window.windowServerSharingState {
            case .some(.none):
                unknownSince = nil
            case .some(let reported):
                unknownSince = nil
                problems.append(.notApplied(reported: reported))
            case nil:
                // The window server reports a window only after it is on screen and the run loop has
                // come around. Until then there is nothing to capture. If it stays unknown while the
                // window is visible, treat that as a failure instead of guessing.
                if window.isVisible {
                    let since = unknownSince ?? Date()
                    unknownSince = since
                    if Date().timeIntervalSince(since) > 1 {
                        problems.append(.notApplied(reported: nil))
                    } else {
                        scheduleRecheck()
                    }
                } else {
                    unknownSince = nil
                }
            }
            if OffAirGuard.shared.isRunning {
                let exposed = OffAirGuard.shared.exposedWindowCount
                if exposed > 0 { problems.append(.auxiliaryWindowsExposed(count: exposed)) }
            }
        } else {
            unknownSince = nil
        }
        let new = OffAirStatus(isRequested: wantProtected, problems: problems)
        if new != status {
            status = new
            applyFailClosed()
            onStatusChange?(new)
        }
    }

    private func applyFailClosed() {
        let shouldHide = hidesContentWhileFailing && status.level == .failing
        guard shouldHide != contentHiddenForFailure, let view = window.contentView else { return }
        contentHiddenForFailure = shouldHide
        if !contentHiddenForMiniaturize { view.isHidden = shouldHide }
    }

    private func scheduleRecheck() {
        guard !recheckPending else { return }
        recheckPending = true
        let t = Timer(timeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recheckPending = false
                self?.refreshStatus()
            }
        }
        RunLoop.main.add(t, forMode: .common)
    }

    // MARK: Showing

    /// Shows the window and makes it key.
    public func show() {
        window.makeKeyAndOrderFront(nil)
        refreshStatus()
    }

    /// Closes the window. ``onClose`` is called.
    public func close() { window.close() }

    // MARK: Internals

    /// Windows managed by any `OffAirWindow`. ``OffAirGuard`` leaves them alone: their sharing type is set here.
    static func isManaged(_ window: NSWindow) -> Bool { managed.contains(window) }

    private static func makeWindow(_ cls: NSWindow.Type, contentRect: NSRect, styleMask: NSWindow.StyleMask, hidden: Bool) -> NSWindow {
        let w = cls.init(contentRect: contentRect, styleMask: styleMask, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        if hidden { w.sharingType = .none }
        managed.add(w)
        return w
    }

    private func observe(_ w: NSWindow) {
        observers.forEach(NotificationCenter.default.removeObserver)
        let nc = NotificationCenter.default
        observers = [
            nc.addObserver(forName: NSWindow.willMiniaturizeNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willMiniaturize() }
            },
            nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didDeminiaturize() }
            },
            nc.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didClose() }
            },
        ]
    }

    private func willMiniaturize() {
        guard hidesContentWhenMiniaturized, wantProtected, let view = window.contentView, !view.isHidden else { return }
        view.isHidden = true
        contentHiddenForMiniaturize = true
        window.displayIfNeeded()
    }

    private func didDeminiaturize() {
        guard contentHiddenForMiniaturize else { return }
        contentHiddenForMiniaturize = false
        window.contentView?.isHidden = contentHiddenForFailure
    }

    private func didClose() {
        timer?.invalidate()
        timer = nil
        onClose?()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: max(0.1, verificationInterval), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStatus() }
        }
        // Common modes: the check keeps running while a menu is open or the window is dragged.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Moves everything into a new window with the wanted sharing type.
    private func replaceWindow(hidden: Bool) {
        let old = window
        let wasVisible = old.isVisible, wasKey = old.isKeyWindow, wasMain = old.isMainWindow, wasMini = old.isMiniaturized
        let responder = old.firstResponder
        let parent = old.parent
        let children = old.childWindows ?? []
        if let sheet = old.attachedSheet { old.endSheet(sheet) }

        let new = OffAirWindow.makeWindow(windowClass, contentRect: old.contentRect(forFrameRect: old.frame), styleMask: old.styleMask, hidden: hidden)
        new.title = old.title
        new.subtitle = old.subtitle
        new.titleVisibility = old.titleVisibility
        new.titlebarAppearsTransparent = old.titlebarAppearsTransparent
        new.toolbarStyle = old.toolbarStyle
        new.titlebarSeparatorStyle = old.titlebarSeparatorStyle
        new.collectionBehavior = old.collectionBehavior
        new.hasShadow = old.hasShadow
        new.alphaValue = old.alphaValue
        new.isOpaque = old.isOpaque
        new.backgroundColor = old.backgroundColor
        new.appearance = old.appearance
        new.isMovableByWindowBackground = old.isMovableByWindowBackground
        new.hidesOnDeactivate = old.hidesOnDeactivate
        new.isExcludedFromWindowsMenu = old.isExcludedFromWindowsMenu
        new.tabbingMode = old.tabbingMode
        new.animationBehavior = old.animationBehavior
        new.ignoresMouseEvents = old.ignoresMouseEvents
        new.isMovable = old.isMovable
        if let panel = old as? NSPanel, let newPanel = new as? NSPanel {
            newPanel.isFloatingPanel = panel.isFloatingPanel
            newPanel.becomesKeyOnlyIfNeeded = panel.becomesKeyOnlyIfNeeded
            newPanel.worksWhenModal = panel.worksWhenModal
        }
        // After the panel properties: `isFloatingPanel` sets the level as a side effect.
        new.level = old.level

        // Chrome and content travel with the content, so nothing has to be rebuilt.
        // Asking a window without a title bar for its accessories raises an exception.
        let accessories = old.styleMask.contains(.titled) ? old.titlebarAccessoryViewControllers : []
        for i in accessories.indices.reversed() { old.removeTitlebarAccessoryViewController(at: i) }
        let toolbar = old.toolbar
        old.toolbar = nil
        let delegate = old.delegate
        old.delegate = nil
        if let vc = old.contentViewController {
            old.contentViewController = nil
            new.contentViewController = vc
        } else {
            let view = old.contentView
            old.contentView = NSView()
            new.contentView = view
        }
        new.toolbar = toolbar
        accessories.forEach(new.addTitlebarAccessoryViewController)
        new.delegate = delegate
        // Sizes last: attaching a toolbar resizes the window and shifts its size limits.
        new.minSize = old.minSize
        new.maxSize = old.maxSize
        new.setFrame(old.frame, display: false)

        window = new
        windowIsHidden = hidden
        observe(new)

        if let parent {
            parent.removeChildWindow(old)
            parent.addChildWindow(new, ordered: .above)
        }
        for child in children {
            old.removeChildWindow(child)
            new.addChildWindow(child, ordered: .above)
        }
        if wasVisible {
            if wasKey { new.makeKeyAndOrderFront(nil) } else { new.orderFrontRegardless() }
            if wasMain && !wasKey { new.makeMain() }
            if let view = responder as? NSView, view.window === new { new.makeFirstResponder(view) }
        } else if wasMini {
            new.miniaturize(nil)
        }
        // Order out without closing: the old window goes away quietly and nobody is told the window closed.
        old.orderOut(nil)
        OffAirWindow.managed.remove(old)
        onWindowReplaced?(old, new)
    }
}
