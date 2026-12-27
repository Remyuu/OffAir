import AppKit
import OffAir

/// What a tool is given when it is created.
public struct ToolContext {
    /// The tool's own settings.
    public let settings: ToolSettings
    /// The island or the window the tool is shown in.
    public let surface: ToolSurface
    /// The models the user has set up, for a tool that declared that it uses one.
    public let ai: ToolAI
    /// Available to tools declaring screenCapture when the host provides a region picker.
    public let screen: ScreenRegionSource?

    public init(settings: ToolSettings, surface: ToolSurface, ai: ToolAI = .none, screen: ScreenRegionSource? = nil) {
        self.settings = settings
        self.surface = surface
        self.ai = ai
        self.screen = screen
    }
}

/// Where a tool is shown.
public enum ToolPlacement: Sendable {
    /// In the island: small, always dark, and without a toolbar.
    case island
    /// In a window of its own, in the system's appearance, with a toolbar.
    case window
}

/// The island or the window a tool is shown in, as far as the tool is concerned.
@MainActor
public protocol ToolSurface: AnyObject {
    var placement: ToolPlacement { get }

    /// Whether the tool's content is hidden from screen sharing right now, as checked against the window server.
    var status: OffAirStatus { get }

    /// Shows an open or save panel for the tool.
    ///
    /// The host keeps the panel out of screen sharing and brings the app forward for it.
    /// In a window the panel is a sheet; on the island, which has no title bar to hang a sheet from, it stands alone.
    func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void)
}
