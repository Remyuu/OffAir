import AppKit
import OffAir
import OffAirKit
import Testing

// The code shown in docs/TOOLS.md, docs/AI.md and the README, kept here so that it keeps compiling.

@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "countdown",
        name: ["en": "Countdown", "zh-Hans": "倒计时", "ja": "カウントダウン"],
        symbol: "timer")

    private let label = NSTextField(labelWithString: "")
    private let end = Date().addingTimeInterval(25 * 60)
    private var timer: Timer?

    init(context: ToolContext) {}

    func makeView() -> NSView { label }

    // In front: the island is open and shows this tool, or its window is on screen.
    func activate() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tick()
    }

    // Not in front any more: stop working.
    func deactivate() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let left = max(0, Int(end.timeIntervalSinceNow))
        label.stringValue = String(format: "%d:%02d", left / 60, left % 60)
    }
}

/// A place for a tool that is no island and no window.
@MainActor
private final class StandInSurface: ToolSurface {
    let placement = ToolPlacement.window
    let status = OffAirStatus(isRequested: true)
    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        completion(.cancel)
    }
}

@MainActor
@Test func theToolFromTheDocumentationRegistersAndRuns() throws {
    let registry = ToolRegistry()
    try registry.register(CountdownTool.self)
    let type = try #require(registry.tool(id: "countdown"))

    // What a host does with a tool: create it, take its view, and tell it when it is in front.
    let tool = type.init(context: ToolContext(settings: ToolSettings(toolID: type.manifest.id), surface: StandInSurface()))
    let label = try #require(tool.makeView() as? NSTextField)
    #expect(label.stringValue.isEmpty, "a tool does nothing until it is in front")
    tool.activate()
    #expect(["25:00", "24:59"].contains(label.stringValue))
    tool.deactivate()
    #expect(tool.preferredFirstResponder == nil)
    #expect(tool.menuItems().isEmpty)
}

// The code shown in docs/AI.md.

@MainActor
final class RewordTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "reword",
        name: ["en": "Reword", "zh-Hans": "改写", "ja": "言い換え"],
        symbol: "text.quote",
        needs: [.aiAnswer, .network])

    let output = OffAirTextView.makeScrollable()
    private let context: ToolContext
    private var answering: Task<Void, Never>?

    init(context: ToolContext) {
        self.context = context
    }

    func makeView() -> NSView { output.scrollView }

    func reword(_ text: String) {
        answering?.cancel()
        output.textView.string = ""
        let stream = context.ai.respond(AIRequest(instructions: "Say this more simply.", prompt: text, preference: .fast))
        answering = Task { [weak self] in
            do {
                for try await event in stream {
                    switch event {
                    case .text(let piece):
                        self?.output.textView.string += piece
                    case .finished(let finish):
                        // What a service wrote before it declined is not an answer.
                        if case .refused = finish.reason { self?.output.textView.string = "" }
                    }
                }
            } catch {
                self?.output.textView.string = "\(error)"
            }
        }
    }
}

/// Answers with the question itself, a word at a time. For trying a tool without a key.
struct EchoProvider: AIProvider {
    let id = "echo"
    let name = "Echo"
    let supports: Set<AIFeature> = [.text, .streaming]
    let model = "echo-1"

    func status() async -> ProviderStatus { .ready }
    func verify() async throws {}

    func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let words = (request.messages.last?.text ?? "").split(separator: " ")
        return AsyncThrowingStream { continuation in
            for (index, word) in words.enumerated() {
                continuation.yield(.text((index == 0 ? "" : " ") + word))
            }
            continuation.yield(.finished(AIFinish(reason: .complete, model: "echo-1")))
            continuation.finish()
        }
    }
}

@MainActor
@Test func theToolFromTheDocumentationAsksAModel() async throws {
    let service = AIService(settings: AISettings(defaults: try #require(UserDefaults(suiteName: "offair-tests-" + UUID().uuidString))))
    service.add(EchoProvider())
    #expect(service.current?.name == "Echo")

    let tool = RewordTool(context: ToolContext(settings: ToolSettings(toolID: "reword"), surface: StandInSurface(),
                                               ai: ToolAI(service: service, manifest: RewordTool.manifest)))
    _ = tool.makeView()
    tool.reword("One two three")
    for _ in 0..<200 where tool.output.textView.string != "One two three" {
        try await Task.sleep(nanoseconds: 25_000_000)
    }
    #expect(tool.output.textView.string == "One two three")

    // The countdown declares no model, so it gets no answer.
    let undeclared = ToolAI(service: service, manifest: CountdownTool.manifest)
    await #expect(throws: AIError.notDeclared(tool: "countdown")) {
        for try await _ in undeclared.respond(AIRequest(prompt: "Hello")) {}
    }
}
