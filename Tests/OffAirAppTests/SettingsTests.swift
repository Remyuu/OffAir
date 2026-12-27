import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// Settings tests use in-memory keys and a simulated network transport.

/// Stands in for the network when the settings check a key.
private final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { sent } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { sent.append(request) }
        return HTTPReply(status: 200, body: Data(#"{"data":[{"id":"gpt-6-luna"},{"id":"gpt-6.2-sol"},{"id":"gpt-image-2"}]}"#.utf8))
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
@Test func settingsStoreAKeyAndNeverShowIt() async throws {
    NSApplication.shared.appearance = NSAppearance(named: .aqua)
    let secrets = InMemorySecretStore([AnthropicProvider.keyAccount: "old-key"])
    let transport = StubTransport()
    let service = scratchService()
    service.settings.providerID = AnthropicProvider.providerID
    service.addAPIProviders(secrets: secrets, transport: transport)
    #expect(service.providers.map(\.name) == ["OpenAI API"])
    #expect(service.current?.id == OpenAIProvider.providerID)

    let frame = NSRect(origin: NSPoint(x: 200, y: 200), size: SettingsTool.manifest.window.defaultSize)
    let pane = PaneController(manifest: SettingsTool.manifest, frame: frame, ai: service) {
        SettingsTool(context: $0, service: service)
    }
    prepare(pane)
    defer { pane.pane.window.orderOut(nil) }
    let settings = try #require(pane.tool as? SettingsTool)
    pane.pane.refreshStatus()
    #expect(pane.pane.isProtected)
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing, "according to the window server")

    await wait { settings.state.stringValue == Strings.keyMissing }
    #expect(settings.state.stringValue == Strings.keyMissing)
    #expect(settings.remove.isHidden)
    #expect(!settings.check.isEnabled)
    let model = settings.model
    #expect(model.itemArray.compactMap { $0.representedObject as? String } == OpenAIProvider.suggestedModels)
    #expect(model.selectedItem?.representedObject as? String == OpenAIProvider.defaultModel)
    try snapshot(pane.pane.window.contentView?.superview, "settings-empty")

    // Return stores the key and empties the field. From then on no view holds it.
    settings.keyField.stringValue = "  sk-key-for-tests \n"
    try press(settings.keyField)
    #expect(try secrets.secret(for: OpenAIProvider.keyAccount) == "sk-key-for-tests")
    #expect(settings.keyField.stringValue.isEmpty)
    await wait { settings.state.stringValue == Strings.keyStored }
    #expect(settings.state.stringValue == Strings.keyStored)
    #expect(!settings.remove.isHidden)
    let shown = texts(in: try #require(pane.pane.window.contentView))
    #expect(!shown.contains { $0.contains("key-for-tests") })
    #expect(UserDefaults.standard.dictionaryRepresentation().values.allSatisfy { !"\($0)".contains("key-for-tests") })
    for invalid in ["sk-ant-wrong-service", "another-key", "sk-two words"] {
        settings.keyField.stringValue = invalid
        try press(settings.save)
        #expect(settings.result.stringValue == Strings.keyFormat)
        #expect(settings.keyField.stringValue.isEmpty)
        #expect(try secrets.secret(for: OpenAIProvider.keyAccount) == "sk-key-for-tests")
    }

    #expect(transport.requests.isEmpty)
    try press(settings.check)
    await wait { settings.check.isEnabled }
    #expect(transport.requests.first?.url?.absoluteString == "https://api.openai.com/v1/models")
    #expect(transport.requests.first?.value(forHTTPHeaderField: "authorization") == "Bearer sk-key-for-tests")
    #expect(settings.result.stringValue == Strings.modelNotListed)
    #expect(service.current?.model == OpenAIProvider.defaultModel, "checking never switches models")
    #expect(model.itemArray.filter(\.isEnabled).compactMap { $0.representedObject as? String } == ["gpt-6.2-sol", "gpt-6-luna"])
    pane.pane.window.setFrame(NSRect(origin: frame.origin, size: SettingsTool.manifest.window.minimumSize), display: true)
    settle(0.1)
    #expect(pane.pane.window.frame.width == SettingsTool.manifest.window.minimumSize.width)
    #expect(model.visibleRect.contains(model.bounds) && model.bounds.width > 0)
    #expect(settings.remove.visibleRect.contains(settings.remove.bounds))
    try snapshot(pane.pane.window.contentView?.superview, "settings-unlisted")
    pane.pane.window.setFrame(frame, display: true)

    model.selectItem(at: model.indexOfItem(withRepresentedObject: "gpt-6-luna"))
    model.onChange?()
    #expect(service.settings.model(for: OpenAIProvider.providerID) == "gpt-6-luna")
    #expect(ToolAI(service: service, manifest: SolveTool.manifest).destination?.model == "gpt-6-luna")
    #expect(settings.result.stringValue == Strings.keyAccepted(2))
    settle()
    try snapshot(pane.pane.window.contentView?.superview, "settings")

    try press(settings.remove)
    #expect(try secrets.secret(for: OpenAIProvider.keyAccount) == nil)
    #expect(try secrets.secret(for: AnthropicProvider.keyAccount) == "old-key")
    await wait { settings.state.stringValue == Strings.keyMissing }
    #expect(settings.state.stringValue == Strings.keyMissing)
    #expect(settings.remove.isHidden)
    #expect(settings.result.stringValue.isEmpty)
    #expect(model.itemArray.filter(\.isEnabled).compactMap { $0.representedObject as? String } == OpenAIProvider.suggestedModels)
    for id in OpenAIProvider.suggestedModels {
        model.selectItem(at: model.indexOfItem(withRepresentedObject: id))
        model.onChange?()
        #expect(service.current?.model == id)
    }
    model.selectItem(at: model.indexOfItem(withRepresentedObject: OpenAIProvider.defaultModel))
    model.onChange?()
    #expect(service.settings.model(for: OpenAIProvider.providerID) == nil)
    #expect(transport.requests.count == 1)
}

@MainActor
@Test func settingsShareOneGPTWithTheWorkspace() async throws {
    let suite = "offair-workspace-gpt-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let service = AIService(settings: AISettings(defaults: defaults))
    let transport = StubTransport()
    service.addAPIProviders(secrets: InMemorySecretStore([OpenAIProvider.keyAccount: "sk-key-for-tests"]), transport: transport)
    let registry = ToolRegistry()
    try registry.register(SolveTool.self)
    let catalog = PluginCatalog(registry: registry, defaults: defaults)
    let workspace = Workspace(catalog: catalog, ai: service, frame: NSRect(origin: NSPoint(x: 180, y: 140), size: Workspace.defaultSize))
    let host = workspace.pane
    prepare(host)
    host.activateTool()
    defer { host.pane.close() }
    try #require(workspace.show(.settings))
    let settings = try #require(host.tool as? SettingsTool)
    await wait { settings.check.isEnabled }
    #expect(settings.model.isEnabled)
    settings.model.selectItem(at: settings.model.indexOfItem(withRepresentedObject: "gpt-6.2-sol"))
    settings.model.onChange?()
    settle(0.1)
    try snapshot(host.pane.window.contentView?.superview, "settings-workspace-gpt")
    try #require(workspace.show(.tool(SolveTool.manifest.id)))
    let workbench = try #require(host.tool as? SolveTool)
    #expect(workbench.modelControl.selectedItem?.representedObject as? String == "gpt-6.2-sol")
    #expect(ToolAI(service: service, manifest: SolveTool.manifest).destination?.model == "gpt-6.2-sol")
    #expect(AISettings(defaults: defaults).model(for: OpenAIProvider.providerID) == "gpt-6.2-sol")
    #expect(transport.requests.isEmpty)
}
