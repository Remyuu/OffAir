import AppKit
import OffAir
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

    /// Text, the address field and web pages take the keyboard when clicked. Buttons and switches do not.
    private static func isTypedInto(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if current is NSTextView || current is NSTextField || current is AddressBar || current is WKWebView { return true }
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

/// A scroll bar that draws its knob only.
private final class IslandScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { self == IslandScroller.self }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
}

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

/// OffAir as an island at the top of the screen.
///
/// Closed, it is the camera housing made slightly wider, with the protection state on its left.
/// Move the pointer onto it and it opens into a note or a web page; move away and it closes.
/// Click into it to type: it then stays open until you click somewhere else or press Escape.
@MainActor
final class IslandController: NSObject, ContentSurface, IslandPanelDelegate, WKNavigationDelegate, WKUIDelegate {
    enum Page { case note, web }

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
    private(set) var page = Page.note
    private(set) var showsDetails = false
    private(set) var size: Size
    private(set) var webView: OffAirWebView?

    var textView: OffAirTextView? { noteView }

    private let root = IslandRootView()
    private let shape = NSView()
    private let compactView = NSView()
    private let statusGlyph = NSImageView()
    private let pageGlyph = NSImageView()
    private let expandedView = NSView()
    private let chip = StatusPill()
    private let pageButton = SymbolButton(symbol: "globe", tip: Strings.tipShowWeb)
    private let pinButton = SymbolButton(symbol: "pin", tip: Strings.tipKeepOpen)
    private let moreButton = SymbolButton(symbol: "ellipsis", tip: Strings.tipMore)
    private let banner = Banner()
    private let body = NSView()
    private let noteScroll: NSScrollView
    private let noteView: OffAirTextView
    private let addressBar = AddressBar()
    private var webContainer: NSView?
    private var webEmpty: NSView?
    private var backButton: SymbolButton?
    private var forwardButton: SymbolButton?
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
    private var menuIsOpen = false
    /// The island's panel is the key window. Kept here because a replaced panel cannot be asked any more.
    private var isKey = false

    private var panel: IslandPanel? { pane.window as? IslandPanel }
    /// The island was clicked into and still has the keyboard.
    private var hasKeyboard: Bool { panel?.allowsKey == true && pane.window.isKeyWindow }

    /// - Parameters:
    ///   - geometry: Where to sit. Leave out to follow the display with the camera housing.
    ///   - isProtected: Start hidden from screen sharing.
    ///   - size: Size when open. Leave out to use the size chosen last time.
    init(geometry: IslandGeometry? = nil, isProtected: Bool = true, size: Size? = nil) {
        let placed = geometry ?? IslandGeometry.current(ear: IslandController.storedEar)
        self.geometry = placed
        followsScreen = geometry == nil
        self.size = size ?? Size(rawValue: UserDefaults.standard.string(forKey: "islandSize") ?? "") ?? .medium
        (noteScroll, noteView) = OffAirTextView.makeScrollable()
        pane = OffAirWindow(contentRect: placed.collapsedFrame, styleMask: IslandPanel.style, isProtected: isProtected, windowClass: IslandPanel.self)
        super.init()

        // The title is fixed and says nothing about the content: capture software lists window titles.
        pane.window.title = Strings.appName
        buildViews()
        pane.contentView = root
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

        chip.isCompact = true
        chip.target = self
        chip.action = #selector(toggleDetails)
        pageButton.target = self
        pageButton.action = #selector(togglePage)
        pinButton.target = self
        pinButton.action = #selector(togglePin)
        moreButton.target = self
        moreButton.action = #selector(showMenu)

        noteView.isRichText = true
        noteView.importsGraphics = true
        noteView.allowsImageEditing = true
        noteView.allowsUndo = true
        noteView.usesFindBar = true
        noteView.isIncrementalSearchingEnabled = true
        noteView.font = .systemFont(ofSize: 14)
        // The system text colour, not a fixed white: the adaptive mapping below turns the colours stored
        // in the text around for a dark appearance, so text pasted in black stays readable on the island.
        noteView.textColor = .textColor
        noteView.insertionPointColor = .white
        noteView.drawsBackground = false
        noteView.usesAdaptiveColorMappingForDarkAppearance = true
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        noteView.defaultParagraphStyle = paragraph
        noteView.typingAttributes[.paragraphStyle] = paragraph
        noteView.textContainerInset = NSSize(width: 12, height: 8)
        noteView.placeholder = Strings.notePlaceholder
        noteScroll.borderType = .noBorder
        noteScroll.drawsBackground = false
        // Only when there is something to scroll, and without a track: a grey strip does not belong on the island.
        noteScroll.autohidesScrollers = true
        noteScroll.verticalScroller = IslandScroller()

        for view in [chip, pageButton, pinButton, moreButton, banner, body] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            expandedView.addSubview(view)
        }
        noteScroll.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(noteScroll)

