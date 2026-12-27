import AppKit
import OffAir

/// Check types on hover. Files are opened only after the drop.
@MainActor
final class SolveDropView: NSView {
    var onDrop: ((NSPasteboard) -> Bool)?
    var acceptsDrop = true
    private var highlighted = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .png, .tiff, .pdf, .string])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        guard highlighted else { return }
        WorkbenchStyle.accent.setStroke()
        path.lineWidth = highlighted ? 2 : 1
        path.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = acceptsDrop
        return acceptsDrop ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        return acceptsDrop && onDrop?(sender.draggingPasteboard) == true
    }
}

/// Limit Delete to the focused list so the instructions field keeps normal editing behavior.
final class SolveTable: NSTableView {
    var deleteSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 51 || event.keyCode == 117),
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            if !event.isARepeat { deleteSelection?() }
            return
        }
        super.keyDown(with: event)
    }
}

/// The queue keeps the number and state visible even if a question is very long.
private final class SolveCell: NSTableCellView {
    let number = NSTextField(labelWithString: "")
    let title = NSTextField(labelWithString: "")
    let status = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        number.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        number.textColor = WorkbenchStyle.secondary
        number.alignment = .right
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.font = .systemFont(ofSize: 11)
        status.maximumNumberOfLines = 1
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for label in [number, title, status] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: leadingAnchor),
            number.widthAnchor.constraint(equalToConstant: 28),
            number.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            title.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: 7),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            status.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            status.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            status.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func display(_ item: SolveItem, at row: Int) {
        number.stringValue = String(row + 1)
        var heading = String(item.input.title.prefix(160).prefix { !$0.isNewline })
        if case .text = item.input {
            heading = heading.replacingOccurrences(of: "^\(row + 1)[.．、](?!\\d)\\s*", with: "", options: .regularExpression)
        }
        title.stringValue = heading
        status.stringValue = item.state.label
        switch item.state {
        case .complete:
            let preview = item.answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)
            status.stringValue = "✓ " + String(preview).replacingOccurrences(of: "\n", with: " ")
            status.textColor = WorkbenchStyle.accent
        case .answering: status.textColor = .controlAccentColor
        case .failed, .refused, .truncated: status.textColor = .systemOrange
        default: status.textColor = .secondaryLabelColor
        }
    }
}

