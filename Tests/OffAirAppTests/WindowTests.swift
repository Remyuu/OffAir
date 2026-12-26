import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// The windows are fully transparent and ignore the mouse, so the tests do not disturb the screen.
//
// Set OFFAIR_SNAPSHOT_DIR to a folder to get a PNG of every state: the pictures in docs/ are made this way.
// They are drawn by AppKit into memory, not captured from the screen.

@MainActor
private func settle(_ seconds: TimeInterval = 0.3) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

@MainActor
private func makePane(_ tool: OffAirTool.Type, size: NSSize, dark: Bool = false) -> PaneController {
    let app = NSApplication.shared
    app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let pane = PaneController(tool: tool, frame: NSRect(origin: NSPoint(x: 200, y: 200), size: size))
    pane.pane.window.alphaValue = 0
    pane.pane.window.ignoresMouseEvents = true
    pane.pane.window.orderFrontRegardless()
    settle()
    return pane
}

@MainActor
private func snapshot(_ window: NSWindow, _ name: String) throws {
    try snapshot(view: try #require(window.contentView?.superview), name)
}

@MainActor
private func snapshot(view: NSView, _ name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFAIR_SNAPSHOT_DIR"], !dir.isEmpty else { return }
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
}

@MainActor
@Test func noteWindowFollowsTheProtectionState() throws {
    let pane = makePane(NoteTool.self, size: NSSize(width: 480, height: 340))
    defer { pane.pane.window.orderOut(nil) }
    pane.setText("Talking points\n\n1. Q3 numbers are not final\n2. Do not mention the launch date\n3. Ask Dana about the contract")
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing)
    #expect(pane.pane.window.title == Strings.appName, "the title is the fixed app name")
    #expect(!pane.pane.window.title.contains("Talking points"), "the title must not carry content")
    try snapshot(pane.pane.window, "note-hidden")

    pane.setProtected(false)
    settle()
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .visible)
    #expect(pane.pane.window.windowServerSharingState == .readOnly)
    #expect(pane.textView?.string.hasPrefix("Talking points") == true, "content survives the window replacement")
    try snapshot(pane.pane.window, "note-visible")

    pane.setProtected(true)
    settle()
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.toolbar != nil)
}

@MainActor
@Test func emptyNoteAndWebWindowsBuild() throws {
    let note = makePane(NoteTool.self, size: NSSize(width: 480, height: 340))
    try snapshot(note.pane.window, "note-empty")
    note.pane.window.orderOut(nil)

    let web = makePane(WebTool.self, size: NSSize(width: 860, height: 480))
    #expect(web.webView != nil)
    #expect(web.pane.window.isHiddenFromScreenSharing)
    try snapshot(web.pane.window, "web-empty")
    web.pane.window.setFrame(NSRect(x: 200, y: 200, width: 640, height: 400), display: true)
    settle()
    try snapshot(web.pane.window, "web-narrow")
    web.pane.window.setFrame(NSRect(x: 100, y: 200, width: 1100, height: 400), display: true)
    settle()
    try snapshot(web.pane.window, "web-wide")
    web.pane.window.orderOut(nil)

    let dark = makePane(NoteTool.self, size: NSSize(width: 480, height: 340), dark: true)
    dark.setText("Talking points\n\n1. Q3 numbers are not final\n2. Do not mention the launch date")
    try snapshot(dark.pane.window, "note-hidden-dark")
    dark.pane.window.orderOut(nil)
    NSApplication.shared.appearance = nil
}

// Switching the protection replaces the window. The controls that the web page put into the toolbar have to
// arrive in the new window, and still reach the page.
@MainActor
@Test func webWindowKeepsItsToolbarWhenTheWindowIsReplaced() throws {
    let pane = makePane(WebTool.self, size: NSSize(width: 860, height: 480))
    defer { pane.pane.window.orderOut(nil) }
    let web = try #require(pane.tool as? WebTool)
    let wanted = ["offair.navigation", "offair.reload", "offair.address"].map { NSToolbarItem.Identifier($0) }

    func items(of window: NSWindow) throws -> [NSToolbarItem] {
        let toolbar = try #require(window.toolbar)
        let found = wanted.compactMap { id in toolbar.items.first { $0.itemIdentifier == id } }
        #expect(found.count == wanted.count, "navigation, reload and the address field are in the toolbar")
        return found
    }

    let first = pane.pane.window
    _ = try items(of: first)

    pane.setProtected(false)
    settle()
    let second = pane.pane.window
    #expect(second !== first, "the window was replaced")
    #expect(!second.isHiddenFromScreenSharing)
    var found = try items(of: second)
    var address = try #require(found[2].view as? AddressBar)
    #expect(address.window === second, "the address field moved into the new window")

    // The address field still loads a page, and the reload button still reaches the page.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("offair-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let page = folder.appendingPathComponent("page.html")
    try Data("<html><body>page</body></html>".utf8).write(to: page)
    address.field.stringValue = page.path
    #expect(NSApp.sendAction(try #require(address.field.action), to: address.field.target, from: address.field))
    for _ in 0..<50 where web.webView.url == nil { settle(0.1) }
    #expect(web.webView.url?.lastPathComponent == "page.html")
    #expect(found[1].target === web)
    #expect(NSApp.sendAction(try #require(found[1].action), to: found[1].target, from: found[1]))

    pane.setProtected(true)
    settle()
    let third = pane.pane.window
    #expect(third !== second)
    #expect(third.isHiddenFromScreenSharing)
    found = try items(of: third)
    address = try #require(found[2].view as? AddressBar)
    #expect(address.window === third)
}

