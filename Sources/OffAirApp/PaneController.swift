import AppKit
import OffAir
import UniformTypeIdentifiers
import WebKit

private extension NSToolbarItem.Identifier {
    static let status = NSToolbarItem.Identifier("offair.status")
    static let pin = NSToolbarItem.Identifier("offair.pin")
    static let navigation = NSToolbarItem.Identifier("offair.navigation")
    static let reload = NSToolbarItem.Identifier("offair.reload")
    static let address = NSToolbarItem.Identifier("offair.address")
}

/// A strip across the top of the content that appears only when the window is not hidden.
private final class Banner: NSView {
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

/// The address field of a web window. It draws its own rounded background, so it looks the same
/// whatever the toolbar of the running macOS version puts behind it.
private final class AddressBar: NSView {
    let field = NSTextField()
    private var width: NSLayoutConstraint!

    /// The toolbar does not squeeze custom views, it moves them into its overflow menu. So the
    /// window tells the bar how wide it may be.
    var preferredWidth: CGFloat = 340 {
        didSet { width.constant = min(560, max(AddressBar.minimumWidth, preferredWidth)) }
    }

    static let minimumWidth: CGFloat = 140

    var placeholder = "" { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5)
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.sendsActionOnEndEditing = false
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        width = widthAnchor.constraint(equalToConstant: 340)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 26),
            width,
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    /// Fixed colours, for the same reason as in `StatusPill`: the toolbar must not restyle them.
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = (dark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.06)).cgColor
        field.textColor = dark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0, alpha: 0.85)
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: dark ? NSColor(white: 1, alpha: 0.45) : NSColor(white: 0, alpha: 0.40),
        ])
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }
}

/// One OffAir window: a note or a web page, with the status pill in its toolbar.
@MainActor
final class PaneController: NSObject, NSToolbarDelegate, WKNavigationDelegate, WKUIDelegate {
    enum Kind { case note, web }

    static let helpURL = URL(string: "https://github.com/Remyuu/OffAir#what-it-does-and-what-it-cannot-do")!

    let kind: Kind
    let pane: OffAirWindow
    var onClose: ((PaneController) -> Void)?
    var onStatusChange: ((OffAirStatus) -> Void)?

    private(set) var textView: OffAirTextView?
    private(set) var webView: OffAirWebView?
    private(set) var isPinned = false

    private let root = NSView()
    private let banner = Banner()
    private var bannerHeight: NSLayoutConstraint!
    private let pill = StatusPill()
    private let addressBar = AddressBar()
    private var addressField: NSTextField { addressBar.field }
    private var emptyState: NSView?
    private var navigationGroup: NSToolbarItemGroup?
    private var pinItem: NSToolbarItem?
    private var popover: NSPopover?

