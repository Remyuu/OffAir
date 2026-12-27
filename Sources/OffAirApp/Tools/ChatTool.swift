import AppKit
import OffAir
import OffAirKit

/// The line a question is typed into, with the button that sends it. It draws its own rounded background.
final class PromptBar: NSView, KeyboardInputView {
    let field = NSTextField()
    let button = SymbolButton(symbol: "arrow.up.circle.fill", tip: Strings.tipSend)

    var placeholder = "" { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.sendsActionOnEndEditing = false
        field.translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        addSubview(button)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    /// Fixed colours, as in `AddressBar`.
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = (dark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.06)).cgColor
        field.textColor = dark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0, alpha: 0.85)
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: dark ? NSColor(white: 1, alpha: 0.45) : NSColor(white: 0, alpha: 0.40),
        ])
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }
}

/// A conversation with a model: the user types a question, the answer is written out as it arrives.
///
/// Nothing is captured. What goes to the service is what the user typed here, and the earlier turns of the
/// same conversation. The conversation lives in memory and is gone when the tool is.
@MainActor
final class ChatTool: NSObject, OffAirTool {
    static let manifest = ToolManifest(
        id: "chat",
        name: ["en": "AI Chat", "zh-Hans": "AI 对话", "ja": "AI チャット"],
        symbol: "bubble.left.and.bubble.right",
        needs: [.aiAnswer, .network],
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 460, height: 520), minimumSize: NSSize(width: 380, height: 260)))

    /// The view shows plain text, so the model is told not to mark its answer up.
    static let instructions = """
        You answer questions in a small window on the user's Mac. Be brief and direct. \
        Answer in the language of the question. Write plain text: the window does not render Markdown.
        """

    private enum Style { case question, answer, notice }

    private enum Outcome {
        case finished(AIFinish)
        case stopped
        case failed(Error)
    }

    let bar = PromptBar()
    let transcript: OffAirTextView
    /// The conversation as the next request will carry it.
    private(set) var messages: [AIMessage] = []
    /// Whether an answer is on its way.
    var isAnswering: Bool { answering != nil }

    private let context: ToolContext
    private let scroll: NSScrollView
    private let onIsland: Bool
    private var answering: Task<Void, Never>?
    /// Counts conversations, so that an answer to a conversation that was cleared is dropped.
    private var conversation = 0

    init(context: ToolContext) {
        self.context = context
        onIsland = context.surface.placement == .island
        (scroll, transcript) = OffAirTextView.makeScrollable()
        super.init()

        transcript.isEditable = false
        transcript.isSelectable = true
        transcript.isRichText = true
        transcript.font = .systemFont(ofSize: onIsland ? 13 : 14)
        transcript.textContainerInset = onIsland ? NSSize(width: 12, height: 8) : NSSize(width: 14, height: 14)
        scroll.borderType = .noBorder
        if onIsland {
            transcript.drawsBackground = false
            scroll.drawsBackground = false
            scroll.autohidesScrollers = true
            scroll.verticalScroller = IslandScroller()
        }
        bar.placeholder = Strings.chatPrompt
        bar.field.target = self
        bar.field.action = #selector(send)
        bar.button.target = self
        bar.button.action = #selector(sendOrStop)
        showDestination()
    }

    func makeView() -> NSView {
        let container = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scroll)
        container.addSubview(bar)
        let margin: CGFloat = onIsland ? 10 : 12
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: margin),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -margin),
            bar.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -margin),
        ])
        return container
    }

    var preferredFirstResponder: NSView? { bar.field }

    /// The service and the model may have changed in the settings since the tool was last in front.
    func activate() { showDestination() }

    func menuItems() -> [NSMenuItem] {
        let clear = NSMenuItem(title: Strings.newConversation, action: #selector(clearConversation), keyEquivalent: "k")
        clear.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: nil)
        clear.target = self
        return [clear]
    }

    // MARK: The conversation

    /// While nothing has been asked, the view says where a question would go.
    private func showDestination() {
        guard let destination = context.ai.destination else {
            transcript.placeholder = Strings.chatNoService
            return
        }
        transcript.placeholder = Strings.chatEmpty(service: destination.service, model: destination.model)
        Task { [weak self] in
            guard let self else { return }
            if await self.context.ai.status() == .missingKey { self.transcript.placeholder = Strings.chatNoKey }
        }
    }

    @objc private func sendOrStop() {
        if isAnswering { stop() } else { send() }
    }

    @objc func send() {
        let question = bar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        bar.field.stringValue = ""
        messages.append(.user(question))
        if (transcript.textStorage?.length ?? 0) > 0 { append("\n", .answer) }
        append(question + "\n", .question)

        let start = transcript.textStorage?.length ?? 0
        let asked = conversation
        let stream = context.ai.respond(AIRequest(instructions: ChatTool.instructions, messages: messages))
        setAnswering(Task { [weak self] in
            var answer = ""
            var outcome = Outcome.failed(AIError.interrupted)
            do {
                for try await event in stream {
                    guard let self, self.conversation == asked else { return }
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
            guard let self, self.conversation == asked else { return }
            self.finish(question: question, answer: answer, from: start, outcome)
        })
    }

    func stop() {
        answering?.cancel()
    }

    private func finish(question: String, answer: String, from start: Int, _ outcome: Outcome) {
        setAnswering(nil)
        switch outcome {
        case .finished(let finish):
            switch finish.reason {
            case .complete:
                messages.append(.assistant(answer))
                append("\n", .answer)
            case .lengthLimit:
                messages.append(.assistant(answer))
                append("\n" + Strings.chatCutOff + "\n", .notice)
            case .refused:
                // What arrived before the service declined is not an answer.
                retract(from: start, notice: Strings.chatRefused)
            }
        case .stopped:
            if answer.isEmpty {
                messages.removeLast()
            } else {
                messages.append(.assistant(answer))
            }
            append("\n", .answer)
        case .failed(let error):
            retract(from: start, notice: Strings.describe(error))
            // The question goes back into the field, to be sent again once the cause is dealt with.
            if bar.field.stringValue.isEmpty { bar.field.stringValue = question }
        }
    }

    /// Takes a turn that did not end in an answer out of the conversation, and says why in its place.
    private func retract(from start: Int, notice: String) {
        if messages.last?.role == .user { messages.removeLast() }
        if let storage = transcript.textStorage, storage.length > start {
            storage.deleteCharacters(in: NSRange(location: start, length: storage.length - start))
        }
        append(notice + "\n", .notice)
    }

    @objc func clearConversation() {
        conversation += 1
        answering?.cancel()
        setAnswering(nil)
        messages = []
        transcript.string = ""
        showDestination()
    }

    private func setAnswering(_ task: Task<Void, Never>?) {
        answering = task
        bar.button.symbolName = task == nil ? "arrow.up.circle.fill" : "stop.circle.fill"
        bar.button.toolTip = task == nil ? Strings.tipSend : Strings.tipStop
        bar.button.setAccessibilityLabel(bar.button.toolTip)
    }

    // MARK: Writing

    private func append(_ text: String, _ style: Style) {
        guard let storage = transcript.textStorage else { return }
        let atEnd = transcript.visibleRect.maxY >= transcript.bounds.maxY - 4
        storage.append(NSAttributedString(string: text, attributes: attributes(style)))
        transcript.needsDisplay = true
        if atEnd { transcript.scrollToEndOfDocument(nil) }
    }

    private func attributes(_ style: Style) -> [NSAttributedString.Key: Any] {
        let size: CGFloat = onIsland ? 13 : 14
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        // The island is dark whatever the system's appearance is.
        let strong = onIsland ? NSColor(white: 1, alpha: 0.92) : NSColor.labelColor
        let soft = onIsland ? NSColor(white: 1, alpha: 0.55) : NSColor.secondaryLabelColor
        switch style {
        case .question:
            return [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: soft, .paragraphStyle: paragraph]
        case .answer:
            return [.font: NSFont.systemFont(ofSize: size), .foregroundColor: strong, .paragraphStyle: paragraph]
        case .notice:
            return [.font: NSFont.systemFont(ofSize: size - 1), .foregroundColor: soft, .paragraphStyle: paragraph]
        }
    }
}
