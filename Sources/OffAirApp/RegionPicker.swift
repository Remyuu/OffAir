import AppKit
import OffAirKit
import ScreenCaptureKit

/// Both paths take one shot and exclude this app. Only area selection uses overlays.
@MainActor
final class RegionPicker: ScreenRegionSource {
    private var panels: [SelectionPanel] = []
    private var work: Task<Void, Never>?
    private var callback: ((Result<CGImage, RegionError>) -> Void)?

    func captureDisplay(_ completion: @escaping (Result<CGImage, RegionError>) -> Void) {
        // Resolve the display before the permission prompt can move the pointer.
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
        guard let screen else { completion(.failure(.capture)); return }
        begin(display: screen, completion)
    }

    func select(_ completion: @escaping (Result<CGImage, RegionError>) -> Void) {
        begin(display: nil, completion)
    }

    private func begin(display: NSScreen?, _ completion: @escaping (Result<CGImage, RegionError>) -> Void) {
        cancel()
        guard #available(macOS 14, *) else { completion(.failure(.unavailable)); return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            completion(.failure(.permission))
            return
        }
        callback = completion
        if let display {
            capture(nil, on: display)
            return
        }
        for screen in NSScreen.screens {
            let panel = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            panel.sharingType = .none
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.setFrame(screen.frame, display: false)
            let selection = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            panel.cancelSelection = { [weak self] in self?.cancel() }
            selection.picked = { [weak self] rect in
                guard let self else { return }
                guard let rect else {
                    self.cancel()
                    return
                }
                self.capture(rect, on: screen)
            }
            panel.contentView = selection
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        guard let first = panels.first else { finish(.failure(.capture)); return }
        (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? first).makeKey()
        work = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            if !Task.isCancelled { self?.cancel() }
        }
    }

    func cancel() { finish(.failure(.cancelled)) }

    private func closePanels() {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }

    private func finish(_ result: Result<CGImage, RegionError>) {
        work?.cancel()
        work = nil
        closePanels()
        let completion = callback
        callback = nil
        completion?(result)
    }

    @available(macOS 14, *)
    private func capture(_ selection: CGRect?, on screen: NSScreen) {
        guard let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
            finish(.failure(.capture))
            return
        }
        let scale = screen.backingScaleFactor
        work?.cancel()
        closePanels()
        work = Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard !Task.isCancelled else { return }
                guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                    self?.finish(.failure(.capture))
                    return
                }
                let bounds = CGRect(x: 0, y: 0, width: display.width, height: display.height)
                let rect = selection ?? bounds
                guard !rect.isEmpty, bounds.contains(rect) else {
                    self?.finish(.failure(.capture))
                    return
                }
                let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = rect
                let factor = min(scale, CGFloat(QuestionImage.maxPixels) / max(rect.width, rect.height))
                config.width = max(1, Int(rect.width * factor))
                config.height = max(1, Int(rect.height * factor))
                config.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                if !Task.isCancelled { self?.finish(.success(image)) }
            } catch {
                if !Task.isCancelled { self?.finish(.failure(.capture)) }
            }
        }
    }
}

private final class SelectionPanel: NSPanel {
    var cancelSelection: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 { cancelSelection?(); return }
        super.sendEvent(event)
    }
}

final class SelectionView: NSView {
    var picked: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var rect: CGRect?
    override var isFlipped: Bool { true } // ScreenCaptureKit uses a top-left origin on the chosen display.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    static func region(from start: CGPoint, to end: CGPoint, in bounds: CGRect) -> CGRect? {
        let area = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
            .standardized.integral.intersection(bounds)
        return area.width >= 8 && area.height >= 8 ? area : nil
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        window?.makeKey()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        rect = Self.region(from: start, to: convert(event.locationInWindow, from: nil), in: bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        picked?(rect)
    }
    override func rightMouseDown(with event: NSEvent) { picked?(nil) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.24).setFill()
        bounds.fill()
        if let rect {
            NSColor.clear.setFill()
            rect.fill(using: .copy)
            NSColor.white.setStroke()
            NSBezierPath(rect: rect).stroke()
        } else {
            let title = NSAttributedString(string: Strings.taskSelectHint,
                                           attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])
            let bg = NSRect(x: bounds.midX - title.size().width / 2 - 14, y: 76,
                            width: title.size().width + 28, height: title.size().height + 16)
            NSColor.black.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: bg, xRadius: 12, yRadius: 12).fill()
            title.draw(at: NSPoint(x: bg.minX + 14, y: bg.minY + 8))
        }
    }
}
