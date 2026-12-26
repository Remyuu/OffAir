import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// The chat and the settings, with a provider that answers from a script and keys that are kept in memory.
// Nothing here goes to the network or to the keychain.
//
// Set OFFAIR_SNAPSHOT_DIR to a folder to get a PNG of the chat and of the settings.

private let notched = IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                     notch: NSRect(x: 663.5, y: 950, width: 185, height: 32))

/// Answers every request the way its script says, and keeps the requests.
private final class ScriptedProvider: AIProvider, @unchecked Sendable {
    enum Script {
        /// The pieces of an answer, and how it ends.
        case answer([String], AIFinish.Reason)
        case failure(AIError)
        /// Says this much and then nothing more, like a service that is still writing.
        case hanging([String])
    }

    let id = "scripted"
    let name = "Scripted Service"
    let supports: Set<AIFeature> = [.text, .streaming]
    let model = "model-for-tests"

    private let lock = NSLock()
    private var script: Script
    private var seen: [AIRequest] = []

    init(_ script: Script) {
        self.script = script
    }

    var requests: [AIRequest] { lock.withLock { seen } }

    func play(_ next: Script) {
        lock.withLock { script = next }
    }

    func status() async -> ProviderStatus { .ready }
    func verify() async throws {}

    func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let script = lock.withLock { () -> Script in
            seen.append(request)
            return self.script
        }
        return AsyncThrowingStream { continuation in
            switch script {
            case .answer(let pieces, let reason):
                pieces.forEach { continuation.yield(.text($0)) }
                continuation.yield(.finished(AIFinish(reason: reason, model: "model-for-tests")))
                continuation.finish()
            case .failure(let error):
                continuation.finish(throwing: error)
            case .hanging(let pieces):
                pieces.forEach { continuation.yield(.text($0)) }
            }
        }
    }
}

/// Stands in for the network when the settings check a key.
private final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { sent } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { sent.append(request) }
        return HTTPReply(status: 200, body: Data("{\"data\":[]}".utf8))
    }
}

@MainActor
private func settle(_ seconds: TimeInterval = 0.3) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Lets what is waiting on the main actor run until a condition holds, for five seconds at most.
@MainActor
private func wait(until done: @MainActor () -> Bool) async {
    for _ in 0..<200 where !done() {
        try? await Task.sleep(nanoseconds: 25_000_000)
    }
}

@MainActor
private func scratchService() -> AIService {
    AIService(settings: AISettings(defaults: UserDefaults(suiteName: "offair-tests-" + UUID().uuidString)!))
}

/// The windows of these tests are fully transparent and ignore the mouse, so nothing shows up on screen.
@MainActor
private func prepare(_ pane: PaneController) {
    pane.pane.window.alphaValue = 0
    pane.pane.window.ignoresMouseEvents = true
    pane.pane.window.orderFrontRegardless()
    settle()
}