        headerConstraints = [chip, pageButton, pinButton, moreButton].map {
            $0.centerYAnchor.constraint(equalTo: expandedView.topAnchor, constant: geometry.headerHeight / 2)
        }
        bannerTop = banner.topAnchor.constraint(equalTo: expandedView.topAnchor, constant: geometry.headerHeight)
        bannerHeight = banner.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate(headerConstraints + [
            chip.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor, constant: 10),
            moreButton.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor, constant: -8),
            pinButton.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -1),
            pageButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -1),
            bannerTop,
            bannerHeight,
            banner.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            body.topAnchor.constraint(equalTo: banner.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: expandedView.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: expandedView.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: expandedView.bottomAnchor),
            noteScroll.topAnchor.constraint(equalTo: body.topAnchor),
            noteScroll.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            noteScroll.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            noteScroll.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -6),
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

    private func buildWebPage() -> NSView {
        let wv = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        webView = wv

        let back = SymbolButton(symbol: "chevron.left", tip: Strings.tipBack)
        back.target = self
        back.action = #selector(goBack)
        back.isEnabled = false
        let forward = SymbolButton(symbol: "chevron.right", tip: Strings.tipForward)
        forward.target = self
        forward.action = #selector(goForward)
        forward.isEnabled = false
        let reload = SymbolButton(symbol: "arrow.clockwise", tip: Strings.tipReload)
        reload.target = self
        reload.action = #selector(reloadPage)
        backButton = back
        forwardButton = forward

        addressBar.placeholder = Strings.addressPlaceholder
        addressBar.field.target = self
        addressBar.field.action = #selector(loadAddress)
        let row = NSStackView(views: [back, forward, reload, addressBar])
        row.orientation = .horizontal
        row.spacing = 2

        // Shown until the first page loads, instead of a blank white rectangle.
        let empty = NSBox()
        empty.boxType = .custom
        empty.borderWidth = 0
        empty.fillColor = .black
        let globe = NSImageView()
        globe.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        globe.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 28, weight: .light)
        globe.contentTintColor = NSColor(white: 1, alpha: 0.3)
        let hint = NSTextField(wrappingLabelWithString: Strings.webEmpty)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = NSColor(white: 1, alpha: 0.5)
        hint.alignment = .center
        let stack = NSStackView(views: [globe, hint])
        stack.orientation = .vertical
        stack.spacing = 10
        webEmpty = empty

        let container = NSView()
        for view in [row, wv, empty, stack] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        container.addSubview(row)
        container.addSubview(wv)
        container.addSubview(empty)
        empty.addSubview(stack)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            row.heightAnchor.constraint(equalToConstant: 28),
            wv.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 6),
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            empty.topAnchor.constraint(equalTo: wv.topAnchor),
            empty.leadingAnchor.constraint(equalTo: wv.leadingAnchor),
            empty.trailingAnchor.constraint(equalTo: wv.trailingAnchor),
            empty.bottomAnchor.constraint(equalTo: wv.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: empty.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: empty.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: empty.widthAnchor, constant: -40),
        ])
        return container
    }

    // MARK: Opening and closing

    /// Opens or closes the island.
    func setExpanded(_ open: Bool, animated: Bool = true) {
        pendingExpand?.invalidate()
        pendingExpand = nil
        guard open != isExpanded else { return }
        isExpanded = open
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
            }
        } else {
            stopPolling()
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
        if showsDetails, let details {
            wanted.height = max(wanted.height, geometry.headerHeight + bannerHeight.constant + details.view.fittingSize.height + 14)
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
        addressBar.preferredWidth = openSize.width - 8 - 10 - 3 * 28 - 3 * 2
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
        setExpanded(true)
        panel?.allowsKey = true
        pane.window.makeKey()
        focusContent()
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Closes the open island once nothing holds it open any more.
    private func poll() {
        guard isExpanded, cycleTimer == nil else { return }
        let now = Date()
        if isPinned || hasKeyboard || pointerIsInside || menuIsOpen || now < holdOpenUntil || NSApp.modalWindow != nil {
            lastReasonToStayOpen = now
        } else if now.timeIntervalSince(lastReasonToStayOpen) > 0.4 {
            setExpanded(false)
        }
    }

    func islandPanelDidCancel(_ panel: IslandPanel) { dismiss() }

    /// Escape: leave the details, or hand the keyboard back and close.
    func dismiss() {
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
        guard pane.window.isKeyWindow, !showsDetails else { return }
        switch page {
        case .note: pane.window.makeFirstResponder(noteView)
        case .web:
            if webEmpty?.isHidden == false {
                pane.window.makeFirstResponder(addressBar.field)
            } else if let webView {
                pane.window.makeFirstResponder(webView)
            }
        }
    }

    // MARK: Content

    func showPage(_ wanted: Page) {
        page = wanted
        if wanted == .web, webContainer == nil {
            let container = buildWebPage()
            container.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(container)
            NSLayoutConstraint.activate([
                container.topAnchor.constraint(equalTo: body.topAnchor),
                container.leadingAnchor.constraint(equalTo: body.leadingAnchor),
                container.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                container.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            ])
            webContainer = container
            placeInnerViews(openSize: expandedFrame.size)
        }
        if showsDetails { setDetailsShown(false) } else { updatePages() }
    }

    private func updatePages() {
        noteScroll.isHidden = showsDetails || page != .note
        webContainer?.isHidden = showsDetails || page != .web
        detailsHost?.isHidden = !showsDetails
        pageButton.symbolName = page == .note ? "globe" : "note.text"
        pageButton.toolTip = page == .note ? Strings.tipShowWeb : Strings.tipShowNote
        updateGlyphs()
        if isExpanded { layoutOpen() }
    }

    private func updateGlyphs() {
        let level = pane.status.level
        statusGlyph.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        statusGlyph.image = NSImage(systemSymbolName: level.symbolName, accessibilityDescription: level.shortLabel)
        statusGlyph.contentTintColor = level.tint
        let name = isPinned ? "pin.fill" : (page == .note ? "note.text" : "globe")
        pageGlyph.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    func setText(_ text: String, fontSize: CGFloat?) {
        showPage(.note)
        noteView.setPlainText(text, fontSize: fontSize)
    }

    func appendText(_ text: String) { noteView.appendPlainText(text) }

    @discardableResult
    func insertFile(_ url: URL) -> Bool {
        showPage(.note)
        return noteView.appendFile(url)
    }

    func load(_ url: URL) {
        showPage(.web)
        guard let webView else { return }
        addressBar.field.stringValue = url.isFileURL ? url.path : url.absoluteString
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    @objc private func loadAddress() {
        guard let url = PaneController.url(fromUserInput: addressBar.field.stringValue) else { return }
        load(url)
        if let webView { pane.window.makeFirstResponder(webView) }
    }

    @objc private func goBack() { webView?.goBack() }
    @objc private func goForward() { webView?.goForward() }
    @objc private func reloadPage() { webView?.reload() }

    @objc private func togglePage() {
        showPage(page == .note ? .web : .note)
        focusContent()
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
        detailsHost?.removeFromSuperview()
        detailsHost = nil
        details = nil
        showsDetails = shown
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

    @objc private func showMenu() {
        guard let menu = menuProvider?(self) else { return }
        menuIsOpen = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: moreButton)
        menuIsOpen = false
        lastReasonToStayOpen = Date()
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
        stopPolling()
        cycleTimer?.invalidate()
        cycleTimer = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        onClose?()
    }

    // MARK: Web view delegates

    private func updateNavigationState() {
        backButton?.isEnabled = webView?.canGoBack ?? false
        forwardButton?.isEnabled = webView?.canGoForward ?? false
        backButton?.needsDisplay = true
        forwardButton?.needsDisplay = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        webEmpty?.isHidden = true
        if let url = webView.url, url.scheme != "about", addressBar.field.currentEditor() == nil {
            addressBar.field.stringValue = url.isFileURL ? url.path : url.absoluteString
        }
        updateNavigationState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { updateNavigationState() }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { updateNavigationState() }

    /// Links that ask for a new window open in place, so the page never leaves the island.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.sharingType = .none
        Foreground.take()
        let urls = panel.runModal() == .OK ? panel.urls : nil
        Foreground.giveBack()
        completionHandler(urls)
    }
}
