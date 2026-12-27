import AppKit
import OffAir
import OffAirKit
import UniformTypeIdentifiers

/// The window holds a queue of independent questions. Only one request is in flight at a time.
@MainActor
final class SolveTool: NSObject, OffAirTool {
    private enum Style { case answer, notice }

    static let manifest = ToolManifest(
        id: "solve",
        name: ["en": "AI Workbench", "zh-Hans": "AI 工作台", "ja": "AI ワークスペース"],
        symbol: "square.stack.3d.up",
        surface: .hidden,
        needs: [.camera, .screenCapture, .aiAnswer, .network],
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 890, height: 680), minimumSize: NSSize(width: 740, height: 520)))

    let optionButton = WorkbenchButton(title: Strings.taskOptions, target: nil, action: nil)
    let resultTitle = NSTextField(labelWithString: "")
    let sourceLabel = NSTextField(labelWithString: "")
    let thumb = NSImageView()
    let loading = NSProgressIndicator()
    var optionsRow: NSStackView?
    var optionsHeight: NSLayoutConstraint?
    let screenHint = WorkbenchButton(title: Strings.taskFullAnswer + "   ⇧⌘2", target: nil, action: nil)
    let queueButton = WorkbenchButton(title: "", target: nil, action: nil)
    let hintButton = WorkbenchButton(title: "", target: nil, action: nil)
    let displayButton = WorkbenchButton(title: Strings.taskFullAnswer, target: nil, action: nil)
    let shortcutButton = SymbolButton(symbol: "keyboard", tip: Strings.taskShortcut)
    let regionButton = WorkbenchButton(title: Strings.taskRegion, target: nil, action: nil)
    let groupButton = WorkbenchButton(title: Strings.taskAttach, target: nil, action: nil)
    let pageButton = WorkbenchButton(title: "", target: nil, action: nil)
    let previousButton = SymbolButton(symbol: "chevron.left", tip: Strings.taskPrevious)
    let nextButton = SymbolButton(symbol: "chevron.right", tip: Strings.taskNext)
    var isCompact: Bool { context.surface.placement == .island }
    private var pageIndex = 0
    private var captureMode: CaptureMode?
    private var isSelecting: Bool { captureMode != nil }
    private var regionToken = 0
    private var holdUntil = Date.distantPast
    var keepsIslandOpen: Bool { isSelecting || isImporting || isAnswering || Date() < holdUntil }
    private var plugin: AIAction?
    private var action: AIAction { plugin ?? WorkbenchActions.all[max(0, modeControl.indexOfSelectedItem)] }

    func configure(plugin: TaskPlugin) {
        self.plugin = plugin.action
        modeControl.removeAllItems()
        modeControl.addItem(withTitle: plugin.title)
        modeControl.isEnabled = false
        modeControl.widthAnchor.constraint(lessThanOrEqualToConstant: 160).isActive = true
        noteField.placeholderString = Strings.solveNotePlaceholder
        updatePlaceholder()
        updateControls()
    }
    private var isQuestion: Bool { action.id == "answer" || action.id == "explain" }
    private var lastDestination: (service: String, model: String)?

    let dropView = SolveDropView()
    let table = SolveTable()
    let summary = NSTextField(labelWithString: "")
    let progress = BatchProgress()
    let blankLabel = NSTextField(labelWithString: Strings.batchBlank)
    let answerLabel = NSTextField(labelWithString: Strings.batchAnswer)
    let destinationLabel = NSTextField(labelWithString: "")
    let settingsButton = SymbolButton(symbol: "gearshape", tip: Strings.aiSettings)
    let feedback = NSTextField(labelWithString: "")
    let autoButton = NSButton(checkboxWithTitle: Strings.batchAuto, target: nil, action: nil)
    let removeButton = WorkbenchButton(title: Strings.batchRemove, target: nil, action: nil)
    let redoButton = WorkbenchButton(title: Strings.batchRedo, target: nil, action: nil)
    let copyButton = WorkbenchButton(title: Strings.batchCopy, target: nil, action: nil)
    let copyAllButton = WorkbenchButton(title: Strings.batchCopyAll, target: nil, action: nil)
    let exportButton = WorkbenchButton(title: Strings.batchExport, target: nil, action: nil)
    let questionScroll: NSScrollView
    let questionText: OffAirTextView
    weak var placeholderView: NSView?
    let imageView = NSImageView()
    let placeholderLabel = NSTextField(wrappingLabelWithString: Strings.solveImagePlaceholder)
    let chooseButton = WorkbenchButton(title: Strings.solveChooseImage, target: nil, action: nil)
    let pasteButton = WorkbenchButton(title: Strings.solvePaste, target: nil, action: nil)
    let cameraButton = WorkbenchButton(title: Strings.solveCamera, target: nil, action: nil)
    let takePhotoButton = WorkbenchButton(title: Strings.solveTakePhoto, target: nil, action: nil)
    let modeControl = TaskMenu()
    let modelControl = TaskMenu()
    private var selectedModel: String? {
        guard context.ai.supportsModelSelection else { return nil }
        return modelControl.selectedItem?.representedObject as? String
    }
    let noteField = NSTextField()
    let clearButton = WorkbenchButton(title: Strings.solveClear, target: nil, action: nil)
    let solveButton = WorkbenchButton(title: Strings.solveAction, target: nil, action: nil)

    let transcript: OffAirTextView
    let scroll: NSScrollView
    private let context: ToolContext
    private let camera: CameraSource
    private(set) var batch = SolveBatch()
    private(set) var selectedIndex: Int?
    // Store an approved job by identity. Queue edits can change every row number while a stream is running.
    private struct Job {
        let id: UUID
        let action: AIAction
        let model: String?
        let note: String
        let destination: (service: String, model: String)?
    }
    private var jobs: [Job] = []
    private var activeID: UUID?
    private var activeIndex: Int? { activeID.flatMap { id in batch.items.firstIndex { $0.id == id } } }
    private var followActive = true
    private var importing: Task<Void, Never>?
    private var destinationTask: Task<Void, Never>?
    var isImporting: Bool { importing != nil }
    private var selected: SolveItem? { selectedIndex.map { batch.items[$0] } }
    var image: QuestionImage? {
        guard let pictures = selected?.input.images, pictures.indices.contains(pageIndex) else { return nil }
        return pictures[pageIndex]
    }
    private var isCameraOn = false
    private var isStartingCamera = false
    private var isCapturingPhoto = false
    /// Counts camera work, so that a late start, photo or error is dropped after the camera was stopped.
    private var cameraToken = 0
    private var answering: Task<Void, Never>?

    /// Whether an answer is on its way.
    var isAnswering: Bool { answering != nil }

    convenience init(context: ToolContext) {
        self.init(context: context, camera: nil)
    }

    init(context: ToolContext, camera: CameraSource? = nil) {
        self.context = context
        self.camera = camera ?? AVCameraSource()
        (scroll, transcript) = OffAirTextView.makeScrollable()
        (questionScroll, questionText) = OffAirTextView.makeScrollable()
        super.init()
        questionText.isEditable = false
        questionText.isSelectable = true
        questionText.font = .systemFont(ofSize: 15, weight: .medium)
        questionText.textContainerInset = NSSize(width: 6, height: 4)
        questionText.drawsBackground = false
        questionScroll.drawsBackground = false
        questionScroll.borderType = .noBorder
        questionScroll.isHidden = true
        questionScroll.autohidesScrollers = true
        questionText.unregisterDraggedTypes()
        imageView.unregisterDraggedTypes()

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.isEditable = false
        imageView.isHidden = true
        // A picture is fitted into the drop area; it does not make the window wider.
        imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        placeholderLabel.alignment = .center
        placeholderLabel.textColor = .secondaryLabelColor
        placeholderLabel.font = .systemFont(ofSize: 13)
        placeholderLabel.maximumNumberOfLines = 3
        placeholderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for button in [chooseButton, pasteButton, cameraButton, takePhotoButton, clearButton, solveButton,
                       removeButton, redoButton, copyButton, copyAllButton, exportButton, regionButton, displayButton, groupButton, pageButton] {
            button.bezelStyle = .rounded
        }
        for button in [removeButton, clearButton, redoButton, copyButton, pageButton, groupButton] { button.controlSize = .small }
        for (button, action) in [(removeButton, #selector(removeSelected)), (redoButton, #selector(redo)),
                                 (regionButton, #selector(captureRegion)), (displayButton, #selector(captureDisplay)),
                                 (groupButton, #selector(groupPictures)),
                                 (pageButton, #selector(flipPage)), (copyButton, #selector(copyAnswer)), (copyAllButton, #selector(copyAll)),
                                 (exportButton, #selector(exportCSV)), (autoButton, #selector(toggleAuto))] {
            button.target = self
            button.action = action
        }
        shortcutButton.target = NSApp?.delegate as? AppDelegate
        shortcutButton.action = #selector(AppDelegate.showCaptureShortcuts(_:))
        table.deleteSelection = { [weak self] in self?.removeSelected() }
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        previousButton.target = self
        previousButton.action = #selector(previousItem)
        nextButton.target = self
        nextButton.action = #selector(nextItem)
        optionButton.target = self
        optionButton.action = #selector(toggleOptions)
        screenHint.target = self
        screenHint.action = #selector(captureDisplay)
        screenHint.toolTip = Strings.taskDisplayHint
        queueButton.target = self
        queueButton.action = #selector(showQueue)
        queueButton.toolTip = Strings.batchQueue
        hintButton.target = self
        hintButton.action = #selector(captureRegion)
        groupButton.toolTip = Strings.taskGroupHint
        pageButton.toolTip = Strings.taskPage
        autoButton.toolTip = Strings.batchAutoHint
        takePhotoButton.isHidden = true
        solveButton.keyEquivalent = "\r"
        chooseButton.target = self
        chooseButton.action = #selector(chooseImage)
        pasteButton.target = self
        pasteButton.action = #selector(pasteImage)
        cameraButton.target = self
        cameraButton.action = #selector(toggleCamera)
        takePhotoButton.target = self
        takePhotoButton.action = #selector(takePhoto)
        clearButton.target = self
        clearButton.action = #selector(clearQuestion)
        solveButton.target = self
        solveButton.action = #selector(solveOrStop)
        modelControl.heading = Strings.modelLabel
        modelControl.onChange = { [weak self] in self?.chooseModel() }
        modelControl.toolTip = Strings.solveModelHint
        modelControl.setAccessibilityLabel(Strings.modelLabel)
        modelControl.controlSize = .small
        modelControl.isBordered = false
        modelControl.focusRingType = .none
        for group in OpenAIProvider.modelGroups {
            for id in group {
                modelControl.addItem(withTitle: Self.shortModel(id))
                modelControl.lastItem?.representedObject = id
                modelControl.lastItem?.toolTip = Strings.modelTitle(id)
            }
        }
        modeControl.onChange = { [weak self] in self?.chooseMode() }
        modeControl.addItems(withTitles: WorkbenchActions.all.map(\.localizedName))
        let saved = context.settings.string("action") ?? (context.settings.bool("explain") ? "explain" : "answer")
        modeControl.selectItem(at: WorkbenchActions.all.firstIndex { $0.id == saved } ?? 0)

        noteField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        noteField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        noteField.placeholderString = action.id == "custom" ? Strings.taskCustom : Strings.solveNotePlaceholder
        noteField.font = .systemFont(ofSize: 13)
        noteField.lineBreakMode = .byTruncatingTail
        noteField.usesSingleLineMode = true
        noteField.cell?.sendsActionOnEndEditing = false
        noteField.target = self
        noteField.action = #selector(solve)

        transcript.isEditable = false
        transcript.isSelectable = true
        transcript.isRichText = true
        transcript.font = .systemFont(ofSize: 14)
        transcript.textContainerInset = NSSize(width: 4, height: 6)
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true

        dropView.onDrop = { [weak self] board in self?.read(board) ?? false }
        NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey(_:)),
                                               name: NSWindow.didBecomeKeyNotification, object: nil)
        showDestination()
        updateControls()
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === transcript.window { showDestination() }
    }

    var preferredFirstResponder: NSView? { isCompact ? noteField : table }

    func activate() { showDestination() }

    func deactivate() {
        captureMode = nil
        regionToken += 1
        context.screen?.cancel()
        cancelImport()
        stopAnswer()
        stopCamera()
        destinationTask?.cancel()
    }

    func menuItems() -> [NSMenuItem] {
        let choose = NSMenuItem(title: Strings.solveChooseImage, action: #selector(chooseImage), keyEquivalent: "o")
        choose.target = self
        let clear = NSMenuItem(title: Strings.solveNewQuestion, action: #selector(clearQuestion), keyEquivalent: "k")
        clear.target = self
        let paste = NSMenuItem(title: Strings.solvePaste, action: #selector(pasteImage), keyEquivalent: "v")
        paste.keyEquivalentModifierMask = [.command, .shift]
        paste.target = self
        let captureItems = CaptureMode.allCases.map { mode in
            let action = mode == .region ? #selector(captureRegion) : #selector(captureDisplay)
            let item = NSMenuItem(title: mode.title, action: action, keyEquivalent: mode.key)
            item.target = self
            item.keyEquivalentModifierMask = [.command, .shift]
            item.image = NSImage(systemSymbolName: mode == .region ? "viewfinder" : "display", accessibilityDescription: nil)
            return item
        }
        for (entry, symbol) in [(choose, "folder"), (paste, "doc.on.clipboard"), (clear, "trash")] {
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return captureItems + [choose, paste, clear]
    }

    // MARK: Import

    @objc func captureRegion() { capture(.region) }
    @objc func captureDisplay() { capture(.display) }

    func capture(_ mode: CaptureMode) {
        modelControl.choiceHost?.dismissChoices()
        guard !isImporting, !isSelecting, !isCapturingPhoto else { return }
        guard let screen = context.screen else { showNotice(Strings.taskRegionOS); return }
        stopCamera()
        captureMode = mode
        regionToken += 1
        let token = regionToken
        let destination = context.ai.destination
        updateControls()
        let completion: (Result<CGImage, RegionError>) -> Void = { [weak self] result in
            guard let self, self.isSelecting, token == self.regionToken else { return }
            self.captureMode = nil
            self.holdUntil = Date().addingTimeInterval(6)
            switch result {
            case .success(let image):
                if let picture = QuestionImage.jpeg(image) {
                    let changed = destination?.service != self.context.ai.destination?.service ||
                                  destination?.model != self.context.ai.destination?.model
                    let name = mode == .display ? Strings.taskFullScreen : Strings.taskRegion
                    var result = SolveImport(existing: self.batch.items)
                    result.add(.picture(picture, name: name))
                    self.add(result, answerNow: mode == .display, destinationChanged: changed)
                } else { self.showNotice(Strings.taskRegionError) }
            case .failure(.permission): self.showNotice(Strings.taskPermission)
            case .failure(.unavailable): self.showNotice(Strings.taskRegionOS)
            case .failure(.capture): self.showNotice(Strings.taskRegionError)
            case .failure(.cancelled): break
            }
            self.updateControls()
        }
        switch mode {
        case .region: screen.select(completion)
        case .display: screen.captureDisplay(completion)
        }
    }

    @objc func chooseImage() {
        guard !isAnswering, !isImporting, !isSelecting else { return }
        stopCamera()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf, .plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        context.surface.present(panel) { [weak self] response in
            guard response == .OK else { return }
            self?.load(panel.urls.map(SolveImport.Source.file))
        }
    }

    @objc func pasteImage() {
        guard !isAnswering, !isImporting, !isSelecting else { return }
        _ = read(.general)
    }

    @discardableResult
    func read(_ board: NSPasteboard) -> Bool {
        guard !isAnswering, !isImporting, !isSelecting else { return false }
        let sources = SolveImport.sources(from: board)
        guard !sources.isEmpty else { showNotice(Strings.solveImageUnreadable); return false }
        load(sources)
        return true
    }

    func load(_ sources: [SolveImport.Source]) {
        guard !isAnswering, !isImporting, !isSelecting, !sources.isEmpty else { return }
        stopCamera()
        let initial = SolveImport(existing: batch.items, splitQuestions: isQuestion)
        importing = Task { [weak self] in
            var result = initial
            await result.read(sources)
            guard !Task.isCancelled, let self else { return }
            self.importing = nil
            self.add(result)
        }
        updateControls()
    }

    private func cancelImport() {
        importing?.cancel()
        importing = nil
    }

    func setImage(_ picture: QuestionImage) { addPicture(picture, name: Strings.batchPhoto) }

    private func addPicture(_ picture: QuestionImage, name: String) {
        guard !isAnswering, !isImporting, !isSelecting else { return }
        stopCamera()
        var result = SolveImport(existing: batch.items)
        result.add(.picture(picture, name: name))
        add(result)
    }

    private func add(_ result: SolveImport, answerNow: Bool = false, destinationChanged: Bool = false) {
        holdUntil = Date().addingTimeInterval(6)
        let first = batch.items.count
        batch.items += result.inputs.map { SolveItem(input: $0) }
        feedback.stringValue = ""
        if !result.inputs.isEmpty {
            table.reloadData()
            select(first)
        }
        if result.full {
            showNotice(Strings.batchFull)
        } else if result.skipped > 0 {
            showNotice(Strings.batchSkipped(result.skipped))
        } else if destinationChanged {
            showDestination()
            autoButton.state = .off
            showNotice(Strings.batchChanged)
        } else if answerNow || autoButton.state == .on {
            run(Array(first..<batch.items.count), answerNow: answerNow, append: true)
        }
        updateControls()
    }

    var canGroup: Bool {
        let indexes = table.selectedRowIndexes
        return (2...4).contains(indexes.count) && indexes.allSatisfy {
            batch.items.indices.contains($0) && batch.items[$0].state == .waiting && batch.items[$0].input.images.count == 1
        }
    }

    @objc private func groupPictures() {
        let indices = table.selectedRowIndexes
        guard !isAnswering, !isImporting, canGroup, let first = indices.first else { return }
        let images = indices.flatMap { batch.items[$0].input.images }
        let names = indices.map { batch.items[$0].input.title }.joined(separator: " + ")
        selectedIndex = nil
        for index in indices.reversed() { batch.items.remove(at: index) }
        batch.items.insert(SolveItem(input: .group(images, name: names)), at: first)
        table.reloadData()
        select(first)
    }

    @objc private func flipPage() {
        guard let count = selected?.input.images.count, count > 1 else { return }
        pageIndex = (pageIndex + 1) % count
        imageView.image = image?.preview
        updateControls()
    }

    func queueMenu() -> NSMenu {
        let menu = NSMenu(title: Strings.batchQueue)
        for (index, item) in batch.items.enumerated() {
            let text = item.answer.isEmpty ? item.input.title : item.answer
            let preview = String(text.prefix(36).prefix { !$0.isNewline })
            let model = jobs.first(where: { $0.id == item.id })?.model ?? item.model
            let caption = model.map { "   " + Self.shortModel($0) } ?? ""
            let title = "\(index + 1)   \(item.state.label)   \(preview)\(caption)"
            let entry = NSMenuItem(title: title, action: #selector(jumpToItem(_:)), keyEquivalent: "")
            entry.state = index == selectedIndex ? .on : .off
            entry.target = self
            entry.representedObject = item.id
            menu.addItem(entry)
        }
        return menu
    }

    @objc private func showQueue() {
        queueButton.choiceHost?.present(queueMenu(), layout: .queue)
    }

    @objc private func jumpToItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let row = batch.items.firstIndex(where: { $0.id == id }) else { return }
        select(row, user: true)
    }

    @objc private func previousItem() { select((selectedIndex ?? 0) - 1, user: true) }
    @objc private func nextItem() { select((selectedIndex ?? 0) + 1, user: true) }

    @objc private func removeSelected() {
        guard let index = selectedIndex, !isImporting, !isSelecting, !isCameraOn else { return }
        let indices = isCompact ? IndexSet(integer: index) : table.selectedRowIndexes
        guard let first = indices.first, indices.allSatisfy(batch.items.indices.contains) else { return }
        let removed = Set(indices.map { batch.items[$0].id })
        jobs.removeAll { removed.contains($0.id) }
        if let activeID, removed.contains(activeID) {
            answering?.cancel()
            answering = nil
            self.activeID = nil
        }
        selectedIndex = nil
        for row in indices.reversed() { batch.items.remove(at: row) }
        table.reloadData()
        feedback.stringValue = ""
        if batch.items.isEmpty { renderSelection() } else { select(min(first, batch.items.count - 1)) }
        if !isAnswering { startNext() }
    }

    @objc func clearQuestion() {
        captureMode = nil
        regionToken += 1
        context.screen?.cancel()
        cancelImport()
        stopAnswer()
        stopCamera()
        selectedIndex = nil
        batch.items = []
        table.reloadData()
        autoButton.state = .off
        noteField.stringValue = ""
        feedback.stringValue = ""
        renderSelection()
    }

    // MARK: Camera

    @objc func toggleCamera() {
        if isCameraOn { stopCamera() } else { startCamera() }
    }

    private func startCamera() {
        guard !isAnswering, !isImporting, !isCameraOn, !isStartingCamera, !isCapturingPhoto else { return }
        cameraToken += 1
        let token = cameraToken
        isStartingCamera = true
        updateControls()
        camera.start { [weak self] result in
            guard let self, self.cameraToken == token else { return }
            self.isStartingCamera = false
            switch result {
            case .success:
                // The live picture covers an earlier picture until a photo is added or the camera stops.
                self.isCameraOn = true
                self.showCameraPreview()
                self.cameraButton.title = Strings.solveStopCamera
                self.takePhotoButton.isHidden = false
            case .failure(let failure):
                self.isCameraOn = false
                self.cameraButton.title = Strings.solveCamera
                self.takePhotoButton.isHidden = true
                self.showNotice(SolveTool.message(for: failure))
            }
            self.updateControls()
        }
    }

    private func showCameraPreview() {
        let preview = camera.previewView
        if preview.superview !== dropView {
            preview.translatesAutoresizingMaskIntoConstraints = false
            dropView.addSubview(preview)
            NSLayoutConstraint.activate([
                preview.topAnchor.constraint(equalTo: dropView.topAnchor, constant: 4),
                preview.leadingAnchor.constraint(equalTo: dropView.leadingAnchor, constant: 4),
                preview.trailingAnchor.constraint(equalTo: dropView.trailingAnchor, constant: -4),
                preview.bottomAnchor.constraint(equalTo: dropView.bottomAnchor, constant: -4),
            ])
        }
        preview.isHidden = false
        imageView.isHidden = true
        placeholderView?.isHidden = true
        questionScroll.isHidden = true
    }

    private func stopCamera() {
        cameraToken += 1
        camera.stop()
        isCameraOn = false
        isStartingCamera = false
        isCapturingPhoto = false
        camera.previewView.isHidden = true
        cameraButton.title = Strings.solveCamera
        takePhotoButton.isHidden = true
        updatePreview()
        updateControls()
    }

    @objc func takePhoto() {
        guard isCameraOn, !isAnswering, !isCapturingPhoto else { return }
        let token = cameraToken
        isCapturingPhoto = true
        updateControls()
        camera.capture { [weak self] result in
            guard let self, self.cameraToken == token else { return }
            self.isCapturingPhoto = false
            switch result {
            case .success(let image):
                self.setImage(image)
            case .failure(let failure):
                self.stopCamera()
                self.showNotice(SolveTool.message(for: failure))
            }
        }
    }

    private func append(_ text: String, _ style: Style) {
        guard let storage = transcript.textStorage else { return }
        let atEnd = transcript.visibleRect.maxY >= transcript.bounds.maxY - 4
        let before = storage.length
        storage.append(NSAttributedString(string: text, attributes: attributes(style)))
        // A short first line is the answer. Longer explanations stay at reading size.
        if style == .answer, before < 160, isQuestion {
            let first = (storage.string as NSString).lineRange(for: NSRange(location: 0, length: 0))
            let large = first.length <= 90
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: large ? (isCompact ? 23 : 28) : 16,
                                                                 weight: large ? .semibold : .medium), range: first)
        }
        transcript.needsDisplay = true
        if atEnd { transcript.scrollToEndOfDocument(nil) }
    }

    private func attributes(_ style: Style) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        switch style {
        case .answer:
            return [.font: NSFont.systemFont(ofSize: isCompact ? 14 : 16), .foregroundColor: NSColor.white, .paragraphStyle: paragraph]
        case .notice:
            return [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]
        }
    }

    private static func message(for failure: CameraFailure) -> String {
        switch failure {
        case .unavailable: return Strings.solveCameraUnavailable
        case .notAuthorized: return Strings.solveCameraNotAuthorized
        case .noPicture: return Strings.solvePhotoFailed
        case .failed(let detail):
            return detail.isEmpty ? Strings.solveCameraFailed : Strings.solveCameraFailed + " " + detail
        }
    }

    // MARK: Queue and answers

    @objc private func toggleOptions() {
        guard let row = optionsRow else { return }
        row.isHidden.toggle()
        optionsHeight?.constant = row.isHidden ? 0 : 30
        optionButton.style = row.isHidden ? .quiet : .secondary
    }

    @objc private func openSettings() { context.ai.showSettings() }

    @objc func chooseMode() {
        context.settings.set(action.id, for: "action")
        if action.id == "custom" && optionsRow?.isHidden == true { toggleOptions() }
        noteField.placeholderString = action.id == "custom" ? Strings.taskCustom : Strings.solveNotePlaceholder
        autoButton.state = .off
        feedback.stringValue = ""
        updatePlaceholder()
        updateControls()
    }

    @objc private func toggleAuto() {
        feedback.textColor = .secondaryLabelColor
        feedback.stringValue = autoButton.state == .on ? Strings.batchAutoHint : ""
    }

    @objc func solveOrStop() {
        if isAnswering { stopAnswer() } else { solve() }
    }

    @objc func solve() {
        guard !batch.items.isEmpty else { showNotice(Strings.solveNoImage); return }
        if batch.items.count == 1 { run([0]); return }
        let pending = batch.pending
        run(pending.isEmpty ? batch.failed : pending)
    }

    @objc private func redo() {
        if let selectedIndex { run([selectedIndex]) }
    }

    private func run(_ indices: [Int], answerNow: Bool = false, append: Bool = false) {
        guard !indices.isEmpty, append || !isAnswering, !isImporting, !isSelecting,
              !isStartingCamera, !isCameraOn, !isCapturingPhoto else { return }
        // A screen answer must never run an unrelated template or its instructions.
        let quick = answerNow && !isQuestion
        let selectedAction = quick ? WorkbenchActions.quick : action
        let note = quick ? "" : noteField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if selectedAction.id == "custom" && note.isEmpty { showNotice(Strings.taskCustom); return }
        let destination = context.ai.destination
        guard destination?.service == lastDestination?.service, destination?.model == lastDestination?.model else {
            showDestination()
            autoButton.state = .off
            showNotice(Strings.batchChanged)
            return
        }
        feedback.stringValue = ""
        followActive = true
        let model = selectedModel
        jobs += indices.map { Job(id: batch.items[$0].id, action: selectedAction, model: model, note: note, destination: destination) }
        if !isAnswering { startNext() }
    }

    private func startNext() {
        guard !jobs.isEmpty else {
            holdUntil = Date().addingTimeInterval(8)
            updateControls()
            return
        }
        let job = jobs.removeFirst()
        let ai = context.ai
        activeID = job.id
        answering = Task { [weak self] in
            guard !Task.isCancelled, let self, let index = self.activeIndex else { return }
            // A settings change must not silently redirect the rest of an approved batch.
            guard ai.destination?.service == job.destination?.service, ai.destination?.model == job.destination?.model else {
                self.jobs.removeAll()
                self.activeID = nil
                self.answering = nil
                self.showDestination()
                self.autoButton.state = .off
                self.showNotice(Strings.batchChanged)
                self.updateControls()
                return
            }
            self.batch.items[index].start()
            self.batch.items[index].model = job.model
            self.batch.items[index].taskName = job.action.localizedName
            if self.followActive { self.select(index) }
            self.refresh(index)
            let request = Self.request(for: self.batch.items[index].input, note: job.note, action: job.action)
            var pause = false
            do {
                stream: for try await event in ai.respond(request, openAIModel: job.model) {
                    guard !Task.isCancelled, let row = self.activeIndex else { return }
                    switch event {
                    case .text(let piece):
                        self.batch.items[row].answer += piece
                        if row == self.selectedIndex { self.append(piece, .answer) }
                    case .finished(let finish):
                        self.batch.items[row].finish(finish.reason)
                        break stream
                    }
                }
                guard !Task.isCancelled, let row = self.activeIndex else { return }
                if self.batch.items[row].state == .answering { throw AIError.interrupted }
            } catch {
                guard !Task.isCancelled, let row = self.activeIndex else { return }
                self.batch.items[row].fail(Strings.describe(error))
                pause = SolveBatch.shouldPause(after: error)
            }
            guard let row = self.activeIndex else { return }
            self.activeID = nil
            self.answering = nil
            if pause {
                self.jobs.removeAll()
                self.autoButton.state = .off
                self.select(row)
            }
            self.refresh(row)
            self.startNext()
        }
        updateControls()
    }

    func stopAnswer() {
        jobs.removeAll()
        answering?.cancel()
        answering = nil
        let index = activeIndex
        activeID = nil
        if let index, batch.items[index].state == .answering {
            batch.items[index].state = .stopped
            refresh(index)
        }
        updateControls()
    }

    static func request(for input: SolveItem.Input, note: String, action: AIAction) -> AIRequest {
        if case .text(let text) = input { return action.request(text: text, note: note) }
        let parts = input.images.map { AIMessage.Part.image($0.data, mediaType: $0.mediaType) }
        return action.request(images: parts, note: note)
    }

    // MARK: Selection and progress

    func select(_ index: Int, user: Bool = false) {
        guard batch.items.indices.contains(index) else { return }
        if user { followActive = index == activeIndex }
        selectedIndex = index
        pageIndex = 0
        if !isCompact && (!user || !table.selectedRowIndexes.contains(index)) && (table.selectedRow != index || table.numberOfSelectedRows != 1) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
        renderSelection()
    }

    private func refresh(_ index: Int) {
        if !isCompact { table.reloadData(forRowIndexes: IndexSet(integer: index), columnIndexes: IndexSet(integer: 0)) }
        if selectedIndex == index { renderSelection() } else { updateControls() }
    }

    private func updatePreview() {
        if isCompact {
            let previewing = image != nil && selected?.state == .waiting
            imageView.isHidden = !previewing
            scroll.isHidden = previewing
            return
        }
        imageView.isHidden = isCameraOn || image == nil
        placeholderView?.isHidden = isCameraOn || selected != nil
        questionScroll.isHidden = isCameraOn || selected == nil || image != nil
    }

    private func renderSelection() {
        imageView.image = image?.preview
        thumb.image = imageView.image
        questionText.string = ""
        if case .text(let text) = selected?.input {
            questionText.setPlainText(text)
            questionText.scrollToBeginningOfDocument(nil)
        }
        updatePreview()
        transcript.string = ""
        if let item = selected {
            if !item.answer.isEmpty { append(item.answer + (item.state == .answering ? "" : "\n"), .answer) }
            if !item.notice.isEmpty { append(item.notice + "\n", .notice) }
        }
        transcript.scrollToBeginningOfDocument(nil)
        updatePlaceholder()
        updateControls()
    }

    static func shortModel(_ id: String) -> String {
        Strings.modelTitle(id).components(separatedBy: "  ·  ")[0]
    }

    @objc private func chooseModel() {
        updatePlaceholder()
        updateControls()
        feedback.textColor = .secondaryLabelColor
        feedback.stringValue = Strings.solveModelHint
    }

    private var missingKey = false
    private func showDestination() {
        destinationTask?.cancel()
        missingKey = false
        let ai = context.ai
        if let lastDestination, lastDestination.service != ai.destination?.service || lastDestination.model != ai.destination?.model {
            autoButton.state = .off
        }
        if let current = ai.destination, current.model != lastDestination?.model || current.service != lastDestination?.service {
            modelControl.selectItem(at: modelControl.indexOfItem(withRepresentedObject: current.model))
        }
        modelControl.isHidden = !ai.supportsModelSelection
        destinationLabel.isHidden = ai.supportsModelSelection
        lastDestination = ai.destination
        destinationLabel.stringValue = ai.destination.map { "\($0.service) · \($0.model)" } ?? Strings.aiNoService
        updatePlaceholder()
        destinationTask = Task { [weak self] in
            let status = await ai.status()
            guard !Task.isCancelled, let self else { return }
            self.missingKey = status == .missingKey
            self.updatePlaceholder()
        }
    }

    private func updatePlaceholder() {
        guard let destination = context.ai.destination else {
            transcript.placeholder = Strings.aiNoService
            return
        }
        let model = selectedModel ?? destination.model
        if selected?.state == .answering {
            transcript.placeholder = Strings.batchAnswering
        } else if missingKey {
            transcript.placeholder = Strings.aiNoKey
        } else if isCompact || !isQuestion {
            transcript.placeholder = selected == nil ? Strings.taskInput + "\n" + destinationLabel.stringValue
                : Strings.solveReady(service: destination.service, model: model)
        } else {
            transcript.placeholder = selected == nil
                ? Strings.solveEmpty(service: destination.service, model: model)
                : Strings.solveReady(service: destination.service, model: model)
        }
        if isCompact && selected == nil && !missingKey {
            transcript.placeholder = ""
        }
        updateCaptureHints()
        transcript.needsDisplay = true
    }

    private func updateCaptureHints() {
        hintButton.isHidden = selected != nil || isImporting || isSelecting || missingKey || !transcript.string.isEmpty
        screenHint.isHidden = hintButton.isHidden
        if isCompact {
            regionButton.isHidden = !hintButton.isHidden
            displayButton.isHidden = !hintButton.isHidden
        }
    }

    private func showNotice(_ text: String) {
        feedback.textColor = .systemOrange
        feedback.stringValue = text
        if transcript.string.isEmpty {
            append(text + "\n", .notice)
            updateCaptureHints()
        }
    }

    func updateControls() {
        let ready = !isAnswering && !isImporting && !isSelecting && !isStartingCamera && !isCapturingPhoto
        for control in [chooseButton, pasteButton, cameraButton, autoButton, noteField, modeControl] as [NSControl] {
            control.isEnabled = ready
        }
        modeControl.isEnabled = ready && plugin == nil
        modelControl.isEnabled = !isSelecting && !isImporting
        dropView.acceptsDrop = ready
        takePhotoButton.isEnabled = ready && isCameraOn
        let canCapture = !isImporting && !isSelecting && !isStartingCamera && !isCapturingPhoto
        regionButton.isEnabled = canCapture
        displayButton.isEnabled = canCapture
        removeButton.isEnabled = canCapture && !isCameraOn && (isCompact ? selected != nil : table.numberOfSelectedRows > 0)
        if isCompact { removeButton.isHidden = selected == nil }
        clearButton.isEnabled = selected != nil || !ready || isCameraOn
        let count = batch.items.count
        let pending = batch.pending
        let failed = batch.failed
        let done = batch.items.filter { $0.state == .complete }.count
        let review = batch.items.filter { $0.state.needsReview }.count
        blankLabel.isHidden = count > 0
        groupButton.isEnabled = ready && !isCameraOn && canGroup
        let images = selected?.input.images.count ?? 0
        pageButton.isHidden = images < 2
        pageButton.title = "\(pageIndex + 1)/\(images) ›"
        previousButton.isEnabled = (selectedIndex ?? 0) > 0
        nextButton.isEnabled = (selectedIndex ?? 0) + 1 < count
        autoButton.title = isCompact ? Strings.taskAutoShort : (isQuestion ? Strings.batchAuto : Strings.taskAuto)
        progress.maxValue = Double(max(1, count))
        progress.review = review
        progress.doubleValue = Double(done + review)
        summary.stringValue = isImporting ? Strings.batchReading : Strings.batchProgress(done, count, review)
        let resultName = isQuestion ? Strings.batchAnswer : Strings.taskResult
        resultTitle.stringValue = captureMode?.title ?? (isImporting ? Strings.batchReading :
            selected?.state == .answering ? Strings.batchAnswering : selected == nil ? Strings.taskReady : resultName)
        if isImporting || isAnswering || isSelecting { loading.startAnimation(nil) } else { loading.stopAnimation(nil) }
        thumb.isHidden = image == nil || selected?.state == .waiting
        updateCaptureHints()
        hintButton.title = isQuestion ? Strings.taskCaptureQuestion : Strings.taskRegion
        hintButton.isEnabled = ready
        if isCompact {
            solveButton.isHidden = selected == nil || (!isAnswering && pending.isEmpty && failed.isEmpty && count > 1)
            previousButton.isHidden = count < 2
            nextButton.isHidden = count < 2
            sourceLabel.stringValue = selected.map { String($0.input.title.prefix(128).prefix { !$0.isNewline }) } ?? (selectedModel == nil ? destinationLabel.stringValue : "OpenAI API")
        } else {
            groupButton.isHidden = batch.items.filter { $0.state == .waiting && $0.input.images.count == 1 }.count < 2
            redoButton.isHidden = count < 2
            sourceLabel.stringValue = selected == nil ? Strings.taskTip : isQuestion ? Strings.taskQuestion : Strings.taskOriginal
        }
        answerLabel.stringValue = selectedIndex.map { index in
            let item = batch.items[index]
            let name = isCompact ? item.input.title : item.taskName.isEmpty ? resultName : item.taskName
            return "\(index + 1)/\(count)  ·  \(item.state.label)  ·  " + String(name.prefix(100).prefix { !$0.isNewline })
        } ?? resultName
        if isCompact {
            answerLabel.isHidden = true
            queueButton.isHidden = count < 2
            queueButton.title = "\((selectedIndex ?? 0) + 1)/\(count)"
            queueButton.setAccessibilityLabel(Strings.batchQueue + " " + queueButton.title)
            resultTitle.isHidden = !modelControl.isHidden
        }
        if let selected, let model = jobs.first(where: { $0.id == selected.id })?.model ?? selected.model ?? selectedModel {
            let caption = Self.shortModel(model)
            if isCompact {
                answerLabel.stringValue = selected.state.label + " · " + caption
                answerLabel.isHidden = false
            } else { answerLabel.stringValue += " · " + caption }
        }
        redoButton.isEnabled = ready && !isCameraOn && selected?.state != .waiting
        copyButton.isEnabled = selected?.answer.isEmpty == false && selected?.state != .answering
        copyAllButton.isEnabled = ready && batch.items.contains { !$0.answer.isEmpty }
        exportButton.isEnabled = ready && count > 0
        if isAnswering {
            solveButton.title = Strings.solveStop
        } else if !pending.isEmpty {
            let start = batch.items.contains { $0.state == .stopped } ? Strings.batchResume : (isQuestion ? Strings.solveAction : Strings.taskStart)
            solveButton.title = "\(start) (\(pending.count))"
        } else if count == 1 {
            solveButton.title = Strings.batchRedo
        } else if !failed.isEmpty {
            solveButton.title = "\(Strings.batchRetry) (\(failed.count))"
        } else {
            solveButton.title = count == 0 ? (isQuestion ? Strings.solveAction : Strings.taskStart) : Strings.batchComplete
        }
        let rerun = pending.isEmpty && count > 0
        let icon = isAnswering ? "stop.fill" : !rerun ? "play.fill" : count > 1 && failed.isEmpty ? "checkmark" : "arrow.clockwise"
        solveButton.configure(icon, style: isCompact && rerun && !isAnswering ? .quiet : .primary,
                              iconOnly: isCompact && rerun && !isAnswering)
        solveButton.isEnabled = isAnswering || (ready && !isCameraOn && (!pending.isEmpty || !failed.isEmpty || count == 1))
    }

    // MARK: Explicit output only

    @objc private func copyAnswer() {
        if let selected, selected.state != .answering { copy(selected.answer) }
    }

    @objc private func copyAll() {
        guard !isAnswering else { return }
        copy(batch.answerKey)
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(text, forType: .string) {
            feedback.textColor = .secondaryLabelColor
            feedback.stringValue = Strings.batchCopied
        }
    }

    @objc private func exportCSV() {
        guard !isAnswering, !isImporting, !batch.items.isEmpty else { return }
        stopCamera()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "OffAir.csv"
        let data = batch.csv
        context.surface.present(panel) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                self.feedback.textColor = .secondaryLabelColor
                self.feedback.stringValue = Strings.batchSaved
            } catch {
                self.showNotice(Strings.batchSaveFailed)
            }
        }
    }
}
