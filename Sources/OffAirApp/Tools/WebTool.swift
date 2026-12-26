import AppKit
import OffAir
import OffAirKit
import WebKit

/// The address field of the web page. It draws its own rounded background, so it looks the same
/// whatever the toolbar of the running macOS version puts behind it.
final class AddressBar: NSView, KeyboardInputView {
    let field = NSTextField()
    private var width: NSLayoutConstraint!

    /// The toolbar does not squeeze custom views, it moves them into its overflow menu. So the
    /// bar is told how wide it may be.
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

/// A view that says when its width changes.
private final class WidthReportingView: NSView {
    var onWidthChange: ((CGFloat) -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { onWidthChange?(newSize.width) }
    }
}

/// The web page.
///
/// On the island its controls sit in a row above the page. In a window they go into the toolbar.
@MainActor
final class WebTool: NSObject, OffAirTool, URLReceiving, WKNavigationDelegate, WKUIDelegate {
    static let manifest = ToolManifest(
        id: "web",
        name: ["en": "Web Page", "zh-Hans": "网页", "ja": "Web ページ"],
        symbol: "globe",
        needs: [.network],
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 860, height: 600), minimumSize: NSSize(width: 640, height: 220)))

    let webView: OffAirWebView
    private let context: ToolContext
    private let addressBar = AddressBar()
    private var emptyState: NSView?
    /// The island's buttons.
    private var backButton: SymbolButton?
    private var forwardButton: SymbolButton?
    /// The window's toolbar buttons.
    private var navigationGroup: NSToolbarItemGroup?

    init(context: ToolContext) {
        self.context = context
        webView = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        addressBar.placeholder = Strings.addressPlaceholder
        addressBar.field.target = self
        addressBar.field.action = #selector(loadAddress)
    }

    // MARK: Views

    func makeView() -> NSView {
        let onIsland = context.surface.placement == .island

        // Shown until the first page loads, instead of a blank white rectangle.
        let empty = NSBox()
        empty.boxType = .custom
        empty.borderWidth = 0
        empty.fillColor = onIsland ? .black : .textBackgroundColor
        let globe = NSImageView()
        globe.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        globe.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: onIsland ? 28 : 34, weight: .light)
        globe.contentTintColor = onIsland ? NSColor(white: 1, alpha: 0.3) : .tertiaryLabelColor
        let hint = NSTextField(wrappingLabelWithString: Strings.webEmpty)
        hint.font = .systemFont(ofSize: onIsland ? 12 : 13)
        hint.textColor = onIsland ? NSColor(white: 1, alpha: 0.5) : .secondaryLabelColor
        hint.alignment = .center
        let stack = NSStackView(views: [globe, hint])
        stack.orientation = .vertical
        stack.spacing = onIsland ? 10 : 12
        emptyState = empty

        let container = WidthReportingView()
        for view in [webView, empty, stack] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        container.addSubview(webView)
        container.addSubview(empty)
        empty.addSubview(stack)
        var constraints = [
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            empty.topAnchor.constraint(equalTo: webView.topAnchor),
            empty.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
            empty.trailingAnchor.constraint(equalTo: webView.trailingAnchor),
            empty.bottomAnchor.constraint(equalTo: webView.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: empty.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: empty.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: empty.widthAnchor, constant: onIsland ? -40 : -48),
        ]
        if onIsland {
            let row = makeIslandControls()
            row.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(row)
            constraints += [
                row.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
                row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                row.heightAnchor.constraint(equalToConstant: 28),
                webView.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 6),
            ]
            // What the row has left after its margins, its three buttons and the gaps between them.
            container.onWidthChange = { [weak self] width in
                self?.addressBar.preferredWidth = width - 8 - 10 - 3 * 28 - 3 * 2
            }
        } else {
            constraints.append(webView.topAnchor.constraint(equalTo: container.topAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        return container
    }

    /// Back, forward, reload and the address, in one row.
    private func makeIslandControls() -> NSView {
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

        let row = NSStackView(views: [back, forward, reload, addressBar])
        row.orientation = .horizontal
        row.spacing = 2
        return row
    }

    func toolbarItems() -> [NSToolbarItem] {
        let images = ["chevron.left", "chevron.right"].compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        let group = NSToolbarItemGroup(itemIdentifier: NSToolbarItem.Identifier("offair.navigation"), images: images, selectionMode: .momentary,
                                       labels: [Strings.tipBack, Strings.tipForward], target: self, action: #selector(navigate(_:)))
        group.label = Strings.tipBack
        group.autovalidates = false
        for (item, tip) in zip(group.subitems, [Strings.tipBack, Strings.tipForward]) {
            item.toolTip = tip
            item.autovalidates = false
            item.isEnabled = false
        }
        navigationGroup = group

        let reload = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("offair.reload"))
        reload.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: Strings.tipReload)
        reload.label = Strings.tipReload
        reload.toolTip = Strings.tipReload
        reload.isBordered = true
        reload.target = self
        reload.action = #selector(reloadPage)
        reload.autovalidates = false

        let address = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("offair.address"))
        address.view = addressBar
        address.label = Strings.addressPlaceholder
        return [group, reload, address]
    }

    /// The address bar takes what the two navigation buttons and the reload button leave.
    func toolbarWidthChanged(_ width: CGFloat) {
        addressBar.preferredWidth = width - 200
    }

    var preferredFirstResponder: NSView? {
        emptyState?.isHidden == false ? addressBar.field : webView
    }

    // MARK: Loading

    func load(_ url: URL) {
        addressBar.field.stringValue = url.isFileURL ? url.path : url.absoluteString
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    /// Turns what was typed into the address field into an address.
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
        guard let url = WebTool.url(fromUserInput: addressBar.field.stringValue) else { return }
        load(url)
        webView.window?.makeFirstResponder(webView)
    }

    @objc private func goBack() { webView.goBack() }
    @objc private func goForward() { webView.goForward() }
    @objc private func reloadPage() { webView.reload() }

    @objc private func navigate(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { webView.goBack() } else { webView.goForward() }
    }

    private func updateNavigationState() {
        backButton?.isEnabled = webView.canGoBack
        forwardButton?.isEnabled = webView.canGoForward
        backButton?.needsDisplay = true
        forwardButton?.needsDisplay = true
        if let items = navigationGroup?.subitems, items.count == 2 {
            items[0].isEnabled = webView.canGoBack
            items[1].isEnabled = webView.canGoForward
        }
    }

    // MARK: Web view delegates

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        emptyState?.isHidden = true
        if let url = webView.url, url.scheme != "about", addressBar.field.currentEditor() == nil {
            addressBar.field.stringValue = url.isFileURL ? url.path : url.absoluteString
        }
        updateNavigationState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { updateNavigationState() }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { updateNavigationState() }

    /// Links that ask for a new window open in place, so the page never leaves the place that is hidden.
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
        context.surface.present(panel) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}
