import AppKit
import OffAir
import OffAirKit
import WebKit

@MainActor
protocol IslandPanelDelegate: NSWindowDelegate {
    /// Escape was pressed in the panel.
    func islandPanelDidCancel(_ panel: IslandPanel)
}

/// The borderless panel that carries the island.
///
/// It is a non-activating panel: clicking and typing in it does not make OffAir the active app,
/// so the menu bar keeps showing the app you were working in. It takes the keyboard only when
/// you click into its text, and gives it back when it closes.
final class IslandPanel: NSPanel {
    static let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backing, defer: flag)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Above the menu bar, below menus.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        // The island is black whatever the system appearance is.
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Whether the island may take the keyboard.
    ///
    /// Off until something that is typed into is clicked, and off again when the island lets go of the keyboard.
    /// AppKit hands the keyboard to a window by itself at times, when the app starts for one.
    /// Without this the island would then take it away from the app you are working in.
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control]).isEmpty, escapeIsFree {
            (delegate as? IslandPanelDelegate)?.islandPanelDidCancel(self)
            return
        }
        if event.type == .leftMouseDown, !isKeyWindow, let view = contentView?.hitTest(event.locationInWindow), IslandPanel.isTypedInto(view) {
            allowsKey = true
            makeKey()
        }
        super.sendEvent(event)
    }

    /// Text, text fields, web pages and what a tool marks as typed into take the keyboard when clicked.
    /// Buttons and switches do not.
    private static func isTypedInto(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if current is NSTextView || current is NSTextField || current is KeyboardInputView || current is WKWebView { return true }
            view = current.superview
        }
        return false
    }

    /// Escape closes the island unless something inside has a use for the key:
    /// an input method that is composing, or a web page.
    private var escapeIsFree: Bool {
        if let text = firstResponder as? NSTextView, text.hasMarkedText() { return false }
        var view = firstResponder as? NSView
        while let current = view {
            if current is WKWebView { return false }
            view = current.superview
        }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        // The app shows no menu bar, so its shortcuts are offered to the menu by hand.
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }
}

private let islandAnimationKey = "island"

/// The panel's content view. It reports the pointer arriving and clicks that land on no control.
private final class IslandRootView: NSView {
    var onPointerEntered: (() -> Void)?
    var onClick: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onPointerEntered?() }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// One tool the island can show. The tool itself is made the first time it is shown.
@MainActor
private final class ToolSlot {
    let type: OffAirTool.Type
    let manifest: ToolManifest
    let destination: Workspace.Destination
    var tool: OffAirTool?
    var view: NSView?
    /// The tool was told that it is in front and has not been told otherwise since.
    var isActive = false

    init(_ type: OffAirTool.Type, destination: Workspace.Destination? = nil) {
        self.destination = destination ?? .tool(type.manifest.id)
        self.type = type
        manifest = type.manifest
    }
}

/// OffAir as an island at the top of the screen.
///
/// Closed, it is the camera housing made slightly wider, with the protection state on its left.
/// Move the pointer onto it and it opens into one of its tools, a note or a web page; move away and it closes.
/// Click into it to type: it then stays open until you click somewhere else or press Escape.
@MainActor
final class IslandController: NSObject, ContentSurface, IslandPanelDelegate {
    enum Size: String, CaseIterable {
        case small, medium, large

        var points: NSSize {
            switch self {
            case .small: return NSSize(width: 400, height: 220)
            case .medium: return NSSize(width: 480, height: 320)
            case .large: return NSSize(width: 640, height: 460)
            }
        }
    }

    let pane: OffAirWindow
    var onStatusChange: ((OffAirStatus) -> Void)?
    var onClose: (() -> Void)?
    /// Builds the menu behind the "more" button.
    var menuProvider: ((IslandController) -> NSMenu)?

    private(set) var geometry: IslandGeometry
    private(set) var isExpanded = false
    private(set) var isPinned = false
    private(set) var showsDetails = false
    private(set) var size: Size

    /// The tools of the island: those that fit the island and run on this system.
    private let registry: ToolRegistry
    var catalog: PluginCatalog? { didSet { updateToolButton() } }
    let usageReader = MacUsageReader()
    var makeScreenSource: () -> ScreenRegionSource = { RegionPicker() }
    private let builtIns: [ToolSlot]
    private var extras: [Workspace.Destination: ToolSlot] = [:]
    private var history: [ToolSlot] = []
    private var allSlots: [ToolSlot] { builtIns + extras.values }
    private var slots: [ToolSlot] { builtIns.filter { !registry.disabled.contains($0.manifest.id) } }
    var openStore: (() -> Void)?
    var openWorkspace: ((String) -> Void)?

