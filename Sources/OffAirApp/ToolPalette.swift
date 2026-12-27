import AppKit
import OffAirKit

/// Shares the island panel with the active tool. Choosing a destination never instantiates
/// a tool, and the current tool keeps its first responder until a tile is actually chosen.
final class ToolPalette: NSView {
    private let mode = NSSegmentedControl(labels: [Strings.islandTools, Strings.workspace],
                                          trackingMode: .selectOne, target: nil, action: nil)
    private let store = WorkbenchButton(title: Strings.paletteStore, target: nil, action: nil)
    private let usage = WorkbenchButton(title: Strings.paletteUsage, target: nil, action: nil)
    private let scroll = NSScrollView()
    private let grid = FlippedView()
    private var tiles: [ToolTile] = []
    private let gap: CGFloat = 7
    private let rowHeight: CGFloat = 52
    private let header: CGFloat = 44
    private let columns = 3
    private var rows: Int { (tiles.count + columns - 1) / columns }
    private func height(for count: Int) -> CGFloat { max(0, CGFloat(count) * (rowHeight + gap) - gap) }

    var preferredHeight: CGFloat { header + height(for: min(3, rows)) + 14 }
    var placement: ToolPlacement { mode.selectedSegment == 1 ? .window : .island }
    var onModeChange: ((ToolPlacement) -> Void)?
    var onChoose: ((String, ToolPlacement) -> Void)?
    var onStore: (() -> Void)?

    private final class FlippedView: NSView { override var isFlipped: Bool { true } }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        mode.target = self
        mode.action = #selector(choosePlacement)
        mode.segmentStyle = .rounded
        mode.setAccessibilityLabel(Strings.tool)
        for (button, manifest) in [(store, PluginStoreTool.manifest), (usage, UsageTool.manifest)] {
            button.target = self
            button.action = #selector(openUtility(_:))
            button.identifier = NSUserInterfaceItemIdentifier(manifest.id)
            button.controlSize = .small
            button.configure(manifest.symbol, style: .quiet)
            button.toolTip = manifest.localizedName
            button.setAccessibilityLabel(manifest.localizedName)
        }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.verticalScroller = IslandScroller()
        scroll.documentView = grid
        for view in [mode, usage, store, scroll] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func display(_ tools: [ToolManifest], in placement: ToolPlacement, currentID: String?, canOpenWorkspace: Bool) {
        mode.selectedSegment = placement == .island ? 0 : 1
        mode.setEnabled(canOpenWorkspace, forSegment: 1)
        store.isHidden = onStore == nil
        // Usage and the store always go to the main window.
        usage.isHidden = !canOpenWorkspace || !tools.contains { $0.id == UsageTool.manifest.id }
        let choices = tools.filter { $0.id != UsageTool.manifest.id && (placement == .window || $0.surface == .hidden) }
        tiles.forEach { $0.removeFromSuperview() }
        tiles = choices.map { tool in
            let tile = ToolTile(tool: tool, placement: placement, current: placement == .island && tool.id == currentID)
            tile.target = self
            tile.action = #selector(choose(_:))
            grid.addSubview(tile)
            return tile
        }
        grid.scroll(.zero)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset: CGFloat = 12
        let tabs = mode.fittingSize
        mode.frame = NSRect(x: inset - 2, y: (header - tabs.height) / 2, width: tabs.width, height: tabs.height)
        var right = bounds.width - inset + 3
        for button in [store, usage] where !button.isHidden {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: right - size.width, y: (header - size.height) / 2, width: size.width, height: size.height)
            right = button.frame.minX - 3
        }
        let listHeight = max(0, bounds.height - header - 14)
        scroll.frame = NSRect(x: inset, y: header, width: max(0, bounds.width - 2 * inset), height: listHeight)
        grid.setFrameSize(NSSize(width: scroll.contentSize.width, height: height(for: rows)))
        for (index, tile) in tiles.enumerated() {
            let row = index / columns, column = index % columns
            let count = min(columns, tiles.count - row * columns)
            let step = (grid.bounds.width + gap) / CGFloat(count)
            let left = round(step * CGFloat(column))
            let right = round(step * CGFloat(column + 1)) - gap
            tile.frame = NSRect(x: left, y: CGFloat(row) * (rowHeight + gap), width: max(0, right - left), height: rowHeight)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        WorkbenchStyle.line.setFill()
        NSRect(x: 14, y: bounds.maxY - 4, width: bounds.width - 28, height: 1).fill()
    }

