import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// The island and the windows as hosts of tools. The tools here are written against OffAirKit alone,
// the way a tool from outside the app is.

private let notched = IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                     notch: NSRect(x: 663.5, y: 950, width: 185, height: 32))

@MainActor
private func settle(_ seconds: TimeInterval = 0.3) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Writes down what its host tells it.
@MainActor
private final class ProbeTool: NSObject, OffAirTool {
    static let manifest = ToolManifest(id: "probe", name: ["en": "Probe"], symbol: "waveform")

    let context: ToolContext
    private(set) var events: [String] = []
    private(set) var ranCommand = false

    init(context: ToolContext) {
        self.context = context
        super.init()
    }

    func makeView() -> NSView { NSView() }
    func activate() { events.append("activate") }
    func deactivate() { events.append("deactivate") }

    func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: "Probe", action: #selector(runCommand), keyEquivalent: "j")
        item.target = self
        return [item]
    }

    @objc private func runCommand() { ranCommand = true }
}

/// A third-party tool that needs a standalone window.
@MainActor
private final class OpenTool: OffAirTool {
    static let manifest = ToolManifest(id: "open", name: ["en": "Open"], symbol: "eye", surface: .windowOnly, needs: [.screenCapture, .aiAnswer])
    init(context: ToolContext) {}
    func makeView() -> NSView { NSView() }
}

@MainActor
private func makeIsland(_ registry: ToolRegistry) -> IslandController {
    _ = NSApplication.shared
    let island = IslandController(geometry: notched, registry: registry)
    // Wherever the real pointer is, for these tests it is not on the island.
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    settle()
    return island
}

@MainActor
@Test func theAppComesWithANoteAndAWebPage() {
    let ids = BuiltInTools.registry.tools.map { $0.manifest.id }
    #expect(Array(ids.prefix(3)) == ["note", "web", "solve"])
    #expect(!ids.contains("chat"))
    #expect(NoteTool.manifest.surface == .hidden)
    #expect(WebTool.manifest.needs == [.network])
}

@MainActor
@Test func islandHoldsTheToolsOfItsRegistry() throws {
    let registry = ToolRegistry()
    try registry.register(NoteTool.self)
    try registry.register(ProbeTool.self)
    try registry.register(WebTool.self)
    try registry.register(OpenTool.self)
    let island = makeIsland(registry)
    defer { island.pane.window.orderOut(nil) }

    #expect(island.tools.map(\.id) == ["note", "probe", "web"], "a window-only tool is not offered in the island")
    #expect(island.currentToolID == "note", "the first tool is the one in front")
    #expect(island.tool("probe") == nil, "a tool is made when it is first shown")

    island.showTool("probe")
    let probe = try #require(island.tool("probe") as? ProbeTool)
    #expect(island.currentToolID == "probe")
    #expect(probe.context.surface.placement == .island)
    #expect(probe.context.settings.toolID == "probe")
    #expect(probe.events.isEmpty, "the island is closed, so the tool is not in front yet")
    island.pane.refreshStatus()
    #expect(probe.context.surface.status == island.pane.status)

    // In front means: the island is open and shows the tool.
    island.setPinned(true)
    settle()
    #expect(probe.events == ["activate"])
    island.showTool("note")
    #expect(probe.events == ["activate", "deactivate"])
    island.showTool("probe")
    island.showTool("probe")
    #expect(probe.events == ["activate", "deactivate", "activate"])
    island.setPinned(false)
    island.setExpanded(false, animated: false)
    #expect(probe.events == ["activate", "deactivate", "activate", "deactivate"])

    // Text finds the tool that takes text.
    island.setText("Talking points", fontSize: nil)
    #expect(island.currentToolID == "note")
    #expect(island.textView?.string == "Talking points")
    island.showTool("probe")
    island.appendText(" and more")
    #expect(island.currentToolID == "probe", "adding to the note does not bring it to the front")
    #expect(island.textView?.string == "Talking points and more")
    #expect(island.webView == nil, "the web page was never shown, so it was never made")
}

@MainActor
@Test func standaloneToolsStartProtectedAndCanBeProtectedAgain() {
    _ = NSApplication.shared
    let pane = PaneController(tool: OpenTool.self, frame: NSRect(x: 200, y: 200, width: 480, height: 340))
    pane.pane.window.alphaValue = 0
    pane.pane.window.ignoresMouseEvents = true
    pane.pane.window.orderFrontRegardless()
    defer { pane.pane.window.orderOut(nil) }
    settle()
    pane.pane.refreshStatus()
    #expect(pane.pane.isProtected)
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing)

    pane.setProtected(false)
    settle()
    #expect(!pane.pane.isProtected)
    pane.setProtected(true)
    settle()
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing)
}

@MainActor
@Test func commandsOfTheToolInFrontAnswerTheirShortcuts() throws {
    _ = NSApplication.shared
    let surface = HostSurface(placement: .window)
    let probe = ProbeTool(context: ToolContext(settings: ToolSettings(toolID: "probe"), surface: surface))
    var inFront: OffAirTool?
    let commands = ToolCommandMenu()
    commands.currentTool = { inFront }

    // The menu sits in a main menu that is never opened, as it does in the app.
    let main = NSMenu()
    let holder = NSMenuItem()
    holder.submenu = commands.menu
    main.addItem(holder)

    let commandJ = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                                                 characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38))
    #expect(!main.performKeyEquivalent(with: commandJ), "no tool in front, no command")
    inFront = probe
    #expect(main.performKeyEquivalent(with: commandJ))
    #expect(probe.ranCommand)
}
