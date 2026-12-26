import AppKit
import OffAir
import OffAirKit
import Testing

// The code shown in docs/TOOLS.md and in the README, kept here so that it keeps compiling.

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
