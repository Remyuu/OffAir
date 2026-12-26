import AppKit

/// A text view that does not echo its content into other windows.
///
/// A stock `NSTextView` shows the selected text in places outside its own window: the context menu
/// ("Look Up “…”", "Search With…"), the Look Up popover, completion lists, correction bubbles and
/// Writing Tools. Those are separate windows, some drawn by other processes, so hiding your window
/// does not hide them. `OffAirTextView` switches these features off and offers a context menu with
/// plain editing commands only.
open class OffAirTextView: NSTextView {
    /// Shown in grey while the text view is empty.
    public var placeholder: String? { didSet { needsDisplay = true } }

    /// Creates a scroll view with an `OffAirTextView` as its document, ready to put into a window.
    public static func makeScrollable() -> (scrollView: NSScrollView, textView: OffAirTextView) {
        let scroll = OffAirTextView.scrollableTextView()
        guard let tv = scroll.documentView as? OffAirTextView else {
            fatalError("scrollableTextView() did not create an OffAirTextView")
        }
        tv.applyPrivacyDefaults()
        return (scroll, tv)
    }

    /// Switches off every text feature that shows content outside the text view. Call it again if
    /// you change these settings elsewhere.
    public func applyPrivacyDefaults() {
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        if #available(macOS 15.0, *) { writingToolsBehavior = .none }
        removeForceClickLookUp(from: self)
    }

    /// Editing commands the context menu may contain. Everything else is dropped.
    private static let allowedActions: [Selector] = [
        #selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:)), #selector(NSText.selectAll(_:)),
    ]

    open override func menu(for event: NSEvent) -> NSMenu? {
        // Take the system's localised titles where they exist, never the items that quote the selection.
        let stock = super.menu(for: event)
        let fallback = ["Cut", "Copy", "Paste", "Select All"]
        let menu = NSMenu()
        for (i, action) in OffAirTextView.allowedActions.enumerated() {
            if i == 3 { menu.addItem(.separator()) }
            let title = stock?.items.first { $0.action == action }?.title ?? fallback[i]
            menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        }
        menu.allowsContextMenuPlugIns = false   // no "Services" appended by the system
        return menu
    }

    open override func quickLook(with event: NSEvent) {}

    open override func complete(_ sender: Any?) {}

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeForceClickLookUp(from: self)
    }

    open override func didChangeText() {
        super.didChangeText()
        if placeholder != nil { needsDisplay = true }
    }

    open override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let placeholder, string.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.placeholderTextColor,
        ]
        let origin = textContainerOrigin
        let padding = textContainer?.lineFragmentPadding ?? 0
        let rect = NSRect(x: origin.x + padding, y: origin.y,
                          width: bounds.width - 2 * (origin.x + padding), height: bounds.height - origin.y)
        (placeholder as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attrs)
    }
}

/// Force click opens the system Look Up popover, which another process draws outside your window.
@MainActor
func removeForceClickLookUp(from view: NSView) {
    guard let cls = NSClassFromString("NSImmediateActionGestureRecognizer") else { return }
    for g in view.gestureRecognizers where g.isKind(of: cls) { view.removeGestureRecognizer(g) }
}