extension SolveTool: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { batch.items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("question")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? SolveCell ?? SolveCell()
        cell.identifier = id
        cell.display(batch.items[row], at: row)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0, table.selectedRow != selectedIndex { select(table.selectedRow, user: true) }
        else { updateControls() }
    }

    func makeView() -> NSView {
        let root = NSView()
        root.appearance = NSAppearance(named: .darkAqua)
        let card = ReadingCard()
        root.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        loading.style = .spinning
        loading.controlSize = .small
        loading.isDisplayedWhenStopped = false
        resultTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        resultTitle.textColor = WorkbenchStyle.accent
        transcript.drawsBackground = false
        transcript.textColor = .white
        scroll.drawsBackground = false
        scroll.verticalScroller = IslandScroller()
        transcript.textContainerInset = NSSize(width: 0, height: 0)
        questionText.textColor = NSColor(white: 1, alpha: 0.85)
        questionText.font = .systemFont(ofSize: 14)
        questionText.textContainerInset = .zero
        noteField.bezelStyle = .roundedBezel
        noteField.focusRingType = .none
        for label in [answerLabel, destinationLabel, sourceLabel, feedback, summary, blankLabel] {
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = WorkbenchStyle.secondary
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        modeControl.isBordered = false
        modeControl.focusRingType = .none
        copyButton.configure("doc.on.doc", style: .quiet, iconOnly: true)
        clearButton.configure("", style: .quiet)
        if isCompact { removeButton.title = Strings.taskDelete }
        removeButton.configure("trash", style: .quiet, iconOnly: true)
        removeButton.toolTip = isCompact ? Strings.taskDelete : Strings.batchRemove + "  ⌫"
        redoButton.configure("arrow.clockwise", style: .quiet, iconOnly: true)
        optionButton.configure("slider.horizontal.3", style: .quiet, iconOnly: true)
        pageButton.configure("photo.stack")
        regionButton.configure("viewfinder", style: isCompact ? .quiet : .secondary, iconOnly: isCompact)
        regionButton.toolTip = Strings.taskRegion + "  ⇧⌘1"
        displayButton.configure("display", style: isCompact ? .quiet : .primary, iconOnly: isCompact)
        displayButton.toolTip = Strings.taskDisplayHint
        pasteButton.configure("doc.on.clipboard", style: isCompact ? .quiet : .secondary, iconOnly: isCompact)
        chooseButton.configure("folder")
        cameraButton.configure("camera", style: .secondary, iconOnly: true)
        takePhotoButton.configure("camera.fill", style: .primary)
        copyAllButton.configure("doc.on.doc", style: .quiet)
        exportButton.configure("square.and.arrow.up", style: .quiet)
        groupButton.configure("square.stack")
        hintButton.configure("viewfinder")
        screenHint.configure("display", style: .primary)
        queueButton.controlSize = .small
        queueButton.configure("chevron.down", style: .secondary)
        if isCompact { buildCompact(in: root, card: card) } else { buildWindow(in: root, card: card) }
        updateControls()
        return root
    }

    private func place(_ views: [NSView], in parent: NSView) {
        for view in views {
            parent.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
    }

    private func horizontal(_ views: [NSView], in parent: NSView, padding: CGFloat) {
        for view in views {
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: padding).isActive = true
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -padding).isActive = true
        }
    }

    private func rule() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = WorkbenchStyle.line.cgColor
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private func buildWindow(in root: NSView, card: NSView) {
        root.wantsLayer = true
        root.layer?.backgroundColor = WorkbenchStyle.background.cgColor
        let mark = NSImageView()
        mark.image = WorkbenchStyle.glyph("square.stack.3d.up.fill", pointSize: 23, color: WorkbenchStyle.accent)
        let title = NSTextField(labelWithString: Self.manifest.localizedName)
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.textColor = .white
        destinationLabel.font = .systemFont(ofSize: 11.5)
        let identity = NSStackView(views: [title, destinationLabel, modelControl])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = 2
        identity.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = row([mark, identity, settingsButton, spacer(), shortcutButton, regionButton, displayButton,
                          chooseButton, pasteButton, cameraButton, takePhotoButton])
        header.spacing = 6
        let queue = NSTextField(labelWithString: Strings.batchQueue)
        queue.font = .systemFont(ofSize: 13, weight: .semibold)
        queue.textColor = WorkbenchStyle.secondary
        let queueHeader = row([queue, spacer(), removeButton, clearButton])
        queueHeader.spacing = 2
        let list = NSScrollView()
        list.hasVerticalScroller = true
        list.autohidesScrollers = true
        list.drawsBackground = false
        table.headerView = nil
        table.style = .inset
        table.allowsMultipleSelection = true
        table.rowHeight = 51
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 3)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("questions"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(Strings.batchQueue)
        list.documentView = table
        let output = row([copyAllButton, exportButton, spacer()])
        output.spacing = 2
        for button in [copyAllButton, exportButton] { button.controlSize = .small }
        let options = row([modeControl, noteField, autoButton, solveButton])
        options.spacing = 12
        autoButton.controlSize = .small
        place([header, queueHeader, list, blankLabel, summary, progress, output, options, feedback], in: root)
        horizontal([header, options], in: root, padding: 20)
        for view in [queueHeader, summary, progress] {
            view.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20).isActive = true
            view.trailingAnchor.constraint(equalTo: card.leadingAnchor, constant: -20).isActive = true
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            header.heightAnchor.constraint(equalToConstant: 40),
            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 246),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            card.bottomAnchor.constraint(equalTo: feedback.topAnchor, constant: -4),
            feedback.heightAnchor.constraint(equalToConstant: 15),
            feedback.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 4),
            feedback.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            feedback.bottomAnchor.constraint(equalTo: options.topAnchor, constant: -4),
            options.heightAnchor.constraint(equalToConstant: 32),
            options.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            queueHeader.topAnchor.constraint(equalTo: card.topAnchor, constant: 3),
            queueHeader.heightAnchor.constraint(equalToConstant: 26),
            list.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 7),
            list.trailingAnchor.constraint(equalTo: card.leadingAnchor, constant: -6),
            list.topAnchor.constraint(equalTo: queueHeader.bottomAnchor, constant: 4),
            list.bottomAnchor.constraint(equalTo: summary.topAnchor, constant: -8),
            blankLabel.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            blankLabel.centerYAnchor.constraint(equalTo: list.centerYAnchor),
            summary.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -7),
            progress.heightAnchor.constraint(equalToConstant: 4),
            progress.bottomAnchor.constraint(equalTo: output.topAnchor, constant: -9),
            output.heightAnchor.constraint(equalToConstant: 26),
            output.leadingAnchor.constraint(equalTo: list.leadingAnchor, constant: 5),
            output.trailingAnchor.constraint(equalTo: list.trailingAnchor),
            output.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            solveButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 98),
        ])

        let detail = row([resultTitle, loading, spacer(), answerLabel, redoButton, copyButton])
        answerLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let line = rule()
        let source = row([sourceLabel, spacer(), groupButton, pageButton])
        sourceLabel.font = .systemFont(ofSize: 12, weight: .medium)
        place([detail, scroll, line, source, dropView], in: card)
        horizontal([detail, line, source], in: card, padding: 21)
        horizontal([scroll, dropView], in: card, padding: 16)
        let icon = NSImageView()
        icon.image = WorkbenchStyle.glyph("photo.on.rectangle.angled", pointSize: 26, color: WorkbenchStyle.accent)
        let empty = NSStackView(views: [icon, placeholderLabel])
        empty.orientation = .vertical
        empty.alignment = .centerX
        empty.spacing = 10
        placeholderView = empty
        place([imageView, questionScroll, empty], in: dropView)
        horizontal([imageView, questionScroll], in: dropView, padding: 5)
        horizontal([empty], in: dropView, padding: 12)
        for view in [imageView, questionScroll] as [NSView] {
            view.topAnchor.constraint(equalTo: dropView.topAnchor, constant: 4).isActive = true
            view.bottomAnchor.constraint(equalTo: dropView.bottomAnchor, constant: -6).isActive = true
        }
        NSLayoutConstraint.activate([
            detail.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            detail.heightAnchor.constraint(equalToConstant: 27),
            scroll.topAnchor.constraint(equalTo: detail.bottomAnchor, constant: 5),
            scroll.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -12),
            line.bottomAnchor.constraint(equalTo: source.topAnchor, constant: -9),
            source.heightAnchor.constraint(equalToConstant: 25),
            source.bottomAnchor.constraint(equalTo: dropView.topAnchor, constant: -5),
            dropView.heightAnchor.constraint(equalTo: card.heightAnchor, multiplier: 0.37),
            dropView.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -11),
            empty.centerYAnchor.constraint(equalTo: dropView.centerYAnchor),
        ])
    }

    private func buildCompact(in root: NSView, card: NSView) {
        for button in [pasteButton, regionButton, displayButton, solveButton, autoButton, modeControl, optionButton] as [NSControl] {
            button.controlSize = .small
        }
        noteField.controlSize = .small
        noteField.font = .systemFont(ofSize: 12)
        let header = row([resultTitle, modelControl, loading, spacer(), modeControl, copyButton, removeButton, shortcutButton, optionButton])
        header.spacing = 4
        let line = rule()
        let bottom = row([thumb, sourceLabel, spacer(), previousButton, queueButton, nextButton, regionButton, displayButton, pasteButton, solveButton])
        bottom.spacing = 4
        sourceLabel.font = .systemFont(ofSize: 11)
        answerLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        answerLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        answerLabel.setContentHuggingPriority(.required, for: .horizontal)
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 4
        thumb.layer?.masksToBounds = true
        let options = row([noteField, autoButton, settingsButton, clearButton])
        optionsRow = options
        options.isHidden = modeControl.indexOfSelectedItem != WorkbenchActions.all.count - 1
        optionsHeight = options.heightAnchor.constraint(equalToConstant: options.isHidden ? 0 : 30)
        optionsHeight?.isActive = true
        feedback.font = .systemFont(ofSize: 11)
        let hints = row([hintButton, screenHint])
        let status = row([feedback, spacer(), answerLabel])
        place([header, line, bottom, scroll, imageView, hints, status], in: card)
        place([options], in: root)
        horizontal([card], in: root, padding: 8)
        horizontal([options], in: root, padding: 17)
        horizontal([header, line, bottom, status], in: card, padding: 13)
        horizontal([scroll, imageView], in: card, padding: 9)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: root.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: options.topAnchor, constant: -4),
            options.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -5),
            header.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
            header.heightAnchor.constraint(equalToConstant: 25),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 2),
            scroll.bottomAnchor.constraint(equalTo: status.topAnchor),
            hints.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            hints.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            imageView.topAnchor.constraint(equalTo: scroll.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            status.heightAnchor.constraint(equalToConstant: 14),
            status.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -2),
            line.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -5),
            bottom.heightAnchor.constraint(equalToConstant: 26),
            bottom.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            thumb.widthAnchor.constraint(equalToConstant: 36),
            thumb.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        return stack
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }
}

/// Show completed items and rows needing review separately. Draw directly so rapid successive
/// responses do not leave a partially animated progress bar behind.
final class BatchProgress: NSView {
    var maxValue = 1.0
    var doubleValue = 0.0 { didSet { needsDisplay = true } }
    var review = 0
    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: 2.5, yRadius: 2.5)
        NSColor.quaternaryLabelColor.setFill()
        track.fill()
        track.addClip()
        let unit = bounds.width / CGFloat(maxValue)
        let end = CGFloat(doubleValue) * unit
        let split = end - CGFloat(review) * unit
        WorkbenchStyle.accent.setFill()
        NSRect(x: 0, y: 0, width: split, height: bounds.height).fill()
        NSColor.systemOrange.setFill()
        NSRect(x: split, y: 0, width: end - split, height: bounds.height).fill()
    }
}
