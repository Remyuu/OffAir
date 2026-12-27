import AppKit

/// A tool: one thing an OffAir host can show, such as a note, a web page or live captions.
///
/// A host is the island or a window. It creates a tool the first time the tool is shown and keeps it
/// for as long as the island or the window lives. The rules a tool follows:
///
/// 1. **The window belongs to the host.** A tool hands over a view. It does not create windows, panels or
///    popovers of its own, because the host is what keeps a window out of screen sharing.
///    A file panel is shown through `ToolSurface.present(_:completion:)`.
/// 2. **What the tool needs is declared up front**, in its manifest, before any of it runs.
/// 3. **A tool works only while it is in front.** It starts in `activate()` and stops in `deactivate()`.
///    An answer the user asked a model for may arrive after that. Nothing new is captured or asked.
/// 4. **Content does not leak.** Text goes into `OffAirTextView` and web pages into `OffAirWebView`,
///    and nothing of the content goes into a window title, a tooltip or a notification.
/// 5. **Registration is one line**: `try ToolRegistry.shared.register(MyTool.self)`.
///
/// Only `manifest`, `init(context:)` and `makeView()` have to be written. The rest has defaults that do nothing.
@MainActor
public protocol OffAirTool: AnyObject {
    /// What the tool is and what it needs. Read before the tool is created.
    static var manifest: ToolManifest { get }

    init(context: ToolContext)

    /// The tool's content. The host calls this once and places the view in the island or in a window.
    func makeView() -> NSView

    /// The tool came to the front: the island opened with this tool showing, the user switched to it, or its window was shown.
    func activate()

    /// The tool left the front: the island closed, the user switched to another tool, or its window went away.
    /// Stop capturing here, and start no new request. An answer that is on its way may finish.
    func deactivate()

    /// The view that gets the keyboard when the user clicks into the tool or switches to it.
    var preferredFirstResponder: NSView? { get }

    /// Keep the island open while a user-initiated operation is in progress.
    var keepsIslandOpen: Bool { get }

    /// Commands of the tool. The host lists them in its menu while the tool is in front,
    /// and their key equivalents work for as long as it is.
    func menuItems() -> [NSMenuItem]

    /// Controls for the toolbar of a window. The host asks once, and only for a window:
    /// on the island there is no toolbar, and a tool draws its controls inside its view.
    func toolbarItems() -> [NSToolbarItem]

    /// The width that the window's toolbar has left for `toolbarItems()` changed.
    /// A toolbar does not squeeze custom views, it moves them into its overflow menu, so a wide item sizes itself here.
    func toolbarWidthChanged(_ width: CGFloat)
}

public extension OffAirTool {
    var keepsIslandOpen: Bool { false }
    func activate() {}
    func deactivate() {}
    var preferredFirstResponder: NSView? { nil }
    func menuItems() -> [NSMenuItem] { [] }
    func toolbarItems() -> [NSToolbarItem] { [] }
    func toolbarWidthChanged(_ width: CGFloat) {}
}

/// A tool that shows text handed to it from outside: by `offair show`, through a pipe, or by the host.
@MainActor
public protocol TextReceiving: OffAirTool {
    /// Replaces the text.
    func setText(_ text: String, fontSize: CGFloat?)
    /// Adds text at the end.
    func appendText(_ text: String)
    /// Adds a file at the end. Returns `false` when the tool cannot show the file.
    @discardableResult func insertFile(_ url: URL) -> Bool
    /// Changes the size of the text.
    func setFontSize(_ size: CGFloat)
    /// Whether the user can change the text.
    var isEditable: Bool { get set }
}

/// A tool that opens an address handed to it from outside.
@MainActor
public protocol URLReceiving: OffAirTool {
    func load(_ url: URL)
}

/// Adopt this on a view that is typed into.
///
/// The island does not take the keyboard when it is clicked, so that the app you are working in keeps it.
/// It makes an exception for views that are typed into: text views, text fields and web views,
/// and any view that adopts this protocol.
public protocol KeyboardInputView: NSView {}
