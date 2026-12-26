import AppKit
import OffAir
import OffAirKit
import UniformTypeIdentifiers

/// What the island and the ordinary windows have in common: a place, hidden from screen sharing, that holds tools.
/// Menu commands and `offair show` talk to this, so they work the same for both.
@MainActor
protocol ContentSurface: AnyObject {
    var pane: OffAirWindow { get }
    /// The tool in front.
    var currentTool: OffAirTool? { get }
    var isPinned: Bool { get }
    /// Whether the place can be hidden from screen sharing. A window of a tool that is declared visible cannot.
    var canHide: Bool { get }
    var onStatusChange: ((OffAirStatus) -> Void)? { get set }

    /// The tool of this place that takes text. The island has several tools: `bringToFront` switches to the one that is meant.
    func textReceiver(bringToFront: Bool) -> TextReceiving?
    /// The tool of this place that opens addresses.
    func urlReceiver(bringToFront: Bool) -> URLReceiving?
    /// Shows an open or save panel that belongs to this place, hidden from screen sharing.
    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void)
    func setProtected(_ on: Bool)
    func setPinned(_ on: Bool)
}

extension ContentSurface {
    /// Replaces the text of the note.
    func setText(_ text: String, fontSize: CGFloat? = nil) {
        textReceiver(bringToFront: true)?.setText(text, fontSize: fontSize)
    }

    /// Adds text at the end of the note, without bringing the note to the front.
    func appendText(_ text: String) {
        (textReceiver(bringToFront: false) ?? textReceiver(bringToFront: true))?.appendText(text)
    }

    /// Puts a text, RTF or image file into the note.
    @discardableResult
    func insertFile(_ url: URL) -> Bool {
        textReceiver(bringToFront: true)?.insertFile(url) ?? false
    }

    func load(_ url: URL) {
        urlReceiver(bringToFront: true)?.load(url)
    }
}

/// A tool's view of the island or window it is shown in.
///
/// The island and the windows own their tools. This object stands between them so that a tool,
/// which keeps its context, does not keep its owner alive.
@MainActor
final class HostSurface: ToolSurface {
    let placement: ToolPlacement
    weak var host: ContentSurface?

    init(placement: ToolPlacement) {
        self.placement = placement
    }

    var status: OffAirStatus { host?.pane.status ?? OffAirStatus(isRequested: false) }

    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard let host else {
            completion(.cancel)
            return
        }
        host.present(panel, completion: completion)
    }
}

extension OffAirTextView {
    /// Replaces the text.
    func setPlainText(_ text: String, fontSize: CGFloat? = nil) {
        if let fontSize { font = .systemFont(ofSize: fontSize) }
        string = text
        needsDisplay = true
    }

    /// Adds text at the end, and keeps the end in view if it was in view.
    func appendPlainText(_ text: String) {
        guard let storage = textStorage else { return }
        let atEnd = visibleRect.maxY >= bounds.maxY - 4
        storage.append(NSAttributedString(string: text, attributes: typingAttributes))
        needsDisplay = true
        if atEnd { scrollToEndOfDocument(nil) }
    }

    /// Adds a text, RTF or image file at the end.
    @discardableResult
    func appendFile(_ url: URL) -> Bool {
        guard let storage = textStorage else { return false }
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image), let image = NSImage(contentsOf: url) {
            let attachment = NSTextAttachment()
            attachment.image = image
            storage.append(NSAttributedString(attachment: attachment))
        } else if let rich = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            if url.pathExtension.lowercased() == "txt" || rich.length == 0 || rich.attribute(.font, at: 0, effectiveRange: nil) == nil {
                storage.append(NSAttributedString(string: rich.string, attributes: typingAttributes))
            } else {
                storage.append(rich)
            }
        } else {
            return false
        }
        needsDisplay = true
        return true
    }

    /// Writes the note, pictures included, as an RTFD package.
    func saveRTFD(to url: URL) throws {
        guard let storage = textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        let wrapper = try storage.fileWrapper(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
    }
}

/// A small borderless button that shows one symbol. Used in the island and in the window toolbar.
final class SymbolButton: NSControl {
    var symbolName: String { didSet { needsDisplay = true } }

    private var hovering = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    init(symbol: String, tip: String) {
        symbolName = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
        toolTip = tip
        setAccessibilityRole(.button)
        setAccessibilityLabel(tip)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: 28, height: 24) }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let ink: CGFloat = dark ? 1 : 0
        if hovering || pressed {
            NSColor(white: ink, alpha: pressed ? 0.22 : 0.12).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        let color = NSColor(white: ink, alpha: isEnabled ? (dark ? 0.86 : 0.72) : 0.3)
        let configuration = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let size = image.size
        image.draw(in: NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { sendAction(action, to: target) }
    }

    override func accessibilityPerformPress() -> Bool {
        sendAction(action, to: target)
        return true
    }
}