    /// - Parameter frame: The outer frame of the window, in AppKit screen coordinates.
    init(kind: Kind, frame: NSRect, isProtected: Bool = true) {
        self.kind = kind
        pane = OffAirWindow(contentRect: frame, isProtected: isProtected)
        super.init()

        let window = pane.window
        // The title is fixed and says nothing about the content: capture software lists window titles.
        window.title = Strings.appName
        window.titleVisibility = .hidden
        window.toolbarStyle = .unifiedCompact
        window.tabbingMode = .disallowed
        // A web window narrower than this would push its address field into the toolbar's overflow menu.
        window.minSize = NSSize(width: kind == .note ? 380 : 640, height: 220)

        buildContent()
        pane.contentView = root

        let toolbar = NSToolbar(identifier: kind == .note ? "offair.note" : "offair.web")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.setFrame(frame, display: false)

        pill.target = self
        pill.action = #selector(showDetails)
        pane.onStatusChange = { [weak self] status in self?.statusChanged(status) }
        pane.onClose = { [weak self] in
            guard let self else { return }
            self.popover?.close()
            self.onClose?(self)
        }
        statusChanged(pane.status)

        if kind == .web {
            root.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: root, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fitAddressBar() }
            }
            fitAddressBar()
        }
    }

    /// Gives the address bar what is left of the toolbar after the buttons and the status pill.
    private func fitAddressBar() {
        addressBar.preferredWidth = root.bounds.width - pill.intrinsicContentSize.width - 300
    }

    func show() {
        pane.show()
        focusContent()
    }

    func focusContent() {
        if let textView { pane.window.makeFirstResponder(textView) }
        if webView != nil, emptyState?.isHidden == false { pane.window.makeFirstResponder(addressField) }
    }

    // MARK: Content

    private func buildContent() {
        root.translatesAutoresizingMaskIntoConstraints = true
        root.autoresizingMask = [.width, .height]

        banner.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(banner)

        let content = kind == .note ? makeNoteView() : makeWebView()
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

    private func makeNoteView() -> NSView {
        let (scroll, tv) = OffAirTextView.makeScrollable()
        tv.isRichText = true
        tv.importsGraphics = true
        tv.allowsImageEditing = true
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.font = .systemFont(ofSize: 15)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        tv.defaultParagraphStyle = paragraph
        tv.typingAttributes[.paragraphStyle] = paragraph
        tv.textContainerInset = NSSize(width: 14, height: 14)
        tv.placeholder = Strings.notePlaceholder
        scroll.borderType = .noBorder
        textView = tv
        return scroll
    }

    private func makeWebView() -> NSView {
        let wv = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.translatesAutoresizingMaskIntoConstraints = false
        webView = wv

        // Shown until the first page loads, instead of a blank white rectangle.
        let empty = NSBox()
        empty.boxType = .custom
        empty.borderWidth = 0
        empty.fillColor = .textBackgroundColor
        empty.translatesAutoresizingMaskIntoConstraints = false
        let globe = NSImageView()
        globe.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        globe.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 34, weight: .light)
        globe.contentTintColor = .tertiaryLabelColor
        let hint = NSTextField(wrappingLabelWithString: Strings.webEmpty)
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        let stack = NSStackView(views: [globe, hint])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        empty.addSubview(stack)
        emptyState = empty

        let container = NSView()
        container.addSubview(wv)
        container.addSubview(empty)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: container.topAnchor),
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            empty.topAnchor.constraint(equalTo: container.topAnchor),
            empty.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            empty.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            empty.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: empty.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: empty.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: empty.widthAnchor, constant: -48),
        ])

        addressBar.placeholder = Strings.addressPlaceholder
        addressField.target = self
        addressField.action = #selector(loadAddress)
        return container
    }

    // MARK: Filling the window from outside

    func setText(_ text: String, fontSize: CGFloat? = nil) {
        guard let tv = textView else { return }
        if let fontSize { tv.font = .systemFont(ofSize: fontSize) }
        tv.string = text
        tv.needsDisplay = true
    }

    func appendText(_ text: String) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let atEnd = tv.visibleRect.maxY >= tv.bounds.maxY - 4
        storage.append(NSAttributedString(string: text, attributes: tv.typingAttributes))
        tv.needsDisplay = true
        if atEnd { tv.scrollToEndOfDocument(nil) }
    }

    /// Puts a text, RTF or image file into the note.
    @discardableResult
    func insertFile(_ url: URL) -> Bool {
        guard let tv = textView, let storage = tv.textStorage else { return false }
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image), let image = NSImage(contentsOf: url) {
            let attachment = NSTextAttachment()
            attachment.image = image
            storage.append(NSAttributedString(attachment: attachment))
        } else if let rich = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            if url.pathExtension.lowercased() == "txt" || rich.length == 0 || rich.attribute(.font, at: 0, effectiveRange: nil) == nil {
                storage.append(NSAttributedString(string: rich.string, attributes: tv.typingAttributes))
            } else {
                storage.append(rich)
            }
        } else {
            return false
        }
        tv.needsDisplay = true
        return true
    }

    func saveNote(to url: URL) throws {
        guard let storage = textView?.textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        let wrapper = try storage.fileWrapper(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
    }

    func load(_ url: URL) {
        guard let wv = webView else { return }
        addressField.stringValue = url.isFileURL ? url.path : url.absoluteString
        if url.isFileURL {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            wv.load(URLRequest(url: url))
        }
    }

    nonisolated static func url(fromUserInput input: String) -> URL? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("/") || s.hasPrefix("~") { return URL(fileURLWithPath: (s as NSString).expandingTildeInPath) }
        if s.contains("://") { return URL(string: s) }
        let host = s.split(separator: "/").first.map(String.init) ?? s
        let isLocal = host.hasPrefix("localhost") || host.hasPrefix("127.") || host.hasPrefix("[::1]")
        return URL(string: (isLocal ? "http://" : "https://") + s)
    }

    @objc private func loadAddress() {
        guard let url = PaneController.url(fromUserInput: addressField.stringValue) else { return }
        load(url)
        if let webView { pane.window.makeFirstResponder(webView) }
    }

    // MARK: Protection

    func setProtected(_ on: Bool) {
        popover?.close()
        if !pane.setProtected(on) { NSSound.beep() }
    }

    func setPinned(_ on: Bool) {
        isPinned = on
        pane.window.level = on ? .floating : .normal
        pinItem?.image = NSImage(systemSymbolName: on ? "pin.fill" : "pin", accessibilityDescription: Strings.tipPin)
    }

    private func statusChanged(_ status: OffAirStatus) {
        pill.level = status.level
        if kind == .web { fitAddressBar() }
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

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        switch kind {
        case .note: return [.flexibleSpace, .status, .pin]
        case .web: return [.navigation, .reload, .address, .flexibleSpace, .status, .pin]
        }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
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
        case .navigation:
            let images = ["chevron.left", "chevron.right"].compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            let group = NSToolbarItemGroup(itemIdentifier: id, images: images, selectionMode: .momentary,
                                           labels: [Strings.tipBack, Strings.tipForward], target: self, action: #selector(navigate(_:)))
            group.label = Strings.tipBack
            group.autovalidates = false
            for (item, tip) in zip(group.subitems, [Strings.tipBack, Strings.tipForward]) {
                item.toolTip = tip
                item.autovalidates = false
                item.isEnabled = false
            }
            navigationGroup = group
            return group
        case .reload:
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: Strings.tipReload)
            item.label = Strings.tipReload
            item.toolTip = Strings.tipReload
            item.isBordered = true
            item.target = self
            item.action = #selector(reload)
            item.autovalidates = false
            return item
        case .address:
            let item = NSToolbarItem(itemIdentifier: id)
            item.view = addressBar
            item.label = Strings.addressPlaceholder
            return item
        default:
            return nil
        }
    }

    @objc private func navigate(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { webView?.goBack() } else { webView?.goForward() }
    }

    @objc private func reload() { webView?.reload() }

    private func updateNavigationState() {
        guard let wv = webView, let items = navigationGroup?.subitems, items.count == 2 else { return }
        items[0].isEnabled = wv.canGoBack
        items[1].isEnabled = wv.canGoForward
    }

    // MARK: Web view delegates

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        emptyState?.isHidden = true
        if let url = webView.url, url.scheme != "about", addressField.currentEditor() == nil {
            addressField.stringValue = url.isFileURL ? url.path : url.absoluteString
        }
        updateNavigationState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { updateNavigationState() }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { updateNavigationState() }

    /// Links that ask for a new window open in this one, so the page never leaves the hidden window.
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
        panel.beginSheetModal(for: pane.window) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}