    func refreshTools() {
        func valid(_ slot: ToolSlot) -> Bool {
            if case .template(let id) = slot.destination {
                return !registry.disabled.contains("solve") && catalog?.tasks.contains { $0.id == id } == true
            }
            return !registry.disabled.contains(slot.manifest.id)
        }
        if let current, !valid(current), let first = slots.first { showTool(first.manifest.id) }
        history.removeAll { !valid($0) }
        for (page, slot) in extras where !valid(slot) {
            slot.view?.removeFromSuperview()
            extras.removeValue(forKey: page)
        }
        if let palette { showPalette(palette.placement) }
        updatePages()
        updateActivation()
    }
    private var current: ToolSlot?
    private let link: HostSurface
    /// The models the island's tools may ask.
    private let ai: AIService

    /// The tools the island offers, in order.
    var tools: [ToolManifest] { slots.map(\.manifest) }
    var currentToolID: String? { current?.manifest.id }
    var currentTool: OffAirTool? { current?.tool }

    /// The text view of the note and the web view of the web page, once those tools have been shown.
    var textView: OffAirTextView? { (tool("note") as? NoteTool)?.textView }
    var webView: OffAirWebView? { (tool("web") as? WebTool)?.webView }

    private let root = IslandRootView()
    private let shape = NSView()
    private let compactView = NSView()
    private let statusGlyph = NSImageView()
    private let pageGlyph = NSImageView()
    private let expandedView = NSView()
    private let chip = StatusPill()
    private let back = SymbolButton(symbol: "chevron.left", tip: Strings.tipBack)
    private let toolButton = SymbolButton(symbol: "square.grid.2x2", tip: Strings.tipTools)
    private let pinButton = SymbolButton(symbol: "pin", tip: Strings.tipKeepOpen)
    private let moreButton = SymbolButton(symbol: "ellipsis", tip: Strings.tipMore)
    private let banner = Banner()
    private let body = ChoiceHost()
    private var bodyTop: NSLayoutConstraint!
    private(set) var palette: ToolPalette?
    private var detailsHost: NSView?
    private var details: StatusDetailsController?

    private var headerConstraints: [NSLayoutConstraint] = []
    private var bannerTop: NSLayoutConstraint!
    private var bannerHeight: NSLayoutConstraint!

    private let followsScreen: Bool
    private var screenObserver: NSObjectProtocol?
    private var generation = 0
    private var pollTimer: Timer?
    private var cycleTimer: Timer?
    private var pendingExpand: Timer?
    private var lastReasonToStayOpen = Date.distantPast
    private var holdOpenUntil = Date.distantPast
    // Editing and third-party context menus may still track outside the panel.
    private let trackingMenus = NSHashTable<NSMenu>.weakObjects()
    private var menuIsOpen: Bool { trackingMenus.anyObject != nil }
    /// The island's panel is the key window. Kept here because a replaced panel cannot be asked any more.
    private var isKey = false

    private var panel: IslandPanel? { pane.window as? IslandPanel }
    /// The island was clicked into and still has the keyboard.
    private var hasKeyboard: Bool { panel?.allowsKey == true && pane.window.isKeyWindow }

