import AppKit
import WebKit

/// A web view that does not echo page content into other windows.
///
/// The context menu keeps navigation and plain editing commands and drops the items that quote the
/// selection or hand it to other apps (Look Up, Translate, Share, Services). Link previews and the
/// force-click Look Up popover are switched off.
open class OffAirWebView: WKWebView {
    private static let allowedMenuItems: Set<String> = [
        "WKMenuItemIdentifierCopy", "WKMenuItemIdentifierCut", "WKMenuItemIdentifierPaste", "WKMenuItemIdentifierSelectAll",
        "WKMenuItemIdentifierReload", "WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward",
    ]

    public override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        allowsLinkPreview = false
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        allowsLinkPreview = false
    }

    open override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        for item in menu.items where !OffAirWebView.allowedMenuItems.contains(item.identifier?.rawValue ?? "") {
            menu.removeItem(item)
        }
        menu.allowsContextMenuPlugIns = false
    }

    open override func quickLook(with event: NSEvent) {}

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeForceClickLookUp(from: self)
    }
}