@MainActor
@Test func detailsListEveryProblem() throws {
    _ = NSApplication.shared
    let states: [(String, OffAirStatus)] = [
        ("details-hidden", OffAirStatus(isRequested: true)),
        ("details-visible", OffAirStatus(isRequested: false)),
        ("details-failing", OffAirStatus(isRequested: true, problems: [.notApplied(reported: .readOnly), .auxiliaryWindowsExposed(count: 2)])),
    ]
    for (name, status) in states {
        let details = StatusDetailsController(status: status)
        let size = details.view.fittingSize
        #expect(size.width > 250 && size.height > 100)
        // A plain backdrop the size of the popover, so the picture is not transparent.
        let backdrop = NSBox(frame: NSRect(origin: .zero, size: size))
        backdrop.boxType = .custom
        backdrop.borderWidth = 0
        backdrop.fillColor = .windowBackgroundColor
        backdrop.contentViewMargins = .zero
        // Always light. Left to the app's appearance, the picture depends on which test ran before this one.
        backdrop.appearance = NSAppearance(named: .aqua)
        details.view.translatesAutoresizingMaskIntoConstraints = true
        details.view.frame = backdrop.bounds
        backdrop.addSubview(details.view)
        backdrop.layoutSubtreeIfNeeded()
        func labels(_ view: NSView) -> [String] {
            ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(labels)
        }
        let text = labels(details.view)
        #expect(text.contains(Strings.bodyLimits), "the limits are stated in every state")
        if status.level == .failing {
            #expect(text.contains(Strings.problemNotApplied))
            #expect(text.contains(Strings.problemAuxiliary(2)))
        }
        try snapshot(view: backdrop, name)
    }
}

@Test func addressesAreCompleted() {
    #expect(WebTool.url(fromUserInput: "example.com/a")?.absoluteString == "https://example.com/a")
    #expect(WebTool.url(fromUserInput: "localhost:3000")?.absoluteString == "http://localhost:3000")
    #expect(WebTool.url(fromUserInput: "http://example.com")?.absoluteString == "http://example.com")
    #expect(WebTool.url(fromUserInput: "/tmp/a.pdf")?.isFileURL == true)
    #expect(WebTool.url(fromUserInput: "   ") == nil)
}

@Test func showOptionsAreParsed() throws {
    guard case .show(let o) = try CommandLineParser.parse(["show", "--frame", "10,20,300,200", "--on-top", "--json", "--font-size", "20", "-"]) else {
        Issue.record("not parsed as show")
        return
    }
    #expect(o.frame == NSRect(x: 10, y: 20, width: 300, height: 200))
    #expect(o.keepOnTop && o.json && o.readsStandardInput && !o.startVisible)
    #expect(o.fontSize == 20)
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--frame", "1,2"]) }
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--url", "example.com", "-"]) }
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--text", "secret"]) }
    if case .app = try CommandLineParser.parse(["-NSDocumentRevisionsDebugMode", "YES"]) {} else { Issue.record("unknown arguments should open the app") }
}

@Test func theNameComesFromTheBundle() {
    #expect(Strings.appName(from: nil) == "OffAir")
    #expect(Strings.appName(from: [:]) == "OffAir")
    #expect(Strings.appName(from: ["CFBundleName": "Scratchpad"]) == "Scratchpad")
    #expect(Strings.appName(from: ["CFBundleDisplayName": "Pad", "CFBundleName": "Scratchpad"]) == "Pad")
    #expect(Strings.appName(from: ["CFBundleDisplayName": "  ", "CFBundleName": "Scratchpad"]) == "Scratchpad")
    #expect(Strings.appName(from: ["CFBundleName": 7]) == "OffAir")
}

@Test func theNameIsFoundThroughALinkToTheExecutable() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("offair-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let macOS = folder.appendingPathComponent("Scratchpad.app/Contents/MacOS")
    try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    let executable = macOS.appendingPathComponent("Scratchpad")
    try Data().write(to: executable)
    let info: NSDictionary = ["CFBundleName": "Scratchpad", "CFBundleIdentifier": "com.example.scratchpad"]
    try info.write(to: macOS.deletingLastPathComponent().appendingPathComponent("Info.plist"))
    let link = folder.appendingPathComponent("pad")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: executable)

    #expect(Strings.appName(from: Strings.bundleInfo(executable: executable)) == "Scratchpad")
    #expect(Strings.appName(from: Strings.bundleInfo(executable: link)) == "Scratchpad")
}

@MainActor
@Test func aBuildUnderAnotherNameSaysWhatItIsBuiltFrom() {
    #expect(Strings.identity(appName: "OffAir") == "OffAir \(offairVersion)")
    #expect(Strings.identity(appName: "Scratchpad") == "Scratchpad, built from OffAir \(offairVersion)")

    let own = AppDelegate.aboutCredits(appName: "OffAir")
    #expect(own.string == "github.com/Remyuu/OffAir")
    #expect(own.attribute(.link, at: 0, effectiveRange: nil) as? URL == Strings.projectURL)

    let renamed = AppDelegate.aboutCredits(appName: "Scratchpad")
    // The first line names the project, in each of the app's languages.
    #expect(renamed.string.hasPrefix(Strings.builtFrom + "\n"))
    #expect(Strings.builtFrom.contains("OffAir"))
    #expect(renamed.string.hasSuffix("github.com/Remyuu/OffAir"))
}
