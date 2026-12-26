import AppKit
import OffAir
import OffAirKit
import UniformTypeIdentifiers

/// A drop area that takes a picture file or image data.
@MainActor
final class ImageDropView: NSView {
    var onImage: ((QuestionImage) -> Void)?
    var onReject: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func image(from info: NSDraggingInfo) -> QuestionImage? {
        QuestionImage.from(pasteboard: info.draggingPasteboard)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        image(from: sender) != nil ? .copy : []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        image(from: sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let image = image(from: sender) else {
            onReject?()
            return false
        }
        onImage?(image)
        return true
    }
}

/// A question in a picture: dropped, pasted, chosen from a file or taken with the camera.
///
/// The answer is written out as it arrives. The picture and the answer go to the service the user chose;
/// nothing is saved. A tool that captures and lets a model answer has to be seen by everyone watching the
/// screen, so this one lives in an ordinary window that cannot be hidden.
@MainActor
final class SolveTool: NSObject, OffAirTool {
    enum Mode: String {
        /// The final answer first, as briefly as possible.
        case quick
        /// The solution step by step.
        case explain
    }

    private enum Style { case answer, notice }

    private enum Outcome {
        case finished(AIFinish)
        case stopped
        case failed(Error)
    }

    static let manifest = ToolManifest(
        id: "solve",
        name: ["en": "Question Helper", "zh-Hans": "讲题助手", "ja": "問題ヘルパー"],
        symbol: "camera.viewfinder",
        surface: .shared,
        needs: [.camera, .aiAnswer, .network],
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 520, height: 600), minimumSize: NSSize(width: 420, height: 420)))

    static let quickInstructions = """
        You help with a question shown in a picture. Read the question and give the final answer first, as briefly as possible. \
        Answer in the language of the question. If it is a multiple-choice question, give the option letter and its text. \
        Write plain text; the window does not render Markdown.
        """

    static let explainInstructions = """
        You help with a question shown in a picture. Read the question and explain the solution step by step. \
        Answer in the language of the question. Write plain text; the window does not render Markdown. \
        End with the final answer clearly stated.
        """

    let dropView = ImageDropView()
    let imageView = NSImageView()
    let placeholderLabel = NSTextField(wrappingLabelWithString: Strings.solveImagePlaceholder)
    let chooseButton = NSButton(title: Strings.solveChooseImage, target: nil, action: nil)
    let pasteButton = NSButton(title: Strings.solvePaste, target: nil, action: nil)
    let cameraButton = NSButton(title: Strings.solveCamera, target: nil, action: nil)
    let takePhotoButton = NSButton(title: Strings.solveTakePhoto, target: nil, action: nil)
    let modeControl = NSSegmentedControl(labels: [Strings.solveQuick, Strings.solveExplain], trackingMode: .selectOne, target: nil, action: nil)
    let noteField = NSTextField()
    let clearButton = NSButton(title: Strings.solveClear, target: nil, action: nil)
    let solveButton = NSButton(title: Strings.solveAction, target: nil, action: nil)

    let transcript: OffAirTextView
    private let scroll: NSScrollView
    private let context: ToolContext
    private let camera: CameraSource
    private(set) var image: QuestionImage?
    private var isCameraOn = false
    private var isStartingCamera = false
    private var isCapturingPhoto = false
    /// Counts camera work, so that a late start, photo or error is dropped after the camera was stopped.
    private var cameraToken = 0
    private var answering: Task<Void, Never>?
    /// Counts questions, so that an answer to a question that was cleared is dropped.
    private var question = 0

    /// Whether an answer is on its way.
    var isAnswering: Bool { answering != nil }

    convenience init(context: ToolContext) {
        self.init(context: context, camera: nil)
    }

    init(context: ToolContext, camera: CameraSource? = nil) {
        self.context = context
        self.camera = camera ?? AVCameraSource()
        (scroll, transcript) = OffAirTextView.makeScrollable()
        super.init()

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

        for button in [chooseButton, pasteButton, cameraButton, takePhotoButton, clearButton, solveButton] {
            button.bezelStyle = .rounded
        }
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
        modeControl.target = self
        modeControl.action = #selector(chooseMode)
        modeControl.selectedSegment = context.settings.bool("explain") ? 1 : 0

        noteField.placeholderString = Strings.solveNotePlaceholder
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

        dropView.onImage = { [weak self] image in self?.setImage(image) }
        dropView.onReject = { [weak self] in self?.showNotice(Strings.solveImageUnreadable) }
        showDestination()
        updateControls()
    }

    func makeView() -> NSView {
        let container = NSView()
        dropView.translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        noteField.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        dropView.addSubview(imageView)
        dropView.addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: dropView.topAnchor, constant: 6),
            imageView.leadingAnchor.constraint(equalTo: dropView.leadingAnchor, constant: 6),
            imageView.trailingAnchor.constraint(equalTo: dropView.trailingAnchor, constant: -6),
            imageView.bottomAnchor.constraint(equalTo: dropView.bottomAnchor, constant: -6),
            placeholderLabel.centerYAnchor.constraint(equalTo: dropView.centerYAnchor),
            placeholderLabel.leadingAnchor.constraint(equalTo: dropView.leadingAnchor, constant: 18),
            placeholderLabel.trailingAnchor.constraint(equalTo: dropView.trailingAnchor, constant: -18),
        ])

        let spacer1 = NSView()
        spacer1.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer1.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row1 = NSStackView(views: [chooseButton, pasteButton, cameraButton, takePhotoButton, spacer1, modeControl])
        row1.orientation = .horizontal
        row1.alignment = .centerY
        row1.spacing = 8
        row1.translatesAutoresizingMaskIntoConstraints = false

        let spacer2 = NSView()
        spacer2.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer2.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row3 = NSStackView(views: [clearButton, spacer2, solveButton])
        row3.orientation = .horizontal
        row3.alignment = .centerY
        row3.spacing = 8
        row3.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(dropView)
        container.addSubview(row1)
        container.addSubview(noteField)
        container.addSubview(row3)
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            dropView.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            dropView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            dropView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            dropView.heightAnchor.constraint(equalToConstant: 180),
            row1.topAnchor.constraint(equalTo: dropView.bottomAnchor, constant: 10),
            row1.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            row1.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            noteField.topAnchor.constraint(equalTo: row1.bottomAnchor, constant: 8),
            noteField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            noteField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            row3.topAnchor.constraint(equalTo: noteField.bottomAnchor, constant: 8),
            row3.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            row3.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: row3.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
        ])
        return container
    }

    var preferredFirstResponder: NSView? { noteField }

    /// The service and the model may have changed in the settings since the tool was last in front.
    func activate() { showDestination() }

    /// Not in front any more: stop the camera. An answer already asked for may finish.
    func deactivate() { stopCamera() }

    func menuItems() -> [NSMenuItem] {
        let choose = NSMenuItem(title: Strings.solveChooseImage, action: #selector(chooseImage), keyEquivalent: "o")
        choose.target = self
        let clear = NSMenuItem(title: Strings.solveNewQuestion, action: #selector(clearQuestion), keyEquivalent: "k")
        clear.target = self
        return [choose, clear]
    }

    // MARK: The picture

    func setImage(_ image: QuestionImage) {
        cancelAnswer()
        stopCamera()
        self.image = image
        imageView.image = image.preview
        imageView.isHidden = false
        placeholderLabel.isHidden = true
        transcript.string = ""
        showDestination()
        updateControls()
    }

    @objc func clearQuestion() {
        cancelAnswer()
        stopCamera()
        image = nil
        imageView.image = nil
        imageView.isHidden = true
        placeholderLabel.isHidden = false
        noteField.stringValue = ""
        transcript.string = ""
        showDestination()
        updateControls()
    }

    @objc func chooseImage() {
        guard !isAnswering else { return }
        stopCamera()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        context.surface.present(panel) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            guard let image = QuestionImage.load(from: url) else {
                self?.showNotice(Strings.solveImageUnreadable)
                return
            }
            self?.setImage(image)
        }
    }

    @objc func pasteImage() {
        guard !isAnswering else { return }
        guard let image = QuestionImage.from(pasteboard: NSPasteboard.general) else {
            NSSound.beep()
            showNotice(Strings.solveImageUnreadable)
            return
        }
        setImage(image)
    }

    @objc func toggleCamera() {
        if isCameraOn { stopCamera() } else { startCamera() }
    }

    private func startCamera() {
        guard !isAnswering, !isCameraOn, !isStartingCamera, !isCapturingPhoto else { return }
        cameraToken += 1
        let token = cameraToken
        isStartingCamera = true
        updateControls()
        camera.start { [weak self] result in
            guard let self, self.cameraToken == token else { return }
            self.isStartingCamera = false
            switch result {
            case .success:
                // The live picture covers an earlier picture until a photo replaces it or the camera stops.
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
        placeholderLabel.isHidden = true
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
        if image != nil {
            imageView.isHidden = false
            placeholderLabel.isHidden = true
        } else {
            imageView.isHidden = true
            placeholderLabel.isHidden = false
        }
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

    // MARK: The answer

    /// While nothing has been asked, the view says where a picture would go.
    private func showDestination() {
        guard let destination = context.ai.destination else {
            transcript.placeholder = Strings.chatNoService
            return
        }
        transcript.placeholder = image == nil
            ? Strings.solveEmpty(service: destination.service, model: destination.model)
            : Strings.solveReady(service: destination.service, model: destination.model)
        Task { [weak self] in
            guard let self else { return }
            if await self.context.ai.status() == .missingKey { self.transcript.placeholder = Strings.chatNoKey }
        }
    }

    @objc func chooseMode() {
        context.settings.set(modeControl.selectedSegment == 1, for: "explain")
    }

    @objc func solveOrStop() {
        if isAnswering { stopAnswer() } else { solve() }
    }

    @objc func solve() {
        guard let image, !isAnswering else {
            if image == nil { showNotice(Strings.solveNoImage) }
            return
        }
        let note = noteField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = modeControl.selectedSegment == 1 ? Mode.explain : .quick
        let stream = context.ai.respond(SolveTool.request(for: image, note: note, mode: mode))
        transcript.string = ""
        let asked = question
        setAnswering(Task { [weak self] in
            var answer = ""
            var outcome = Outcome.failed(AIError.interrupted)
            do {
                for try await event in stream {
                    guard let self, self.question == asked else { return }
                    switch event {
                    case .text(let piece):
                        answer += piece
                        self.append(piece, .answer)
                    case .finished(let finish):
                        outcome = .finished(finish)
                    }
                }
                // A stream that is cancelled ends without an error.
                if Task.isCancelled { outcome = .stopped }
            } catch {
                outcome = Task.isCancelled || error is CancellationError ? .stopped : .failed(error)
            }
            guard let self, self.question == asked else { return }
            self.finish(answer: answer, outcome)
        })
    }

    func stopAnswer() {
        answering?.cancel()
    }

    private func cancelAnswer() {
        question += 1
        answering?.cancel()
        setAnswering(nil)
    }

    private func finish(answer: String, _ outcome: Outcome) {
        setAnswering(nil)
        switch outcome {
        case .finished(let finish):
            switch finish.reason {
            case .complete:
                append("\n", .answer)
            case .lengthLimit:
                append("\n" + Strings.chatCutOff + "\n", .notice)
            case .refused:
                // What arrived before the service declined is not an answer.
                transcript.string = ""
                append(Strings.chatRefused + "\n", .notice)
            }
        case .stopped:
            if answer.isEmpty {
                transcript.string = ""
                showDestination()
            } else {
                append("\n", .answer)
            }
        case .failed(let error):
            transcript.string = ""
            append(Strings.describe(error) + "\n", .notice)
        }
    }

    private func setAnswering(_ task: Task<Void, Never>?) {
        answering = task
        updateControls()
    }

    /// While an answer is on its way, the button stops it. With no picture, or while the camera is live,
    /// there is nothing to send. Starting over stays available and cancels an answer or the camera.
    private func updateControls() {
        let answering = isAnswering
        let cameraBusy = isStartingCamera || isCapturingPhoto
        let ready = !answering && !cameraBusy
        chooseButton.isEnabled = ready
        pasteButton.isEnabled = ready
        noteField.isEnabled = ready
        modeControl.isEnabled = ready
        cameraButton.isEnabled = ready
        takePhotoButton.isEnabled = ready && isCameraOn
        clearButton.isEnabled = true
        solveButton.title = answering ? Strings.solveStop : Strings.solveAction
        solveButton.isEnabled = answering || (ready && image != nil && !isCameraOn)
    }

    // MARK: Writing

    private func showNotice(_ text: String) {
        if (transcript.textStorage?.length ?? 0) > 0 { append("\n", .notice) }
        append(text + "\n", .notice)
    }

    private func append(_ text: String, _ style: Style) {
        guard let storage = transcript.textStorage else { return }
        let atEnd = transcript.visibleRect.maxY >= transcript.bounds.maxY - 4
        storage.append(NSAttributedString(string: text, attributes: attributes(style)))
        transcript.needsDisplay = true
        if atEnd { transcript.scrollToEndOfDocument(nil) }
    }

    private func attributes(_ style: Style) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        switch style {
        case .answer:
            return [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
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

    static func request(for image: QuestionImage, note: String, mode: Mode) -> AIRequest {
        let instructions = mode == .quick ? quickInstructions : explainInstructions
        let prompt = mode == .quick ? "Solve this question. Give the answer first." : "Solve this question and explain the steps."
        let text = note.isEmpty ? prompt : prompt + "\n" + note
        let message = AIMessage(role: .user, parts: [.image(image.data, mediaType: image.mediaType), .text(text)])
        return AIRequest(instructions: instructions, messages: [message], preference: mode == .quick ? .fast : .balanced)
    }
}