    // A click between buttons must not reach the island's click-to-type handler.
    override func mouseDown(with event: NSEvent) {}

    @objc private func choosePlacement() { onModeChange?(placement) }
    @objc private func openUtility(_ sender: NSButton) {
        if sender === usage { onChoose?(UsageTool.manifest.id, .window) } else { onStore?() }
    }
    @objc private func choose(_ sender: ToolTile) {
        if let id = sender.identifier?.rawValue { onChoose?(id, placement) }
    }
}

/// A single target for the icon and label. The check keeps selection legible without colour.
private final class ToolTile: NSButton {
    private let tint: NSColor
    private let glyph: NSImage?
    private let current: Bool
    private let marker: NSImage?
    private var hovering = false { didSet { needsDisplay = true } }

    init(tool: ToolManifest, placement: ToolPlacement, current: Bool) {
        self.current = current
        let symbol = placement == .window ? "arrow.up.right" : "checkmark"
        marker = current || placement == .window
            ? WorkbenchStyle.glyph(symbol, pointSize: 9, color: current ? WorkbenchStyle.background : .white) : nil
        tint = WorkbenchStyle.toolTint(tool.id)
        glyph = WorkbenchStyle.glyph(tool.symbol, pointSize: 16, color: tint)
            ?? WorkbenchStyle.glyph("square.grid.2x2", pointSize: 16, color: tint)
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier(tool.id)
        title = Strings.paletteName(tool)
        isBordered = false
        toolTip = placement == .island ? Strings.tipShow(tool) : Strings.workspace + " · " + tool.localizedName
        setAccessibilityLabel(toolTip)
        setAccessibilitySelected(current)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13)
        let accent = WorkbenchStyle.accent
        let fill = current ? accent : NSColor.white
        fill.withAlphaComponent((current ? 0.17 : 0.09) + (isHighlighted ? 0.14 : hovering ? 0.07 : 0)).setFill()
        shape.fill()
        (current ? accent.withAlphaComponent(0.65) : WorkbenchStyle.line).setStroke()
        shape.stroke()

        func drawSymbol(_ image: NSImage?, at point: NSPoint) {
            guard let image else { return }
            let origin = NSPoint(x: point.x - image.size.width / 2, y: point.y - image.size.height / 2)
            image.draw(in: NSRect(origin: origin, size: image.size), from: .zero, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: nil)
        }
        let compact = bounds.width < 135
        let badge = NSRect(x: compact ? 8 : 10, y: bounds.midY - 15, width: 30, height: 30)
        tint.withAlphaComponent(0.13).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 9, yRadius: 9).fill()
        drawSymbol(glyph, at: NSPoint(x: badge.midX, y: badge.midY))
        if let marker {
            let center = NSPoint(x: badge.maxX - 2, y: badge.maxY - 2)
            let circle = NSBezierPath(ovalIn: NSRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14))
            (current ? accent : NSColor(white: 0.28, alpha: 1)).setFill()
            circle.fill()
            drawSymbol(marker, at: center)
        }
        let left = badge.maxX + (compact ? 7 : 9)
        let width = max(0, bounds.width - left - 5)
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: compact ? 12 : 12.5, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.94),
        ])
        let size = NSSize(width: width, height: 34)
        let flags: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let height = min(size.height, ceil(text.boundingRect(with: size, options: flags).height))
        text.draw(with: NSRect(x: left, y: floor(bounds.midY - height / 2), width: width, height: height),
                  options: flags, context: nil)
    }
}
