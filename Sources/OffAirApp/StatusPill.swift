import AppKit
import OffAir

extension OffAirStatus.Level {
    var tint: NSColor {
        switch self {
        case .hidden: return .systemGreen
        case .visible: return .systemOrange
        case .failing: return .systemRed
        }
    }

    var symbolName: String {
        switch self {
        case .hidden: return "eye.slash.fill"
        case .visible: return "eye.fill"
        case .failing: return "exclamationmark.triangle.fill"
        }
    }

    var shortLabel: String {
        switch self {
        case .hidden: return Strings.pillHidden
        case .visible: return Strings.pillVisible
        case .failing: return Strings.pillFailing
        }
    }

    /// One word, for the narrow space beside the camera housing.
    var chipLabel: String {
        switch self {
        case .hidden: return Strings.chipHidden
        case .visible: return Strings.chipVisible
        case .failing: return Strings.chipFailing
        }
    }
}

/// The capsule in the toolbar that says, at a glance, whether the window is hidden. Click it for details.
///
/// Everything is drawn by hand with fixed colours. A toolbar restyles ordinary labels and template
/// images when its window is not the active one, and this window is usually not the active one
/// while you present. The status has to stay readable then.
final class StatusPill: NSControl {
    var level: OffAirStatus.Level = .hidden { didSet { refresh() } }

    /// Use the one-word label. The island sets this.
    var isCompact = false { didSet { refresh() } }

    private var label: String { isCompact ? level.chipLabel : level.shortLabel }

    private var hovering = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let height: CGFloat = 24
    private static let iconWidth: CGFloat = 17
    private static let leading: CGFloat = 9, gap: CGFloat = 5, trailing: CGFloat = 11

    override init(frame: NSRect) {
        super.init(frame: frame)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        toolTip = Strings.tipStatus
        setAccessibilityRole(.button)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func refresh() {
        setAccessibilityLabel(level.shortLabel)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private var textSize: NSSize {
        (label as NSString).size(withAttributes: [.font: StatusPill.font])
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(StatusPill.leading + StatusPill.iconWidth + StatusPill.gap + textSize.width + StatusPill.trailing),
               height: StatusPill.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tint = level.tint
        let capsule = NSRect(x: 0, y: (bounds.height - StatusPill.height) / 2, width: bounds.width, height: StatusPill.height)
        let base: CGFloat = dark ? 0.30 : 0.20
        tint.withAlphaComponent(base + (pressed ? 0.16 : (hovering ? 0.08 : 0))).setFill()
        NSBezierPath(roundedRect: capsule, xRadius: capsule.height / 2, yRadius: capsule.height / 2).fill()

        let iconColor = dark ? tint : (tint.blended(withFraction: 0.25, of: .black) ?? tint)
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [iconColor]))
        if let icon = NSImage(systemSymbolName: level.symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
            let size = icon.size
            icon.draw(in: NSRect(x: StatusPill.leading + (StatusPill.iconWidth - size.width) / 2, y: capsule.midY - size.height / 2,
                                 width: size.width, height: size.height))
        }

        let color = dark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0, alpha: 0.82)
        let text = label as NSString
        let size = textSize
        text.draw(at: NSPoint(x: StatusPill.leading + StatusPill.iconWidth + StatusPill.gap, y: capsule.midY - size.height / 2),
                  withAttributes: [.font: StatusPill.font, .foregroundColor: color])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        if inside { sendAction(action, to: target) }
    }

    override func accessibilityPerformPress() -> Bool {
        sendAction(action, to: target)
        return true
    }
}

/// What the status pill opens: the state in words, what the protection covers and what it does not, and the switch.
final class StatusDetailsController: NSViewController {
    var onToggle: ((Bool) -> Void)?
    var onLearnMore: (() -> Void)?
    /// In a popover, the details have a window of their own. In the island they share its panel.
    var isPopover = false

    private let status: OffAirStatus
    private let toggle = NSSwitch()

    init(status: OffAirStatus) {
        self.status = status
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewWillAppear() {
        super.viewWillAppear()
        if isPopover { view.window?.sharingType = .none }
    }

    override func loadView() {
        let level = status.level
        let width: CGFloat = 300

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: level.symbolName, accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        icon.contentTintColor = level.tint
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let title = NSTextField(wrappingLabelWithString: {
            switch level {
            case .hidden: return Strings.titleHidden
            case .visible: return Strings.titleVisible
            case .failing: return Strings.titleFailing
            }
        }())
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let header = NSStackView(views: [icon, title])
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = 8

        func paragraph(_ text: String, color: NSColor = .secondaryLabelColor) -> NSTextField {
            let f = NSTextField(wrappingLabelWithString: text)
            f.font = .systemFont(ofSize: 12)
            f.textColor = color
            f.preferredMaxLayoutWidth = width
            return f
        }

        var rows: [NSView] = [header]
        if level == .failing {
            for problem in status.problems {
                switch problem {
                case .notApplied: rows.append(paragraph(Strings.problemNotApplied, color: .labelColor))
                case .auxiliaryWindowsExposed(let n): rows.append(paragraph(Strings.problemAuxiliary(n), color: .labelColor))
                }
            }
        } else if level == .hidden {
            rows.append(paragraph(Strings.bodyScope))
        }
        rows.append(paragraph(Strings.bodyLimits))

        let separator = NSBox()
        separator.boxType = .separator
        rows.append(separator)

        let switchLabel = NSTextField(labelWithString: Strings.switchLabel)
        switchLabel.font = .systemFont(ofSize: 13)
        toggle.state = status.isRequested ? .on : .off
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggled)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let switchRow = NSStackView(views: [switchLabel, spacer, toggle])
        switchRow.orientation = .horizontal
        rows.append(switchRow)

        if level == .hidden {
            let check = NSImageView()
            check.image = NSImage(systemSymbolName: "checkmark.seal.fill", accessibilityDescription: nil)
            check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
            check.contentTintColor = .tertiaryLabelColor
            let text = NSTextField(labelWithString: Strings.verified)
            text.font = .systemFont(ofSize: 11)
            text.textColor = .tertiaryLabelColor
            let row = NSStackView(views: [check, text])
            row.orientation = .horizontal
            row.spacing = 4
            rows.append(row)
        }

        let link = NSButton(title: Strings.learnMore, target: self, action: #selector(learnMore))
        link.isBordered = false
        link.contentTintColor = .linkColor
        link.font = .systemFont(ofSize: 11)
        rows.append(link)

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for row in [header, separator, switchRow] as [NSView] {
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        view = stack
    }

    @objc private func toggled() { onToggle?(toggle.state == .on) }
    @objc private func learnMore() { onLearnMore?() }
}
