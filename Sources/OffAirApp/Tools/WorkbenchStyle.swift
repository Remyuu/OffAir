import AppKit

/// A single dark reading surface for the island and the full-size workbench.
enum WorkbenchStyle {
    static let background = NSColor(srgbRed: 0.045, green: 0.047, blue: 0.059, alpha: 1)
    static let accent = NSColor(srgbRed: 0.65, green: 0.76, blue: 1, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.65, green: 0.66, blue: 0.71, alpha: 1)
    static let line = NSColor.white.withAlphaComponent(0.085)

    /// Use the same colour for a tool in the island and in the store.
    static func toolTint(_ id: String) -> NSColor {
        switch id {
        case "note": return .systemYellow
        case "web": return .systemCyan
        case "solve": return accent
        case "translate": return .systemPink
        case "interview": return .systemPurple
        default: return .systemTeal
        }
    }

    static func glyph(_ name: String, pointSize: CGFloat, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

final class ReadingCard: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 17, yRadius: 17)
        NSGradient(starting: NSColor(srgbRed: 0.085, green: 0.087, blue: 0.102, alpha: 1),
                   ending: NSColor(srgbRed: 0.115, green: 0.118, blue: 0.143, alpha: 1))?.draw(in: outline, angle: -90)
        NSColor.white.withAlphaComponent(0.056).setStroke()
        outline.stroke()
    }
}

final class WorkbenchButton: NSButton {
    enum Style { case quiet, secondary, primary }
    var style = Style.secondary { didSet { needsDisplay = true } }
    private var symbol = ""
    private var iconOnly = false
    private var hovering = false { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    override var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }

    func configure(_ symbol: String, style: Style = .secondary, iconOnly: Bool = false) {
        self.symbol = symbol
        self.style = style
        self.iconOnly = iconOnly
        if iconOnly { toolTip = title }
        isBordered = false
        focusRingType = .none
        setAccessibilityLabel(title)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private var small: Bool { controlSize == .small }
    private var labelFont: NSFont { .systemFont(ofSize: small ? 11.5 : 12.5, weight: .medium) }
    private var labelWidth: CGFloat { iconOnly ? 0 : ceil((title as NSString).size(withAttributes: [.font: labelFont]).width) }
    private var glyphWidth: CGFloat { symbol.isEmpty ? 0 : small ? 14 : 16 }
    private var gap: CGFloat { iconOnly || symbol.isEmpty ? 0 : 6 }

    override var intrinsicContentSize: NSSize {
        let h: CGFloat = small ? 25 : 31
        return NSSize(width: iconOnly ? h : glyphWidth + gap + labelWidth + (small ? 16 : 22), height: h)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let hot = hovering && isEnabled
        let primary = style == .primary && isEnabled
        let fill = primary ? WorkbenchStyle.accent.withAlphaComponent(isHighlighted ? 0.74 : hot ? 1 : 0.94)
            : NSColor.white.withAlphaComponent(isHighlighted ? 0.20 : hot ? 0.13 : style == .quiet ? 0 : 0.07)
        let ink = primary ? WorkbenchStyle.background : NSColor.white.withAlphaComponent(!isEnabled ? 0.30 : hot ? 1 : 0.86)
        fill.setFill()
        let radius: CGFloat = small ? 8 : 10
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        var x = max(1, (bounds.width - labelWidth - gap - glyphWidth) / 2)
        if !symbol.isEmpty {
            if let icon = WorkbenchStyle.glyph(symbol, pointSize: small ? 12 : 13, color: ink) {
                icon.draw(in: NSRect(x: x + (glyphWidth - icon.size.width) / 2, y: bounds.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            x += glyphWidth + gap
        }
        if !iconOnly {
            let label = NSAttributedString(string: title, attributes: [.font: labelFont, .foregroundColor: ink])
            label.draw(at: NSPoint(x: x, y: (bounds.height - label.size().height) / 2))
        }
    }
}

/// A normal button presents the choices in the current tool's host.
final class TaskMenu: NSButton {
    var heading = Strings.tr("Task", "任务类型", "タスク") { didSet { setAccessibilityLabel(heading) } }
    var onChange: (() -> Void)?
    private(set) var itemArray: [NSMenuItem] = []
    private(set) var indexOfSelectedItem = -1
    var selectedItem: NSMenuItem? { itemArray.indices.contains(indexOfSelectedItem) ? itemArray[indexOfSelectedItem] : nil }
    var titleOfSelectedItem: String? { selectedItem?.title }
    var lastItem: NSMenuItem? { itemArray.last }
    var itemTitles: [String] { itemArray.map(\.title) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
        target = self
        action = #selector(openChoices)
    }
    required init?(coder: NSCoder) { fatalError() }

    func removeAllItems() {
        itemArray.removeAll()
        indexOfSelectedItem = -1
        invalidateIntrinsicContentSize()
    }

    func addItems(withTitles titles: [String]) { titles.forEach { addItem(withTitle: $0) } }
    func addItem(withTitle title: String) {
        itemArray.append(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        if indexOfSelectedItem < 0 { selectItem(at: 0) }
        invalidateIntrinsicContentSize()
    }

    func indexOfItem(withRepresentedObject value: String) -> Int {
        itemArray.firstIndex { $0.representedObject as? String == value } ?? -1
    }

    func selectItem(at index: Int) {
        guard itemArray.indices.contains(index) else { return }
        indexOfSelectedItem = index
        setAccessibilityValue(itemArray[index].title)
        needsDisplay = true
    }

    @objc func openChoices() {
        guard isEnabled else { return }
        let choices = NSMenu(title: heading)
        for (index, option) in itemArray.enumerated() {
            let item = NSMenuItem(title: option.title.components(separatedBy: "  ·  ")[0],
                                  action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option
            item.state = index == indexOfSelectedItem ? .on : .off
            item.isEnabled = option.isEnabled
            item.toolTip = option.toolTip ?? option.title
            choices.addItem(item)
        }
        choiceHost?.present(choices, layout: .options)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard isEnabled, let option = sender.representedObject as? NSMenuItem, option.isEnabled,
              let index = itemArray.firstIndex(of: option) else { return }
        selectItem(at: index)
        onChange?()
    }

    override var intrinsicContentSize: NSSize {
        let w = itemTitles.map { ($0 as NSString).size(withAttributes: [.font: labelFont]).width }.max() ?? 80
        return NSSize(width: ceil(w) + 38, height: controlSize == .small ? 23 : 30)
    }
    private var labelFont: NSFont { .systemFont(ofSize: controlSize == .small ? 11.5 : 13, weight: .medium) }
    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor.white.withAlphaComponent(isEnabled ? 0.86 : 0.4)
        NSColor.white.withAlphaComponent(0.075).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let text = NSAttributedString(string: titleOfSelectedItem ?? "", attributes: [.font: labelFont, .foregroundColor: ink])
        let box = NSRect(x: 11, y: (bounds.height - text.size().height) / 2,
                         width: max(0, bounds.width - 34), height: ceil(text.size().height))
        text.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if let icon = WorkbenchStyle.glyph("chevron.down", pointSize: 9, color: ink) {
            icon.draw(in: NSRect(x: bounds.maxX - 20, y: bounds.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height), from: .zero,
                      operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}