@MainActor
private func makeChat(_ provider: ScriptedProvider) throws -> (pane: PaneController, chat: ChatTool) {
    NSApplication.shared.appearance = NSAppearance(named: .aqua)
    let service = scratchService()
    service.add(provider)
    let pane = PaneController(tool: ChatTool.self, frame: NSRect(x: 200, y: 200, width: 460, height: 420), ai: service)
    prepare(pane)
    return (pane, try #require(pane.tool as? ChatTool))
}

/// Types a question and presses Return.
@MainActor
private func ask(_ chat: ChatTool, _ question: String) throws {
    chat.bar.field.stringValue = question
    #expect(NSApp.sendAction(try #require(chat.bar.field.action), to: chat.bar.field.target, from: chat.bar.field))
}

@MainActor
private func press(_ control: NSControl) throws {
    #expect(NSApp.sendAction(try #require(control.action), to: control.target, from: control))
}

@MainActor
private func snapshot(_ view: NSView?, _ name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFAIR_SNAPSHOT_DIR"], !dir.isEmpty else { return }
    let view = try #require(view)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
}

@MainActor
private func texts(in view: NSView) -> [String] {
    var found: [String] = []
    if let field = view as? NSTextField { found.append(field.stringValue) }
    if let text = view as? NSTextView { found.append(text.string) }
    return found + view.subviews.flatMap { texts(in: $0) }
}

@MainActor
@Test func chatWritesTheAnswerAndRemembersTheConversation() async throws {
    let provider = ScriptedProvider(.answer(["Four", " is the answer."], .complete))
    let (pane, chat) = try makeChat(provider)
    defer { pane.pane.window.orderOut(nil) }
    #expect(chat.transcript.string.isEmpty)
    #expect(chat.transcript.placeholder == Strings.chatEmpty(service: "Scripted Service", model: "model-for-tests"),
            "before the first question, the window says where a question goes")
    try snapshot(pane.pane.window.contentView?.superview, "chat-empty")

    try ask(chat, "  What is two and two?  ")
    #expect(chat.isAnswering)
    #expect(chat.bar.field.stringValue.isEmpty)
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string == "What is two and two?\nFour is the answer.\n")
    #expect(chat.messages == [.user("What is two and two?"), .assistant("Four is the answer.")])
    #expect(provider.requests.count == 1)
    #expect(provider.requests.first?.instructions == ChatTool.instructions)
    #expect(provider.requests.first?.messages == [.user("What is two and two?")])

    // The next question carries what was said before.
    provider.play(.answer(["Six."], .complete))
    try ask(chat, "And three and three?")
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string == "What is two and two?\nFour is the answer.\n\nAnd three and three?\nSix.\n")
    #expect(provider.requests.last?.messages == [
        .user("What is two and two?"), .assistant("Four is the answer."), .user("And three and three?"),
    ])
    settle()
    try snapshot(pane.pane.window.contentView?.superview, "chat-answered")

    // Nothing is sent for an empty line.
    try ask(chat, "   ")
    #expect(!chat.isAnswering)
    #expect(provider.requests.count == 2)

    // The window's title does not repeat the conversation.
    #expect(pane.pane.window.title == Strings.appName)

    // The tool's one command starts over.
    let startOver = try #require(chat.menuItems().first)
    #expect(startOver.title == Strings.newConversation)
    #expect(NSApp.sendAction(try #require(startOver.action), to: startOver.target, from: startOver))
    #expect(chat.messages.isEmpty)
    #expect(chat.transcript.string.isEmpty)
}

@MainActor
@Test func chatDropsWhatIsNotAnAnswer() async throws {
    let provider = ScriptedProvider(.answer(["To do that, first"], .refused(category: "cyber")))
    let (pane, chat) = try makeChat(provider)
    defer { pane.pane.window.orderOut(nil) }

    // A service that declines has not answered, whatever it wrote before it declined.
    try ask(chat, "How do I do that?")
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string == "How do I do that?\n" + Strings.chatRefused + "\n")
    #expect(chat.messages.isEmpty)

    // A failure says what went wrong and gives the question back.
    provider.play(.failure(.missingKey(provider: "scripted")))
    try ask(chat, "Are you there?")
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string.hasSuffix("\nAre you there?\n" + Strings.chatNoKey + "\n"))
    #expect(chat.bar.field.stringValue == "Are you there?")
    #expect(chat.messages.isEmpty)
    #expect(Strings.describe(AIError.rateLimited("Slow down.")).hasSuffix(" Slow down."), "what the service says is passed on")

    // An answer that hit the length limit is kept, and marked.
    provider.play(.answer(["Once upon"], .lengthLimit))
    try ask(chat, "Tell me a story.")
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string.hasSuffix("\nTell me a story.\nOnce upon\n" + Strings.chatCutOff + "\n"))
    #expect(chat.messages == [.user("Tell me a story."), .assistant("Once upon")])
}

@MainActor
@Test func chatCanBeStopped() async throws {
    let provider = ScriptedProvider(.hanging(["Let me think"]))
    let (pane, chat) = try makeChat(provider)
    defer { pane.pane.window.orderOut(nil) }

    try ask(chat, "What is the meaning of it all?")
    await wait { chat.transcript.string.hasSuffix("Let me think") }
    #expect(chat.isAnswering)
    #expect(chat.bar.button.symbolName == "stop.circle.fill")
    // While an answer is on its way, Return does not send another question.
    try ask(chat, "Hello?")
    #expect(provider.requests.count == 1)

    try press(chat.bar.button)
    await wait { !chat.isAnswering }
    #expect(!chat.isAnswering)
    #expect(chat.bar.button.symbolName == "arrow.up.circle.fill")
    #expect(chat.messages == [.user("What is the meaning of it all?"), .assistant("Let me think")], "what had arrived stays")

    // Starting over drops an answer that is still on its way.
    chat.bar.field.stringValue = ""
    try ask(chat, "And now?")
    await wait { chat.transcript.string.hasSuffix("Let me think") && chat.isAnswering }
    chat.clearConversation()
    #expect(!chat.isAnswering)
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(chat.transcript.string.isEmpty)
    #expect(chat.messages.isEmpty)
}

