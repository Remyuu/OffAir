import AppKit
import OffAir
import OffAirKit
import UniformTypeIdentifiers

/// Runs `offair show`: one window, or the island, filled from the command line, with the verified state reported as JSON lines.
@MainActor
final class ShowSession {
    private let options: ShowOptions
    private var pane: ContentSurface?
    private var undecoded = Data()
    private var lastReported: [String: Any]?

    init(_ options: ShowOptions) {
        self.options = options
    }

    func start(in app: AppDelegate) {
        if let name = options.appearance { NSApp.appearance = NSAppearance(named: name) }

        // An address, or a file a note cannot hold, goes to the web page. Everything else goes to the note.
        var asWebPage = options.url != nil
        if let file = options.file, !ShowSession.fitsInNote(file) { asWebPage = true }

        let pane: ContentSurface
        if options.island {
            let island = app.openIsland(isProtected: !options.startVisible)
            if options.keepOnTop { island.setPinned(true) } else { island.peek(for: 2) }
            if let seconds = options.cycle { island.startCycling(every: seconds) }
            pane = island
        } else {
            let tool: OffAirTool.Type = asWebPage ? WebTool.self : NoteTool.self
            let window = app.openPane(tool, frame: options.frame.map(ShowSession.appKitRect), isProtected: !options.startVisible)
            if options.keepOnTop { window.setPinned(true) }
            pane = window
        }
        self.pane = pane
        pane.pane.hidesContentWhileFailing = options.failClosed
        if let size = options.fontSize { pane.textReceiver(bringToFront: false)?.setFontSize(size) }
        if options.readOnly, let note = pane.textReceiver(bringToFront: false) { note.isEditable = false }

        if let url = options.url {
            pane.load(url)
        } else if let file = options.file {
            if asWebPage { pane.load(file) } else { pane.insertFile(file) }
        } else if options.readsStandardInput {
            readStandardInput()
        }

        pane.onStatusChange = { [weak self] _ in self?.report() }
        // The window server reports a window only after it is on screen, so the first line waits for that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.pane?.pane.refreshStatus()
            self?.report(force: true)
        }
        if let timeout = options.timeout {
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.pane?.pane.close() }
        }
    }

    func surfaceClosed(_ closed: ContentSurface) {
        guard closed === pane else { return }
        pane = nil   // reported once, even if the window is closed again while the app quits
        FileHandle.standardInput.readabilityHandler = nil
        emit(["event": "closed"])
    }

    // MARK: Input

    private static func fitsInNote(_ file: URL) -> Bool {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return true }
        return type.conforms(to: .image) || type.conforms(to: .rtf) || type.conforms(to: .rtfd) || type.conforms(to: .plainText)
    }

    private func readStandardInput() {
        let input = FileHandle.standardInput
        if options.follow {
            input.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                DispatchQueue.main.async {
                    guard let self else { return }
                    if data.isEmpty {
                        handle.readabilityHandler = nil   // end of input; the window stays open
                    } else {
                        self.pane?.appendText(self.decode(data))
                    }
                }
            }
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                let data = input.readDataToEndOfFile()
                DispatchQueue.main.async { [weak self] in
                    self?.pane?.setText(String(decoding: data, as: UTF8.self), fontSize: self?.options.fontSize)
                }
            }
        }
    }

    /// Decodes UTF-8 that arrives in pieces: a character cut in half waits for its second half.
    private func decode(_ data: Data) -> String {
        undecoded.append(data)
        for cut in 0...min(3, undecoded.count) {
            let head = undecoded.prefix(undecoded.count - cut)
            if let text = String(data: head, encoding: .utf8) {
                undecoded = Data(undecoded.suffix(cut))
                return text
            }
        }
        defer { undecoded.removeAll() }
        return String(decoding: undecoded, as: UTF8.self)
    }

    // MARK: Output

    /// Converts a rectangle measured from the top-left of the main display into AppKit's bottom-left coordinates.
    private static func appKitRect(_ r: NSRect) -> NSRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: r.origin.x, y: mainHeight - r.origin.y - r.height, width: r.width, height: r.height)
    }

    private func report(force: Bool = false) {
        guard let pane else { return }
        let status = pane.pane.status
        let level: String
        switch status.level {
        case .hidden: level = "hidden"
        case .visible: level = "visible"
        case .failing: level = "failing"
        }
        let problems = status.problems.map { problem -> String in
            switch problem {
            case .notApplied: return "not_applied"
            case .auxiliaryWindowsExposed(let n): return "auxiliary_windows_exposed:\(n)"
            }
        }
        let state = pane.pane.window.windowServerSharingState
        let line: [String: Any] = [
            "event": "status",
            "level": level,
            "hidden": status.isHidden,
            "problems": problems,
            "window": pane.pane.window.windowNumber,
            "sharing_state": state.map { "\($0)" } ?? NSNull(),
        ]
        if !force, let last = lastReported, NSDictionary(dictionary: last).isEqual(to: line) { return }
        lastReported = line
        emit(line)
    }

    private func emit(_ object: [String: Any]) {
        guard options.json, let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }
}