    /// - Parameters:
    ///   - geometry: Where to sit. Leave out to follow the display with the camera housing.
    ///   - isProtected: Start hidden from screen sharing.
    ///   - size: Size when open. Leave out to use the size chosen last time.
    ///   - registry: Where the tools come from. Leave out to use the app's.
    ///   - ai: The models the tools may ask. Leave out to use the app's.
    init(geometry: IslandGeometry? = nil, isProtected: Bool = true, size: Size? = nil, registry: ToolRegistry? = nil, ai: AIService? = nil) {
        let placed = geometry ?? IslandGeometry.current(ear: IslandController.storedEar)
        self.geometry = placed
        followsScreen = geometry == nil
        self.size = size ?? Size(rawValue: UserDefaults.standard.string(forKey: "islandSize") ?? "") ?? .medium
        // A tool with a large layout opens in its own protected window.
        let source = registry ?? BuiltInTools.registry
        self.registry = source
        builtIns = source.tools.filter { $0.manifest.isAvailable && $0.manifest.surface == .hidden }.map { ToolSlot($0) }
        link = HostSurface(placement: .island)
        self.ai = ai ?? AIService.shared
        pane = OffAirWindow(contentRect: placed.collapsedFrame, styleMask: IslandPanel.style, isProtected: isProtected, windowClass: IslandPanel.self)
        super.init()
        link.host = self

        // The title is fixed and says nothing about the content: capture software lists window titles.
        pane.window.title = Strings.appName
        buildViews()
        if let first = slots.first { showTool(first.manifest.id) }
        pane.contentView = root
        pane.hidesContentWhileFailing = true
        pane.window.delegate = self
        layoutClosed()

        pane.onStatusChange = { [weak self] status in self?.statusChanged(status) }
        pane.onClose = { [weak self] in self?.didClose() }
        // Switching the protection replaces the panel. The new one takes over the keyboard if the old one had it.
        pane.onWindowReplaced = { [weak self] old, new in
            guard let self, let old = old as? IslandPanel, let new = new as? IslandPanel else { return }
            new.allowsKey = old.allowsKey
            if self.isKey, new.allowsKey { new.makeKey() }
        }
        statusChanged(pane.status)

        if followsScreen {
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenChanged() }
            }
        }
    }

    func show() {
        pane.window.orderFrontRegardless()
        pane.refreshStatus()
    }

    // MARK: Views

    private func buildViews() {
        root.wantsLayer = true
        root.onPointerEntered = { [weak self] in self?.pointerEntered() }
        root.onClick = { [weak self] in self?.clicked() }

        shape.wantsLayer = true
        shape.layer?.backgroundColor = NSColor.black.cgColor
        shape.layer?.masksToBounds = true
        shape.layer?.cornerCurve = .continuous
        root.addSubview(shape)

        // Closed: two small glyphs, one on each side of the camera housing.
        compactView.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        for glyph in [statusGlyph, pageGlyph] {
            glyph.imageScaling = .scaleNone
            compactView.addSubview(glyph)
        }
        pageGlyph.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        pageGlyph.contentTintColor = NSColor(white: 1, alpha: 0.5)
        shape.addSubview(compactView)

        // Open: a header beside the camera housing, and the content under it.
        expandedView.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        expandedView.isHidden = true
        expandedView.alphaValue = 0
        shape.addSubview(expandedView)

        body.onPanelChange = { [weak self] in
            guard let self, self.isExpanded else { return }
            self.layoutOpen()
        }
        chip.isCompact = true
        back.target = self
        back.action = #selector(goBack)
        chip.target = self
        chip.action = #selector(toggleDetails)
        toolButton.target = self
        toolButton.action = #selector(switchTool)
        pinButton.target = self
        pinButton.action = #selector(togglePin)
        moreButton.target = self
        moreButton.action = #selector(showMenu)

        for view in [chip, back, toolButton, pinButton, moreButton, banner, body] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            expandedView.addSubview(view)
        }

        headerConstraints = [chip, back, toolButton, pinButton, moreButton].map {
            $0.centerYAnchor.constraint(equalTo: expandedView.topAnchor, constant: geometry.headerHeight / 2)
        }
        bannerTop = banner.topAnchor.constraint(equalTo: expandedView.topAnchor, constant: geometry.headerHeight)
        bannerHeight = banner.heightAnchor.constraint(equalToConstant: 0)
        bodyTop = body.topAnchor.constraint(equalTo: banner.bottomAnchor)
        NSLayoutConstraint.activate(headerConstraints + [
            back.leadingAnchor.constraint(equalTo: chip.trailingAnchor, constant: 2),
            chip.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor, constant: 10),
            moreButton.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor, constant: -8),
            pinButton.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -1),
            toolButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -1),
            bannerTop,
            bannerHeight,
            banner.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            bodyTop,
            body.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: expandedView.bottomAnchor),
        ])
        applyGeometry()
    }

    /// Everything that depends on the screen: corners, the closed size, the header height.
    private func applyGeometry() {
        shape.layer?.maskedCorners = geometry.roundedCorners
        shape.layer?.cornerRadius = isExpanded ? geometry.expandedCornerRadius : geometry.collapsedCornerRadius
        let closed = geometry.collapsedSize
        compactView.setFrameSize(closed)
        let glyph = NSSize(width: 20, height: 20)
        let left = geometry.hasNotch ? geometry.ear / 2 + 1 : closed.width * 0.3
        let right = geometry.hasNotch ? closed.width - geometry.ear / 2 - 1 : closed.width * 0.7
        statusGlyph.isHidden = !geometry.showsMarks
        pageGlyph.isHidden = !geometry.showsMarks
        statusGlyph.frame = NSRect(x: left - glyph.width / 2, y: (closed.height - glyph.height) / 2, width: glyph.width, height: glyph.height)
        pageGlyph.frame = NSRect(x: right - glyph.width / 2, y: (closed.height - glyph.height) / 2, width: glyph.width, height: glyph.height)
        headerConstraints.forEach { $0.constant = geometry.headerHeight / 2 }
        bannerTop.constant = geometry.headerHeight
    }

    // MARK: Opening and closing

    /// Opens or closes the island.
    func setExpanded(_ open: Bool, animated: Bool = true) {
        pendingExpand?.invalidate()
        pendingExpand = nil
        guard open != isExpanded else { return }
        isExpanded = open
        updateActivation()
        generation += 1
        let token = generation
        let window = pane.window

        if open {
            // The window takes its full size at once; the black shape then grows inside it.
            let target = expandedFrame
            window.setFrame(target, display: false)
            withoutAnimation {
                shape.frame = closedRect(in: target.size)
                placeInnerViews(openSize: target.size)
                expandedView.isHidden = false
                compactView.isHidden = false
            }
            window.displayIfNeeded()
            lastReasonToStayOpen = Date()
            startPolling()
            transition(open: true, shapeFrame: NSRect(origin: .zero, size: target.size), animated: animated) { [weak self] in
                guard let self, token == self.generation else { return }
                self.compactView.isHidden = true
                // A picker opened during the animation can change the required size.
                if self.pane.window.frame.size != target.size { self.layoutOpen() }
            }
        } else {
            stopPolling()
            body.dismissChoices()
            closePalette()
            giveUpKey()
            compactView.isHidden = false
            transition(open: false, shapeFrame: closedRect(in: window.frame.size), animated: animated) { [weak self] in
                guard let self, token == self.generation else { return }
                self.expandedView.isHidden = true
                self.layoutClosed()
            }
        }
    }

    /// Opens the island for a moment, so that it is noticed, and closes it again unless the pointer is on it.
    func peek(for seconds: TimeInterval) {
        holdOpenUntil = Date().addingTimeInterval(seconds)
        setExpanded(true)
    }

    /// Opens and closes on a timer. For demonstrations and for capture tests of the transition.
    func startCycling(every seconds: TimeInterval) {
        cycleTimer?.invalidate()
        let timer = Timer(timeInterval: max(0.2, seconds), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.setExpanded(!self.isExpanded)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        cycleTimer = timer
    }

    /// Where a layer is drawn: enough to animate a view that only moves, resizes and changes its corners.
    private struct Placement {
        var position: CGPoint
        var bounds: CGRect
        var radius: CGFloat

        /// What is on screen while the layer is animating, otherwise the layer itself:
        /// what is on screen does not know yet about frames set a moment ago.
        init(shownFor layer: CALayer) {
            let shown = layer.animation(forKey: islandAnimationKey) == nil ? layer : layer.presentation() ?? layer
            position = shown.position
            bounds = shown.bounds
            radius = shown.cornerRadius
        }

        /// The layer as it will be once its view has moved from one frame to another.
        init(of layer: CALayer, movedFrom old: NSRect, to new: NSRect, radius: CGFloat) {
            position = layer.position
            position.x += new.minX - old.minX + layer.anchorPoint.x * (new.width - old.width)
            position.y += new.minY - old.minY + layer.anchorPoint.y * (new.height - old.height)
            bounds = layer.bounds
            bounds.size = new.size
            self.radius = radius
        }
    }

    /// Moves the shape between the closed island and the open one.
    ///
    /// The shape grows and shrinks, and the two views inside it must not move on screen while it does.
    /// All three therefore get the same explicit animation. Left to implicit ones, the inner views lag
    /// behind the shape and the content slides about.
    private func transition(open: Bool, shapeFrame: NSRect, animated: Bool, completion: @escaping @MainActor () -> Void) {
        let radius = open ? geometry.expandedCornerRadius : geometry.collapsedCornerRadius
        let openSize = expandedView.frame.size
        let closedSize = geometry.collapsedSize
        let layers = [shape, expandedView, compactView].compactMap(\.layer)
        guard layers.count == 3 else { return }
        let before = layers.map(Placement.init(shownFor:))

        // The frames of the inner views, hanging from the top centre of a shape of the given size.
        func inner(_ size: NSSize, in shape: NSSize) -> NSRect {
            NSRect(x: (shape.width - size.width) / 2, y: shape.height - size.height, width: size.width, height: size.height)
        }
        let after = [
            Placement(of: layers[0], movedFrom: shape.frame, to: shapeFrame, radius: radius),
            Placement(of: layers[1], movedFrom: expandedView.frame, to: inner(openSize, in: shapeFrame.size), radius: 0),
            Placement(of: layers[2], movedFrom: compactView.frame, to: inner(closedSize, in: shapeFrame.size), radius: 0),
        ]
        // Opening, the views take their final frames first and the animation catches up with them.
        // Closing, they keep their frames until the animation is over: a text view stops drawing the
        // moment its frame leaves the visible area, and the text would vanish before the island has closed.
        func commit() {
            withoutAnimation {
                layers.forEach { $0.removeAnimation(forKey: islandAnimationKey) }
                shape.frame = shapeFrame
                placeInnerViews(openSize: openSize)
                shape.layer?.cornerRadius = radius
            }
        }
        guard animated else {
            commit()
            withoutAnimation {
                expandedView.alphaValue = open ? 1 : 0
                compactView.alphaValue = open ? 0 : 1
            }
            completion()
            return
        }
        if open { commit() }
        let duration = open ? 0.34 : 0.26
        for (layer, (old, new)) in zip(layers, zip(before, after)) {
            func animation(_ key: String, _ from: Any, _ to: Any) -> CABasicAnimation {
                let animation = CABasicAnimation(keyPath: key)
                animation.fromValue = from
                animation.toValue = to
                return animation
            }
            let group = CAAnimationGroup()
            group.animations = [
                animation("position", NSValue(point: old.position), NSValue(point: new.position)),
                animation("bounds", NSValue(rect: old.bounds), NSValue(rect: new.bounds)),
                animation("cornerRadius", old.radius, new.radius),
            ]
            group.duration = duration
            group.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            // Held at the end until the frames are committed, so the closed island does not flash open.
            group.fillMode = .forwards
            group.isRemovedOnCompletion = false
            layer.add(group, forKey: islandAnimationKey)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            expandedView.animator().alphaValue = open ? 1 : 0
            compactView.animator().alphaValue = open ? 0 : 1
        }
        let token = generation
        self.after(duration + 0.02) { [weak self] in
            guard let self, token == self.generation else { return }
            commit()
            completion()
        }
    }

    /// Runs a block later, on a run loop timer. Timers keep firing while a menu is open or a control is tracked.
    @discardableResult
    private func after(_ seconds: TimeInterval, _ block: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { block() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func withoutAnimation(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    private var expandedFrame: NSRect {
        var wanted = size.points
        if currentTool is SolveTool, size == .medium { wanted.height = 228 }
        if currentTool is UsageTool { wanted.height = max(wanted.height, 360) }
        if currentTool is PluginStoreTool { wanted.height = max(wanted.height, 332) }
        if currentTool is SettingsTool {
            wanted.width = max(wanted.width, 450)
            wanted.height = max(wanted.height, 330)
        }
        if currentTool is VoiceTool {
            wanted.width = max(wanted.width, 490)
            wanted.height = max(wanted.height, 290)
        }
        if body.panel != nil {
            // Fit all five model rows without making the reading view permanently larger.
            wanted.height = max(wanted.height, geometry.headerHeight + bannerHeight.constant + bodyTop.constant + 260)
        }
        if showsDetails, let details {
            wanted.height = max(wanted.height, geometry.headerHeight + bannerHeight.constant + details.view.fittingSize.height + 14 + bodyTop.constant)
        } else if palette != nil {
            // Reuse spare height before growing the panel. Keep enough room for each tool's controls.
            let content: CGFloat = currentTool is VoiceTool ? 250 : currentTool is SolveTool ? 188 : 118
            wanted.height = max(wanted.height, geometry.headerHeight + bannerHeight.constant + (palette?.preferredHeight ?? 0) + content)
        }
        return geometry.expandedFrame(for: wanted)
    }

    /// The closed island's place inside a window of the given size: top centre.
    private func closedRect(in windowSize: NSSize) -> NSRect {
        let closed = geometry.collapsedSize
        return NSRect(x: (windowSize.width - closed.width) / 2, y: windowSize.height - closed.height, width: closed.width, height: closed.height)
    }

    /// Both inner views hang from the top centre of the shape, so they stay put while it grows and shrinks around them.
    private func placeInnerViews(openSize: NSSize) {
        let bounds = shape.bounds
        expandedView.frame = NSRect(x: (bounds.width - openSize.width) / 2, y: bounds.height - openSize.height, width: openSize.width, height: openSize.height)
        let closed = geometry.collapsedSize
        compactView.frame = NSRect(x: (bounds.width - closed.width) / 2, y: bounds.height - closed.height, width: closed.width, height: closed.height)
    }

    private func layoutClosed() {
        withoutAnimation {
            pane.window.setFrame(geometry.collapsedFrame, display: false)
            shape.frame = root.bounds
            placeInnerViews(openSize: expandedFrame.size)
        }
        pane.window.displayIfNeeded()
    }

    private func layoutOpen() {
        let target = expandedFrame
        withoutAnimation {
            pane.window.setFrame(target, display: false)
            shape.frame = root.bounds
            placeInnerViews(openSize: target.size)
        }
        pane.window.displayIfNeeded()
    }

    private func relayout() {
        if isExpanded { layoutOpen() } else { layoutClosed() }
    }

    private func screenChanged() {
        let now = IslandGeometry.current(ear: geometry.ear)
        guard now != geometry else { return }
        geometry = now
        applyGeometry()
        relayout()
    }

    // MARK: Pointer and keyboard

    /// Where the pointer is, in screen coordinates. Tests put it where they need it.
    var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }

    private var pointerIsInside: Bool {
        pane.window.frame.insetBy(dx: -8, dy: -8).contains(pointerLocation())
    }

    private func pointerEntered() {
        guard !isExpanded, pendingExpand == nil else { return }
        // A short wait, so that a pointer on its way to the menu bar does not open the island.
        pendingExpand = after(0.15) { [weak self] in
            guard let self else { return }
            self.pendingExpand = nil
            if self.pointerIsInside { self.setExpanded(true) }
        }
    }

    private func clicked() {
        if palette != nil { closePalette(); return }
        setExpanded(true)
        panel?.allowsKey = true
        pane.window.makeKey()
        focusContent()
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(menuBegan(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuEnded(_:)), name: NSMenu.didEndTrackingNotification, object: nil)
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        let center = NotificationCenter.default
        for name in [NSMenu.didBeginTrackingNotification, NSMenu.didEndTrackingNotification] {
            center.removeObserver(self, name: name, object: nil)
        }
        trackingMenus.removeAllObjects()
    }

    @objc private func menuBegan(_ note: Notification) {
        guard let menu = note.object as? NSMenu else { return }
        // Include menus opened by keyboard, SwiftUI pickers, and submenus. A menu in a
        // separate workbench window should not pin an idle island.
        guard menuIsOpen || NSApp.currentEvent?.window === pane.window ||
              pointerIsInside || hasKeyboard else { return }
        trackingMenus.add(menu)
    }

    @objc private func menuEnded(_ note: Notification) {
        guard let menu = note.object as? NSMenu, trackingMenus.contains(menu) else { return }
        trackingMenus.remove(menu)
        if !menuIsOpen {
            // Give the pointer time to travel back from the bottom of a long menu.
            holdOpenUntil = max(holdOpenUntil, Date().addingTimeInterval(0.9))
        }
    }

    /// Closes the open island once nothing holds it open any more.
    private func poll() {
        guard isExpanded, cycleTimer == nil else { return }
        let now = Date()
        if isPinned || hasKeyboard || currentTool?.keepsIslandOpen == true || pointerIsInside || menuIsOpen || now < holdOpenUntil || NSApp.modalWindow != nil {
            lastReasonToStayOpen = now
        } else if now.timeIntervalSince(lastReasonToStayOpen) > 0.4 {
            setExpanded(false)
        }
    }

    func islandPanelDidCancel(_ panel: IslandPanel) { dismiss() }

    /// Escape closes the tool picker before dismissing the content underneath.
    func dismiss() {
        if body.dismissChoices() { return }
        if palette != nil {
            closePalette()
            return
        }
        if showsDetails {
            setDetailsShown(false)
            return
        }
        giveUpKey()
        if !isPinned && !pointerIsInside {
            holdOpenUntil = .distantPast
            setExpanded(false)
        }
    }

    /// Hands the keyboard back to the app the user was working in.
    private func giveUpKey() {
        guard let panel else { return }
        let hadKey = panel.isKeyWindow
        panel.allowsKey = false
        isKey = false
        guard hadKey else { return }
        panel.makeFirstResponder(nil)
        // A key window keeps the keyboard until it leaves the screen. Out and in again, within one screen update.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        Foreground.giveBack()
    }

    func focusContent() {
        guard pane.window.isKeyWindow, !showsDetails, let view = current?.tool?.preferredFirstResponder else { return }
        pane.window.makeFirstResponder(view)
    }

    // MARK: Tools

    /// The tool with this identifier, if it has been shown already.
    func tool(_ id: String) -> OffAirTool? {
        slots.first { $0.manifest.id == id }?.tool
    }

    /// Brings a tool to the front. The first time, this is what creates it.
    func showTool(_ id: String) {
        showPage(.tool(id))
    }

    @objc func goBack() {
        guard let last = history.last else { return }
        showPage(last.destination, returning: true)
        focusContent()
    }

    /// Utilities and templates live in the same panel, outside the registry of selectable tools.
    func showPage(_ destination: Workspace.Destination, returning: Bool = false) {
        body.dismissChoices()
        let type: OffAirTool.Type
        var task: TaskPlugin?
        switch destination {
        case .tool(let id):
            guard let slot = slots.first(where: { $0.manifest.id == id }) else { return }
            type = slot.type
        case .settings:
            guard pane.setProtected(true) else { NSSound.beep(); return }
            type = SettingsTool.self
        case .store:
            guard catalog != nil else { return }
            type = PluginStoreTool.self
        case .template(let id):
            guard !registry.disabled.contains("solve"), let plugin = catalog?.tasks.first(where: { $0.id == id }) else { return }
            type = SolveTool.self
            task = plugin
        }
        closePalette()
        let slot = allSlots.first { $0.destination == destination } ?? ToolSlot(type, destination: destination)
        if !builtIns.contains(where: { $0 === slot }) { extras[destination] = slot }
        history.removeAll { $0 === slot }
        if !returning, let current, current !== slot { history.append(current) }
        current = slot
        if slot.tool == nil {
            let context = ToolContext(settings: ToolSettings(toolID: slot.manifest.id), surface: link,
                                      ai: ToolAI(service: ai, manifest: slot.manifest),
                                      screen: slot.manifest.needs.contains(.screenCapture) ? makeScreenSource() : nil)
            let tool: OffAirTool
            if destination == .settings { tool = SettingsTool(context: context, service: ai) }
            else if destination == .store, let catalog { tool = PluginStoreTool(context: context, catalog: catalog) }
            else if slot.type == UsageTool.self { tool = UsageTool(ledger: ai.usage ?? .shared, compact: true, reader: usageReader) }
            else { tool = slot.type.init(context: context) }
            let view = tool.makeView()
            if let task { (tool as? SolveTool)?.configure(plugin: task) }
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: body.topAnchor),
                view.leadingAnchor.constraint(equalTo: body.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            ])
            slot.tool = tool
            slot.view = view
        }
        if showsDetails { setDetailsShown(false) } else { updatePages() }
        updateActivation()
    }

    /// A tool is in front while the island is open and shows it. Tools are told when that changes, and only then.
    private func updateActivation() {
        // The tool that leaves the front hears of it before the one that takes its place.
        for slot in allSlots where slot.isActive && !(isExpanded && !showsDetails && slot === current) {
            slot.isActive = false
            slot.tool?.deactivate()
        }
        if isExpanded, !showsDetails, let current, !current.isActive, let tool = current.tool {
            current.isActive = true
            tool.activate()
        }
    }

    private func updatePages() {
        for slot in allSlots {
            slot.view?.isHidden = showsDetails || slot !== current
        }
        detailsHost?.isHidden = !showsDetails
        updateToolButton()
        updateGlyphs()
        if isExpanded { layoutOpen() }
    }

    private func updateToolButton() {
        back.isHidden = history.isEmpty || palette != nil || showsDetails
        toolButton.isHidden = slots.count < 2 && palette == nil && catalog == nil
        if palette != nil {
            toolButton.symbolName = "xmark.circle.fill"
            toolButton.toolTip = Strings.closeTools
        } else if catalog == nil, slots.count == 2, let other = slots.first(where: { $0 !== current }) {
            toolButton.symbolName = other.manifest.symbol
            toolButton.toolTip = Strings.tipShow(other.manifest)
        } else {
            toolButton.symbolName = "square.grid.2x2"
            toolButton.toolTip = Strings.tipTools
        }
        toolButton.setAccessibilityLabel(toolButton.toolTip)
    }

    private func updateGlyphs() {
        let level = pane.status.level
        statusGlyph.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        statusGlyph.image = NSImage(systemSymbolName: level.symbolName, accessibilityDescription: level.shortLabel)
        statusGlyph.contentTintColor = level.tint
        let name = isPinned ? "pin.fill" : (current?.manifest.symbol ?? "square.grid.2x2")
        pageGlyph.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    @objc private func switchTool() {
        if palette != nil {
            closePalette()
        } else if catalog == nil, slots.count == 2, let other = slots.first(where: { $0 !== current }) {
            showTool(other.manifest.id)
            focusContent()
        } else {
            showPalette(.island)
        }
    }

    /// The picker makes room above the tool, so browsing doesn't interrupt a running task.
    func showPalette(_ placement: ToolPlacement) {
        body.dismissChoices()
        guard isExpanded, placement == .island || openWorkspace != nil else { return }
        let tools = registry.available.map { $0.manifest }
        guard !tools.isEmpty else { closePalette(); return }
        let picker = palette ?? ToolPalette()
        if palette == nil {
            picker.onModeChange = { [weak self] in self?.showPalette($0) }
            picker.onChoose = { [weak self] id, placement in
                guard let self, self.palette != nil else { return }
                if placement == .island {
                    self.showTool(id)
                    self.focusContent()
                } else {
                    self.closePalette()
                    self.openWorkspace?(id)
                }
            }
            if openStore != nil {
                picker.onStore = { [weak self] placement in
                    guard let self else { return }
                    self.closePalette()
                    if placement == .island { self.showPage(.store) }
                    else { self.openStore?() }
                }
            }
            picker.translatesAutoresizingMaskIntoConstraints = false
            expandedView.addSubview(picker)
            NSLayoutConstraint.activate([
                picker.topAnchor.constraint(equalTo: banner.bottomAnchor),
                picker.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
                picker.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
                picker.bottomAnchor.constraint(equalTo: body.topAnchor),
            ])
            palette = picker
        }
        picker.display(tools, in: placement, currentID: currentToolID, canOpenWorkspace: openWorkspace != nil)
        // Resize the panel before imposing the picker height on a small workbench.
        layoutOpen()
        bodyTop.constant = picker.preferredHeight
        updateToolButton()
        layoutOpen()
    }

    private func closePalette() {
        guard let palette else { return }
        palette.removeFromSuperview()
        self.palette = nil
        bodyTop.constant = 0
        updateToolButton()
        if isExpanded { layoutOpen() }
    }

    /// The first tool that fits, the one in front before the others.
    private func firstSlot(where fits: (OffAirTool.Type) -> Bool) -> ToolSlot? {
        if let current, fits(current.type) { return current }
        return slots.first { fits($0.type) }
    }

    func textReceiver(bringToFront: Bool) -> TextReceiving? {
        guard let slot = firstSlot(where: { $0 is TextReceiving.Type }) else { return nil }
        if bringToFront { showTool(slot.manifest.id) }
        return slot.tool as? TextReceiving
    }

    func urlReceiver(bringToFront: Bool) -> URLReceiving? {
        guard let slot = firstSlot(where: { $0 is URLReceiving.Type }) else { return nil }
        if bringToFront { showTool(slot.manifest.id) }
        return slot.tool as? URLReceiving
    }

    /// The island has no title bar to hang a sheet from, so the panel stands alone.
    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        panel.sharingType = .none
        Foreground.take()
        let response = panel.runModal()
        completion(response)
        Foreground.giveBack()
    }

    // MARK: Protection, pin, size

    func setProtected(_ on: Bool) {
        if !pane.setProtected(on) { NSSound.beep() }
    }

    func setPinned(_ on: Bool) {
        isPinned = on
        pinButton.symbolName = on ? "pin.fill" : "pin"
        updateGlyphs()
        if on { setExpanded(true) }
    }

    @objc private func togglePin() { setPinned(!isPinned) }

    private static var storedEar: CGFloat {
        UserDefaults.standard.object(forKey: "islandShowsState") as? Bool == false ? 0 : IslandGeometry.standardEar
    }

    /// Whether the closed island reaches past the camera housing to show its state.
    var showsStateWhenClosed: Bool { geometry.ear > 0 }

    /// Off, the closed island is no wider than the camera housing. It then covers nothing of the menu bar,
    /// which matters in an app whose menus reach the housing.
    func setShowsStateWhenClosed(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "islandShowsState")
        geometry.ear = on ? IslandGeometry.standardEar : 0
        applyGeometry()
        relayout()
    }

    func setSize(_ wanted: Size) {
        size = wanted
        UserDefaults.standard.set(wanted.rawValue, forKey: "islandSize")
        relayout()
    }

    private func statusChanged(_ status: OffAirStatus) {
        chip.level = status.level
        updateGlyphs()
        switch status.level {
        case .hidden:
            banner.isHidden = true
            bannerHeight.constant = 0
        case .visible:
            banner.show(Strings.bannerVisibleIsland, level: .visible)
            banner.isHidden = false
            bannerHeight.constant = 26
        case .failing:
            let text = status.problems.map { problem -> String in
                switch problem {
                case .notApplied: return Strings.problemNotApplied
                case .auxiliaryWindowsExposed(let count): return Strings.problemAuxiliary(count)
                }
            }.joined(separator: " ")
            banner.show(text, level: .failing)
            banner.isHidden = false
            bannerHeight.constant = 26
        }
        if showsDetails { setDetailsShown(true) }
        onStatusChange?(status)
    }

    // MARK: Details

    @objc func toggleDetails() { setDetailsShown(!showsDetails) }

    /// Replaces the content with the explanation of the current state and the switch, or puts the content back.
    func setDetailsShown(_ shown: Bool) {
        body.dismissChoices()
        closePalette()
        detailsHost?.removeFromSuperview()
        detailsHost = nil
        details = nil
        showsDetails = shown
        updateActivation()
        if shown {
            let controller = StatusDetailsController(status: pane.status)
            controller.onToggle = { [weak self] on in
                // A moment later: the switch finishes its click before the window under it is replaced.
                self?.after(0.05) { self?.setProtected(on) }
            }
            controller.onLearnMore = { NSWorkspace.shared.open(PaneController.helpURL) }
            let host = NSView()
            host.translatesAutoresizingMaskIntoConstraints = false
            controller.view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(controller.view)
            body.addSubview(host)
            NSLayoutConstraint.activate([
                host.topAnchor.constraint(equalTo: body.topAnchor),
                host.leadingAnchor.constraint(equalTo: body.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                host.bottomAnchor.constraint(equalTo: body.bottomAnchor),
                controller.view.topAnchor.constraint(equalTo: host.topAnchor),
                controller.view.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            ])
            details = controller
            detailsHost = host
            setExpanded(true)
        }
        updatePages()
    }

    // MARK: Menu

    func setUpdateAvailable(_ available: Bool) {
        moreButton.symbolName = available ? "arrow.down.circle.fill" : "ellipsis"
        moreButton.toolTip = available ? Strings.updateAvailable + " · " + Strings.help : Strings.tipMore
        moreButton.setAccessibilityLabel(moreButton.toolTip)
    }

    @objc private func showMenu() {
        closePalette()
        guard !body.dismissChoices(), let menu = menuProvider?(self) else { return }
        body.present(menu)
    }

    // MARK: Window delegate

    func windowDidBecomeKey(_ notification: Notification) {
        isKey = true
    }

    func windowDidResignKey(_ notification: Notification) {
        // The user clicked somewhere else. The island does not take the keyboard again by itself.
        isKey = false
        panel?.allowsKey = false
        lastReasonToStayOpen = Date()
    }

    private func didClose() {
        body.dismissChoices()
        for slot in allSlots where slot.isActive {
            slot.isActive = false
            slot.tool?.deactivate()
        }
        stopPolling()
        cycleTimer?.invalidate()
        cycleTimer = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        onClose?()
    }
}