@MainActor
@Test func chatLivesInTheIslandAndStaysHidden() async throws {
    _ = NSApplication.shared
    #expect(BuiltInTools.registry.tool(id: "chat") != nil, "the app comes with it")
    #expect(ChatTool.manifest.surface == .hidden)
    #expect(ChatTool.manifest.needs == [.aiAnswer, .network], "it answers what is typed in. It takes in nothing from the screen")

    let registry = ToolRegistry()
    try registry.register(NoteTool.self)
    try registry.register(WebTool.self)
    try registry.register(ChatTool.self)
    let provider = ScriptedProvider(.answer(["The island is the black shape around the camera."], .complete))
    let service = scratchService()
    service.add(provider)
    let island = IslandController(geometry: notched, registry: registry, ai: service)
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    defer { island.pane.window.orderOut(nil) }
    settle()
    #expect(island.tools.map(\.id) == ["note", "web", "chat"])

    // The pictures in the README: the island with the three tools the app comes with.
    try snapshot(island.pane.window.contentView, "island-closed-three")
    island.setPinned(true)
    settle()
    island.setText("Talking points\n\n1. Q3 numbers are not final\n2. Do not mention the launch date\n3. Ask Dana about the contract", fontSize: nil)
    settle()
    try snapshot(island.pane.window.contentView, "island-open-three")

    island.setProtected(false)
    settle()
    island.setText("Do not mention the launch date", fontSize: nil)
    settle()
    try snapshot(island.pane.window.contentView, "island-open-visible-three")
    island.setProtected(true)
    settle()

    island.setDetailsShown(true)
    settle()
    try snapshot(island.pane.window.contentView, "island-open-details-three")
    island.setDetailsShown(false)
    settle()

    island.showTool("chat")
    island.setPinned(true)
    settle(0.6)
    let chat = try #require(island.tool("chat") as? ChatTool)
    island.pane.refreshStatus()
    #expect(island.pane.status.level == .hidden)
    #expect(island.pane.window.isHiddenFromScreenSharing, "according to the window server")
    try snapshot(island.pane.window.contentView, "island-open-chat-empty")

    try ask(chat, "What is the island?")
    await wait { !chat.isAnswering }
    #expect(chat.transcript.string == "What is the island?\nThe island is the black shape around the camera.\n")
    settle()
    try snapshot(island.pane.window.contentView, "island-open-chat")

    // An answer that is on its way when the island closes still arrives. Nothing new is asked.
    provider.play(.hanging(["Still"]))
    try ask(chat, "Are you still there?")
    await wait { chat.transcript.string.hasSuffix("Still") }
    island.setPinned(false)
    island.setExpanded(false, animated: false)
    #expect(chat.isAnswering)
    #expect(provider.requests.count == 2)
    chat.stop()
    await wait { !chat.isAnswering }
}

@MainActor
@Test func onlyAToolThatDeclaredItGetsAnAnswer() async throws {
    let provider = ScriptedProvider(.answer(["Yes."], .complete))
    let service = scratchService()
    service.add(provider)

    let undeclared = ToolAI(service: service, manifest: NoteTool.manifest)
    #expect(!undeclared.isDeclared)
    #expect(undeclared.destination?.service == nil)
    await #expect(throws: AIError.notDeclared(tool: "note")) {
        for try await _ in undeclared.respond(AIRequest(prompt: "Hello")) {}
    }
    #expect(provider.requests.isEmpty)

    let declared = ToolAI(service: service, manifest: ChatTool.manifest)
    #expect(declared.isDeclared)
    #expect(declared.destination?.service == "Scripted Service")
    #expect(await declared.status() == .ready)
    var text = ""
    for try await event in declared.respond(AIRequest(prompt: "Hello")) {
        if case .text(let piece) = event { text += piece }
    }
    #expect(text == "Yes.")

    // A host without services, and a context that was given none.
    await #expect(throws: AIError.noProvider) {
        for try await _ in ToolAI(service: nil, manifest: ChatTool.manifest).respond(AIRequest(prompt: "Hello")) {}
    }
    await #expect(throws: AIError.notDeclared(tool: "")) {
        for try await _ in ToolAI.none.respond(AIRequest(prompt: "Hello")) {}
    }
}

