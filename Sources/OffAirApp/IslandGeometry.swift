import AppKit

/// Where the island sits on a screen.
///
/// On a display with a camera housing it wraps the housing: closed, it is the housing made a little
/// wider; open, it hangs down from it. On a display without one it is a small pill under the top edge.
struct IslandGeometry: Equatable {
    /// The whole screen, in AppKit screen coordinates.
    let screen: NSRect
    /// The camera housing, in the same coordinates. `nil` on a display without one.
    let notch: NSRect?
    /// Width of the part that shows on each side of the camera housing while the island is closed.
    /// With zero the closed island is no wider than the housing and covers nothing of the menu bar.
    var ear: CGFloat

    static let standardEar: CGFloat = 36

    init(screen: NSRect, notch: NSRect?, ear: CGFloat = IslandGeometry.standardEar) {
        self.screen = screen
        self.notch = notch
        self.ear = ear
    }

    @MainActor
    init(_ screen: NSScreen, ear: CGFloat = IslandGeometry.standardEar) {
        var notch: NSRect?
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, right.minX > left.maxX {
            notch = NSRect(x: left.maxX, y: screen.frame.maxY - top, width: right.minX - left.maxX, height: top)
        }
        self.init(screen: screen.frame, notch: notch, ear: ear)
    }

    /// The display with a camera housing if there is one, otherwise the main display.
    @MainActor
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    @MainActor
    static func current(ear: CGFloat = IslandGeometry.standardEar) -> IslandGeometry {
        preferredScreen().map { IslandGeometry($0, ear: ear) } ?? IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1440, height: 900), notch: nil, ear: ear)
    }

    var hasNotch: Bool { notch != nil }

    /// Height of the strip at the top of the open island that holds the status and the buttons.
    var headerHeight: CGFloat { notch.map { max($0.height, 28) } ?? 34 }

    /// The island is centred on the camera housing, or on the screen.
    var centerX: CGFloat { notch?.midX ?? screen.midX }

    /// Gap between the island and the top edge of the screen. The pill floats, the housing does not.
    var topInset: CGFloat { hasNotch ? 0 : 4 }

    /// Size of the closed island: the camera housing plus an ear on each side, or a small pill.
    var collapsedSize: NSSize { collapsedFrame.size }

    private var wantedCollapsedSize: NSSize {
        if let notch { return NSSize(width: notch.width + 2 * ear, height: notch.height) }
        return NSSize(width: 64, height: 22)
    }

    /// Whether the closed island has room for its two marks.
    var showsMarks: Bool { !hasNotch || ear >= 24 }

    var collapsedCornerRadius: CGFloat { hasNotch ? 10 : wantedCollapsedSize.height / 2 }

    var expandedCornerRadius: CGFloat { 22 }

    /// Corners that are rounded. Against a camera housing the top edge stays square, flush with the screen.
    var roundedCorners: CACornerMask {
        hasNotch ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
                 : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    }

    var collapsedFrame: NSRect { frame(for: wantedCollapsedSize) }

    /// The frame of the open island for a wanted size. It is never narrower than the closed island
    /// plus room for the status and the buttons, and never taller or wider than the screen allows.
    func expandedFrame(for size: NSSize) -> NSRect {
        let width = max(size.width, (notch?.width ?? 64) + 2 * (IslandGeometry.standardEar + 70))
        let height = min(max(size.height, headerHeight + 60), screen.height - topInset - 40)
        return frame(for: NSSize(width: width, height: height))
    }

    private func frame(for size: NSSize) -> NSRect {
        var width = min(size.width, screen.width - 16)
        var x = centerX - width / 2
        // Windows sit on whole points. Widening by the fraction keeps the island centred on the housing.
        let fraction = x - x.rounded(.down)
        if fraction > 0 {
            width += 2 * fraction
            x -= fraction
        }
        x = max(screen.minX + 8, min(x, screen.maxX - 8 - width))
        return NSRect(x: x, y: screen.maxY - topInset - size.height, width: width, height: size.height)
    }
}
