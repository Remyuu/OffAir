import OffAirKit

/// The tools that come with the app.
@MainActor
enum BuiltInTools {
    /// The shared registry, with the app's own tools in it. To add a tool to the app, add its type to this list.
    static let registry: ToolRegistry = {
        let registry = ToolRegistry.shared
        let tools: [OffAirTool.Type] = [NoteTool.self, WebTool.self, ChatTool.self, SolveTool.self,
                                         VoiceTool.self, InterviewTool.self, UsageTool.self]
        for tool in tools {
            do {
                try registry.register(tool)
            } catch {
                assertionFailure("\(error)")
            }
        }
        return registry
    }()
}
