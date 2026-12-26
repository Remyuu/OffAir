import AppKit
import OffAir
import OffAirKit

private extension NSToolbarItem.Identifier {
    static let status = NSToolbarItem.Identifier("offair.status")
    static let pin = NSToolbarItem.Identifier("offair.pin")
    static let more = NSToolbarItem.Identifier("offair.more")
}

/// A strip across the top of the content that appears only when the window is not hidden.
final class Banner: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var tint = NSColor.systemOrange

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ text: String, level: OffAirStatus.Level) {
        label.stringValue = text
        tint = level.tint
        icon.image = NSImage(systemSymbolName: level.symbolName, accessibilityDescription: nil)
        icon.contentTintColor = tint
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = tint.withAlphaComponent(0.18).cgColor
        }
    }
}

/// One OffAir window: a single tool, with the status pill in its toolbar.
@MainActor
final class PaneController: NSObject, ContentSurface, NSToolbarDelegate {
    static let helpURL = URL(string: "https://github.com/Remyuu/OffAir#what-it-does-and-what-it-cannot-do")!

    let manifest: ToolManifest
    let tool: OffAirTool
    let pane: OffAirWindow
    var onClose: ((PaneController) -> Void)?
    var onStatusChange: ((OffAirStatus) -> Void)?
    /// Builds the menu behind the "more" button. The app shows no menu bar, so its commands live there.
    var menuProvider: ((PaneController) -> NSMenu)?

    private(set) var isPinned = false

    var currentTool: OffAirTool? { tool }
    /// A tool that is declared visible stays visible: its window cannot be hidden from screen sharing.
    var canHide: Bool { manifest.surface == .hidden }

    /// The text view of a note window and the web view of a web window.
    var textView: OffAirTextView? { (tool as? NoteTool)?.textView }
    var webView: OffAirWebView? { (tool as? WebTool)?.webView }

    private let link: HostSurface
    private let root = NSView()
    private let banner = Banner()
    private var bannerHeight: NSLayoutConstraint!
    private let pill = StatusPill()
    private let moreButton = SymbolButton(symbol: "ellipsis", tip: Strings.tipMore)
    /// What the tool puts into the toolbar, in front of the window's own items.
    private var toolItems: [NSToolbarItem] = []
    private var pinItem: NSToolbarItem?
    private var popover: NSPopover?
    private var isActive = false

    /// - Parameters:
    ///   - type: The tool the window shows.
    ///   - frame: The outer frame of the window, in AppKit screen coordinates.
    ///   - ai: The models the tool may ask. Leave out to use the app's.
    convenience init(tool type: OffAirTool.Type, frame: NSRect, isProtected: Bool = true, ai: AIService? = nil) {
        self.init(manifest: type.manifest, frame: frame, isProtected: isProtected, ai: ai) { type.init(context: $0) }
    }

