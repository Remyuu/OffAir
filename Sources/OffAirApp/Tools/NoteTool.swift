import AppKit
import OffAir
import OffAirKit
import UniformTypeIdentifiers

/// A scroll bar that draws its knob only.
final class IslandScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { self == IslandScroller.self }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
}

/// The note: text and pictures that are typed, pasted or dropped in.
@MainActor
final class NoteTool: NSObject, OffAirTool, TextReceiving {
    static let manifest = ToolManifest(
        id: "note",
        name: ["en": "Note", "zh-Hans": "笔记", "ja": "メモ"],
        symbol: "note.text",
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 480, height: 360), minimumSize: NSSize(width: 380, height: 220)))

    let textView: OffAirTextView
    private let scroll: NSScrollView
    private let context: ToolContext

    init(context: ToolContext) {
        self.context = context
        (scroll, textView) = OffAirTextView.makeScrollable()
        super.init()

        let onIsland = context.surface.placement == .island
        textView.isRichText = true
        textView.importsGraphics = true
        textView.allowsImageEditing = true
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.font = .systemFont(ofSize: onIsland ? 14 : 15)
        if onIsland {
            // The system text colour, not a fixed white: the adaptive mapping below turns the colours stored
            // in the text around for a dark appearance, so text pasted in black stays readable on the island.
            textView.textColor = .textColor
            textView.insertionPointColor = .white
            textView.drawsBackground = false
            textView.usesAdaptiveColorMappingForDarkAppearance = true
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes[.paragraphStyle] = paragraph
        textView.textContainerInset = onIsland ? NSSize(width: 12, height: 8) : NSSize(width: 14, height: 14)
        textView.placeholder = Strings.notePlaceholder
        scroll.borderType = .noBorder
        if onIsland {
            scroll.drawsBackground = false
            // Only when there is something to scroll, and without a track: a grey strip does not belong on the island.
            scroll.autohidesScrollers = true
            scroll.verticalScroller = IslandScroller()
        }
    }

    func makeView() -> NSView {
        guard context.surface.placement == .island else { return scroll }
        // On the island the text ends a little above the rounded bottom edge.
        let holder = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: holder.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -6),
        ])
        return holder
    }

    var preferredFirstResponder: NSView? { textView }

    // MARK: Filling the note from outside

    func setText(_ text: String, fontSize: CGFloat?) {
        textView.setPlainText(text, fontSize: fontSize)
    }

    func appendText(_ text: String) {
        textView.appendPlainText(text)
    }

    /// Puts a text, RTF or image file into the note.
    @discardableResult
    func insertFile(_ url: URL) -> Bool {
        textView.appendFile(url)
    }

    func setFontSize(_ size: CGFloat) {
        textView.font = .systemFont(ofSize: size)
    }

    var isEditable: Bool {
        get { textView.isEditable }
        set { textView.isEditable = newValue }
    }

    // MARK: Commands

    func menuItems() -> [NSMenuItem] {
        let insert = NSMenuItem(title: Strings.insertFile, action: #selector(chooseFileToInsert), keyEquivalent: "o")
        insert.image = NSImage(systemSymbolName: "paperclip", accessibilityDescription: nil)
        insert.target = self
        let save = NSMenuItem(title: Strings.saveAs, action: #selector(saveToFile), keyEquivalent: "s")
        save.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
        save.target = self
        return [insert, save]
    }

    @objc private func chooseFileToInsert() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.rtfd, .rtf, .plainText, .image]
        context.surface.present(panel) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.insertFile(url)
        }
    }

    @objc private func saveToFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.rtfd]
        panel.nameFieldStringValue = Strings.savedNoteName
        context.surface.present(panel) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do { try self.textView.saveRTFD(to: url) } catch { NSApp.presentError(error) }
        }
    }
}