@MainActor
@Test func settingsStoreAKeyAndNeverShowIt() async throws {
    NSApplication.shared.appearance = NSAppearance(named: .aqua)
    let secrets = InMemorySecretStore()
    let transport = StubTransport()
    let service = scratchService()
    service.addAPIProviders(secrets: secrets, transport: transport)
    #expect(service.providers.map(\.name) == ["Claude API", "OpenAI API"])

    let pane = PaneController(manifest: SettingsTool.manifest, frame: NSRect(x: 200, y: 200, width: 500, height: 470), ai: service) {
        SettingsTool(context: $0, service: service)
    }
    prepare(pane)
    defer { pane.pane.window.orderOut(nil) }
    let settings = try #require(pane.tool as? SettingsTool)
    let claude = try #require(settings.sections[AnthropicProvider.providerID])
    let openAI = try #require(settings.sections[OpenAIProvider.providerID])

    // The window where keys are typed is hidden from screen sharing like any other.
    pane.pane.refreshStatus()
    #expect(pane.canHide)
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing, "according to the window server")

    await wait { claude.state.stringValue == Strings.keyMissing && openAI.state.stringValue == Strings.keyMissing }
    #expect(claude.state.stringValue == Strings.keyMissing)
    #expect(openAI.state.stringValue == Strings.keyMissing)
    #expect(claude.remove.isHidden)
    #expect(!claude.check.isEnabled)
    #expect(claude.model.stringValue == "claude-opus-5-6")
    #expect(openAI.model.stringValue == "gpt-6.3-astra")
    try snapshot(pane.pane.window.contentView?.superview, "settings-empty")

    // Return stores the key and empties the field. From then on no view holds it.
    claude.keyField.stringValue = "  key-for-tests \n"
    try press(claude.keyField)
    #expect(try secrets.secret(for: AnthropicProvider.keyAccount) == "key-for-tests")
    #expect(try secrets.secret(for: OpenAIProvider.keyAccount) == nil)
    #expect(claude.keyField.stringValue.isEmpty)
    await wait { claude.state.stringValue == Strings.keyStored }
    #expect(claude.state.stringValue == Strings.keyStored)
    #expect(!claude.remove.isHidden)
    #expect(openAI.state.stringValue == Strings.keyMissing, "the other service's key is its own")
    let shown = texts(in: try #require(pane.pane.window.contentView))
    #expect(!shown.contains { $0.contains("key-for-tests") })
    #expect(UserDefaults.standard.dictionaryRepresentation().values.allSatisfy { !"\($0)".contains("key-for-tests") },
            "a key is not a setting")

    // The check asks the service, with the key in its header.
    try press(claude.check)
    await wait { claude.result.stringValue == Strings.keyAccepted }
    #expect(claude.result.stringValue == Strings.keyAccepted)
    #expect(transport.requests.first?.url?.absoluteString == "https://api.anthropic.com/v1/models")
    #expect(transport.requests.first?.value(forHTTPHeaderField: "x-api-key") == "key-for-tests")
    settle()
    try snapshot(pane.pane.window.contentView?.superview, "settings")

    // Another model, and back to the default, which is not written down.
    claude.model.stringValue = "claude-haiku-5-5"
    try press(claude.model)
    #expect(service.settings.model(for: AnthropicProvider.providerID) == "claude-haiku-5-5")
    #expect(service.provider(id: AnthropicProvider.providerID)?.model == "claude-haiku-5-5")
    claude.model.stringValue = "claude-opus-5-6"
    try press(claude.model)
    #expect(service.settings.model(for: AnthropicProvider.providerID) == nil)
    claude.model.stringValue = ""
    try press(claude.model)
    #expect(claude.model.stringValue == "claude-opus-5-6", "an empty name means the default")

    // Which service the tools ask.
    #expect(service.current?.id == AnthropicProvider.providerID)
    settings.chooser.selectItem(at: 1)
    try press(settings.chooser)
    #expect(service.current?.id == OpenAIProvider.providerID)
    #expect(service.settings.providerID == OpenAIProvider.providerID)

    try press(claude.remove)
    #expect(try secrets.secret(for: AnthropicProvider.keyAccount) == nil)
    await wait { claude.state.stringValue == Strings.keyMissing }
    #expect(claude.state.stringValue == Strings.keyMissing)
    #expect(claude.remove.isHidden)
}