    /// A window for a tool that the caller makes, for a tool that takes more than a context.
    init(manifest: ToolManifest, frame: NSRect, isProtected: Bool = true, ai: AIService? = nil, make: (ToolContext) -> OffAirTool) {
        let link = HostSurface(placement: .window)
        self.manifest = manifest
        self.link = link
        pane = OffAirWindow(contentRect: frame, isProtected: isProtected && manifest.surface == .hidden)
        tool = make(ToolContext(settings: ToolSettings(toolID: manifest.id), surface: link,
                                ai: ToolAI(service: ai ?? AIService.shared, manifest: manifest)))
        super.init()
        link.host = self

        let window = pane.window
        // The title is fixed and says nothing about the content: capture software lists window titles.
        window.title = Strings.appName
        window.titleVisibility = .hidden
        window.toolbarStyle = .unifiedCompact
        window.tabbingMode = .disallowed
        // Narrower than this, a tool with a wide toolbar item would see it pushed into the toolbar's overflow menu.
        window.minSize = manifest.window.minimumSize

        buildContent()
        pane.contentView = root

        toolItems = tool.toolbarItems()
        let toolbar = NSToolbar(identifier: "offair." + manifest.id)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.setFrame(frame, display: false)

        pill.target = self
        pill.action = #selector(showDetails)
        moreButton.target = self
        moreButton.action = #selector(showMenu)
        pane.onStatusChange = { [weak self] status in self?.statusChanged(status) }
        pane.onClose = { [weak self] in
            guard let self else { return }
            self.popover?.close()
            if self.isActive {
                self.isActive = false
                self.tool.deactivate()
            }
            self.onClose?(self)
        }
        statusChanged(pane.status)

        if !toolItems.isEmpty {
            root.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: root, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fitToolbar() }
            }
            fitToolbar()
        }
    }

    /// Tells the tool what is left of the toolbar after the status pill and the window's own buttons.
    private func fitToolbar() {
        guard !toolItems.isEmpty else { return }
        tool.toolbarWidthChanged(root.bounds.width - pill.intrinsicContentSize.width - 140)
    }

    func show() {
        pane.show()
        // A window opened from a script belongs in front even when another app is active.
        pane.window.orderFrontRegardless()
        focusContent()
        if !isActive {
            isActive = true
            tool.activate()
        }
    }

    func focusContent() {
        if let view = tool.preferredFirstResponder { pane.window.makeFirstResponder(view) }
    }

    // MARK: Content

    private func buildContent() {
        root.translatesAutoresizingMaskIntoConstraints = true
        root.autoresizingMask = [.width, .height]

        banner.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(banner)

        let content = tool.makeView()
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)

        bannerHeight = banner.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: root.topAnchor),
            banner.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bannerHeight,
            content.topAnchor.constraint(equalTo: banner.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
    }

    func textReceiver(bringToFront: Bool) -> TextReceiving? { tool as? TextReceiving }

    func urlReceiver(bringToFront: Bool) -> URLReceiving? { tool as? URLReceiving }

    /// A panel of this window is a sheet on it.
    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        panel.sharingType = .none
        Foreground.take()
        panel.beginSheetModal(for: pane.window) { response in completion(response) }
    }

    // MARK: Protection

    func setProtected(_ on: Bool) {
        popover?.close()
        // A tool that is declared visible stays visible. The switch and the menu command are off for it, so nothing is said here.
        guard canHide || !on else { return }
        if !pane.setProtected(on) { NSSound.beep() }
    }

    func setPinned(_ on: Bool) {
        isPinned = on
        pane.window.level = on ? .floating : .normal
        pinItem?.image = NSImage(systemSymbolName: on ? "pin.fill" : "pin", accessibilityDescription: Strings.tipPin)
    }

    private func statusChanged(_ status: OffAirStatus) {
        pill.level = status.level
        fitToolbar()
        switch status.level {
        case .hidden:
            bannerHeight.constant = 0
            banner.isHidden = true
        case .visible:
            banner.show(Strings.bannerVisible, level: .visible)
            banner.isHidden = false
            bannerHeight.constant = 30
        case .failing:
            let text = status.problems.map { problem -> String in
                switch problem {
                case .notApplied: return Strings.problemNotApplied
                case .auxiliaryWindowsExposed(let n): return Strings.problemAuxiliary(n)
                }
            }.joined(separator: " ")
            banner.show(text, level: .failing)
            banner.isHidden = false
            bannerHeight.constant = 30
        }
        onStatusChange?(status)
    }

    @objc func showDetails() {
        if let popover, popover.isShown {
            popover.close()
            return
        }
        let details = StatusDetailsController(status: pane.status)
        details.canHide = canHide
        details.onToggle = { [weak self] on in
            self?.popover?.close()
            // Next turn of the run loop: the popover must be gone before the window under it is replaced.
            DispatchQueue.main.async { self?.setProtected(on) }
        }
        details.onLearnMore = { NSWorkspace.shared.open(PaneController.helpURL) }
        let p = NSPopover()
        p.behavior = .transient
        p.contentViewController = details
        p.show(relativeTo: pill.bounds, of: pill, preferredEdge: .minY)
        // The popover is a window of its own. It holds no content of yours, and it stays out of sharing anyway.
        details.view.window?.sharingType = .none
        popover = p
    }

    @objc private func togglePin() { setPinned(!isPinned) }

    @objc private func showMenu() {
        guard let menu = menuProvider?(self) else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: moreButton)
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolItems.map(\.itemIdentifier) + [.flexibleSpace, .status, .pin, .more]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if let item = toolItems.first(where: { $0.itemIdentifier == id }) { return item }
        switch id {
        case .status:
            let item = NSToolbarItem(itemIdentifier: id)
            item.view = pill
            item.label = Strings.hideFromSharing
            item.visibilityPriority = .high
            return item
        case .pin:
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = NSImage(systemSymbolName: isPinned ? "pin.fill" : "pin", accessibilityDescription: Strings.tipPin)
            item.label = Strings.keepOnTop
            item.toolTip = Strings.tipPin
            item.isBordered = true
            item.target = self
            item.action = #selector(togglePin)
            item.autovalidates = false
            pinItem = item
            return item
        case .more:
            let item = NSToolbarItem(itemIdentifier: id)
            item.view = moreButton
            item.label = Strings.tipMore
            item.visibilityPriority = .high
            return item
        default:
            return nil
        }
    }
}
