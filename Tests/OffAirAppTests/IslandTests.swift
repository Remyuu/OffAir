import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// The island is tested at the place of a 14-inch MacBook Pro's camera housing and on a display without one.
// Its panel is fully transparent and ignores the mouse here, so nothing shows up on screen.
//
// Set OFFAIR_SNAPSHOT_DIR to a folder to get a PNG of every state, drawn by AppKit into memory.

private let notched = IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                     notch: NSRect(x: 663.5, y: 950, width: 185, height: 32))
private let plain = IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1440, height: 900), notch: nil)

@MainActor
private func settle(_ seconds: TimeInterval = 0.3) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// The island of these tests holds the note and the web page, as it did before there were more tools,
/// so that its pictures can be compared with those of earlier versions.
@MainActor
private let noteAndWeb: ToolRegistry = {
    let registry = ToolRegistry()
    try! registry.register(NoteTool.self)
    try! registry.register(WebTool.self)
    return registry
}()

@MainActor
private func makeIsland(_ geometry: IslandGeometry, isProtected: Bool = true, size: IslandController.Size = .medium) -> IslandController {
    _ = NSApplication.shared
    let island = IslandController(geometry: geometry, isProtected: isProtected, size: size, registry: noteAndWeb)
    // Wherever the real pointer is, for these tests it is not on the island.
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    settle()
    return island
}

@MainActor
private func snapshot(_ island: IslandController, _ name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFAIR_SNAPSHOT_DIR"], !dir.isEmpty else { return }
    let view = try #require(island.pane.window.contentView)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
}

/// A click, handed to the window directly. Nothing is sent through the system, so no other app sees it.
@MainActor
private func click(_ window: NSWindow, at point: NSPoint) {
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
    }
    // The release goes into the queue first: controls wait for it while they handle the press.
    NSApp.postEvent(event(.leftMouseUp), atStart: false)
    window.sendEvent(event(.leftMouseDown))
}

@MainActor
private func pressEscape(in window: NSWindow) {
    window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                      isARepeat: false, keyCode: 53)!)
}

@MainActor
private func center(of view: NSView) -> NSPoint {
    view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
}

@MainActor
private func descendants<T: NSView>(of view: NSView, as type: T.Type) -> [T] {
    view.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + descendants(of: $0, as: type) }
}

@Test func islandWrapsTheCameraHousing() {
    #expect(notched.hasNotch)
    // Closed: the housing plus one ear on each side, flush with the top of the screen.
    // The housing is centred on a whole point and windows sit on whole points, so the width is even.
    #expect(notched.collapsedFrame == NSRect(x: 627, y: 950, width: 258, height: 32))
    // Open: centred on the housing, hanging from the top edge.
    let open = notched.expandedFrame(for: NSSize(width: 480, height: 320))
    #expect(open == NSRect(x: 516, y: 662, width: 480, height: 320))
    #expect(open.midX == notched.collapsedFrame.midX)
    #expect(notched.headerHeight == 32)
}

@Test func islandCanStayBehindTheCameraHousing() {
    // Without ears the closed island is the housing itself, on whole points, and the open one is unchanged.
    var compact = notched
    compact.ear = 0
    #expect(compact.collapsedFrame == NSRect(x: 663, y: 950, width: 186, height: 32))
    #expect(!compact.showsMarks)
    #expect(notched.showsMarks)
    #expect(compact.expandedFrame(for: NSSize(width: 480, height: 320)) == notched.expandedFrame(for: NSSize(width: 480, height: 320)))
    #expect(compact.expandedFrame(for: NSSize(width: 200, height: 320)).width == notched.expandedFrame(for: NSSize(width: 200, height: 320)).width)
}

@Test func islandIsAPillWithoutACameraHousing() {
    #expect(!plain.hasNotch)
    let closed = plain.collapsedFrame
    #expect(closed.midX == 720)
    #expect(closed.maxY == 896, "the pill floats a little under the top edge")
    #expect(closed.height == 22)
    let open = plain.expandedFrame(for: NSSize(width: 480, height: 320))
    #expect(open.maxY == 896)
    #expect(open.midX == 720)
    // A size that does not fit is cut down to the screen.
    let huge = plain.expandedFrame(for: NSSize(width: 4000, height: 4000))
    #expect(huge.width <= 1440 - 16)
    #expect(huge.height < 900)
}

@MainActor
@Test func islandStaysHiddenWhileItOpensAndCloses() throws {
    let island = makeIsland(notched)
    defer { island.pane.window.orderOut(nil) }
    island.setText("Talking points\n\n1. Q3 numbers are not final\n2. Do not mention the launch date\n3. Ask Dana about the contract", fontSize: nil)

    #expect(island.pane.window is IslandPanel)
    #expect(island.pane.window.styleMask.contains(.nonactivatingPanel), "typing in the island must not make OffAir the active app")
    #expect(island.pane.window.level == .statusBar)
    #expect(island.pane.window.frame == notched.collapsedFrame)
    #expect(island.pane.window.isHiddenFromScreenSharing)
    try snapshot(island, "island-closed")

    island.setExpanded(true, animated: false)
    settle()
    #expect(island.isExpanded)
    #expect(island.pane.window.frame == notched.expandedFrame(for: IslandController.Size.medium.points))
    #expect(island.pane.window.isHiddenFromScreenSharing)
    #expect(island.textView?.string.hasPrefix("Talking points") == true)
    try snapshot(island, "island-open")

    island.setExpanded(false, animated: false)
    settle()
    #expect(island.pane.window.frame == notched.collapsedFrame)
    #expect(island.pane.window.isHiddenFromScreenSharing)

    // The animated path ends in the same place.
    island.setExpanded(true)
    settle(0.6)
    #expect(island.pane.window.frame == notched.expandedFrame(for: IslandController.Size.medium.points))
    island.setExpanded(false)
    settle(0.6)
    #expect(island.pane.window.frame == notched.collapsedFrame)
    #expect(island.pane.window.isHiddenFromScreenSharing)
}

@MainActor
@Test func islandClosesByItselfUnlessPinned() {
    let island = makeIsland(notched)
    defer { island.pane.window.orderOut(nil) }
    // Opened for a moment, the way the app does at launch. The pointer is not on it, so it closes again.
    island.peek(for: 0.3)
    settle(0.2)
    #expect(island.isExpanded)
    settle(1.4)
    #expect(!island.isExpanded)
    #expect(island.pane.window.frame == notched.collapsedFrame)

    island.setPinned(true)
    settle(1.2)
    #expect(island.isExpanded, "a pinned island stays open")
    island.setPinned(false)
    settle(1.4)
    #expect(!island.isExpanded)
}

// This test takes the keyboard for a moment, the way a click into the island does, and gives it back.
// Off unless OFFAIR_KEYBOARD_TEST is set: a key that somebody presses in that moment goes to the test
// and not to the app they are typing in, and it can end the test run early without a failure.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["OFFAIR_KEYBOARD_TEST"] != nil))
func islandTakesTheKeyboardOnlyWhenItsTextIsClicked() throws {
    let island = makeIsland(notched)
    defer { island.pane.window.orderOut(nil) }
    island.setText("Type here", fontSize: nil)
    var panel = try #require(island.pane.window as? IslandPanel)
    #expect(!panel.canBecomeKey, "showing the island must not take the keyboard from the app in front")

    island.peek(for: 30)
    settle()
    #expect(!panel.isKeyWindow)

    // A button is not typed into: clicking it leaves the keyboard where it is.
    let content = try #require(panel.contentView)
    let button = try #require(descendants(of: content, as: SymbolButton.self).first { !$0.isHiddenOrHasHiddenAncestor })
    click(panel, at: center(of: button))
    settle(0.1)
    #expect(!panel.isKeyWindow)

    // The text is.
    let text = try #require(island.textView)
    click(panel, at: center(of: text))
    settle(0.1)
    #expect(panel.isKeyWindow)
    #expect(panel.firstResponder === text)

    // Switching the protection replaces the panel. The new one goes on holding the keyboard.
    island.setProtected(false)
    settle()
    panel = try #require(island.pane.window as? IslandPanel)
    #expect(panel.isKeyWindow)
    #expect(panel.firstResponder === text)
    island.setProtected(true)
    settle()
    panel = try #require(island.pane.window as? IslandPanel)
    #expect(panel.isKeyWindow)
    #expect(panel.isHiddenFromScreenSharing)

    // Escape gives the keyboard back and closes the island.
    pressEscape(in: panel)
    settle(0.6)
    #expect(!panel.isKeyWindow)
    #expect(!panel.canBecomeKey)
    #expect(!island.isExpanded)
    #expect(panel.isVisible)
    #expect(panel.isHiddenFromScreenSharing)

    // A click on the closed island opens it for typing.
    click(panel, at: NSPoint(x: 18, y: 16))
    settle(0.6)
    #expect(island.isExpanded)
    #expect(panel.isKeyWindow)
    #expect(panel.firstResponder === text)
    pressEscape(in: panel)
    settle(0.6)
    #expect(!panel.isKeyWindow)
    #expect(!island.isExpanded)
}

@MainActor
@Test func islandProtectionCanBeSwitched() throws {
    let island = makeIsland(notched)
    defer { island.pane.window.orderOut(nil) }
    island.setText("Do not mention the launch date", fontSize: nil)
    // Pinned, or the island would close by itself: the pointer is not on it.
    island.setPinned(true)
    settle()
    let first = island.pane.window

    island.setProtected(false)
    settle()
    #expect(island.pane.window !== first, "the panel is replaced, not re-flagged")
    #expect(island.pane.window is IslandPanel)
    #expect(island.pane.window.level == .statusBar)
    #expect(island.pane.window.frame == first.frame)
    #expect(island.pane.status.level == .visible)
    #expect(island.pane.window.windowServerSharingState == .readOnly)
    try snapshot(island, "island-open-visible")
    island.setPinned(false)
    island.setExpanded(false, animated: false)
    settle()
    try snapshot(island, "island-closed-visible")
    island.setPinned(true)

    island.setProtected(true)
    settle()
    #expect(island.pane.status.level == .hidden)
    #expect(island.pane.window.isHiddenFromScreenSharing)
    #expect(island.textView?.string == "Do not mention the launch date")

    // Handing the keyboard back orders the panel out and in again. That must not cost the protection.
    island.pane.window.orderOut(nil)
    island.pane.window.orderFrontRegardless()
    settle()
    #expect(island.pane.window.isHiddenFromScreenSharing)
}

@MainActor
@Test func islandPagesAndDetails() throws {
    let island = makeIsland(notched)
    defer { island.pane.window.orderOut(nil) }
    island.setPinned(true)
    settle()
    try snapshot(island, "island-open-empty")

    island.showTool("web")
    settle()
    #expect(island.currentToolID == "web")
    #expect(island.webView != nil)
    try snapshot(island, "island-open-web")

    island.setDetailsShown(true)
    settle()
    #expect(island.showsDetails)
    #expect(island.pane.window.frame.height >= IslandController.Size.medium.points.height)
    try snapshot(island, "island-open-details")
    island.dismiss()
    #expect(!island.showsDetails, "Escape leaves the details first")

    // Kept behind the camera housing while closed: the open island is not affected.
    island.setShowsStateWhenClosed(false)
    settle()
    #expect(island.isExpanded)
    #expect(!island.showsStateWhenClosed)
    #expect(island.pane.window.frame.size == notched.expandedFrame(for: IslandController.Size.medium.points).size)
    island.setShowsStateWhenClosed(true)

    island.setSize(.small)
    settle()
    #expect(island.pane.window.frame.size == notched.expandedFrame(for: IslandController.Size.small.points).size)
    island.showTool("note")
    island.setText("Small", fontSize: nil)
    settle()
    try snapshot(island, "island-open-small")
    island.setSize(.medium)
}

@MainActor
@Test func islandOnADisplayWithoutACameraHousing() throws {
    let island = makeIsland(plain)
    defer { island.pane.window.orderOut(nil) }
    island.setText("Talking points\n\n1. Q3 numbers are not final\n2. Do not mention the launch date", fontSize: nil)
    #expect(island.pane.window.frame == plain.collapsedFrame)
    try snapshot(island, "pill-closed")
    island.setPinned(true)
    settle()
    #expect(island.pane.window.frame == plain.expandedFrame(for: IslandController.Size.medium.points))
    #expect(island.pane.window.isHiddenFromScreenSharing)
    try snapshot(island, "pill-open")
}

/// Lets the app handle the events the system has for it, the way a running app does.
@MainActor
private func handleEvents(for seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }
}

// Hover, with the real pointer. The island is put where the pointer is and has to open by itself.
// Off unless OFFAIR_POINTER_TEST is set: unlike the other tests, this one shows on screen for a moment.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["OFFAIR_POINTER_TEST"] != nil))
func islandOpensUnderTheRealPointer() throws {
    _ = NSApplication.shared
    let pointer = NSEvent.mouseLocation
    let screen = try #require(NSScreen.screens.first { $0.frame.contains(pointer) })
    // A stand-in display whose top edge runs just above the pointer, with the camera housing centred on it.
    let top = min(pointer.y + 16, screen.frame.maxY)
    let geometry = IslandGeometry(screen: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: top - screen.frame.minY),
                                  notch: NSRect(x: (pointer.x - 92).rounded(), y: top - 32, width: 185, height: 32))
    let island = IslandController(geometry: geometry, size: .small, registry: noteAndWeb)
    defer { island.pane.window.orderOut(nil) }
    island.setText("Pointer test", fontSize: nil)
    island.show()
    handleEvents(for: 1.5)
    #expect(island.isExpanded, "the pointer resting on the island opens it")
    #expect(!island.pane.window.isKeyWindow, "and opening does not take the keyboard")
    handleEvents(for: 1.0)
    #expect(island.isExpanded, "it stays open while the pointer is on it")
    #expect(island.pane.window.isHiddenFromScreenSharing)
}

@Test func islandOptionsAreParsed() throws {
    guard case .show(let options) = try CommandLineParser.parse(["show", "--island", "--on-top", "--cycle", "0.5", "-"]) else {
        Issue.record("expected a show command")
        return
    }
    #expect(options.island)
    #expect(options.keepOnTop)
    #expect(options.cycle == 0.5)
    #expect(options.readsStandardInput)
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--island", "--frame", "0,0,300,200"]) }
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--cycle", "1"]) }
    #expect(throws: UsageError.self) { try CommandLineParser.parse(["show", "--island", "--cycle", "0.01"]) }
}

@MainActor
@Test func islandToolPaletteSwitchesWithoutTakingTheKeyboard() throws {
    _ = NSApplication.shared
    let registry = ToolRegistry()
    for tool in BuiltInTools.registry.tools { try registry.register(tool) }
    let island = IslandController(geometry: notched, size: .medium, registry: registry, ai: AIService())
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    let panel = try #require(island.pane.window as? IslandPanel)
    panel.alphaValue = 0
    panel.ignoresMouseEvents = true
    island.show()
    defer { panel.orderOut(nil) }
    var opened: [String] = []
    island.openWorkspace = { opened.append($0) }
    island.openStore = { opened.append("store") }
    island.setExpanded(true, animated: false)
    island.setPinned(true)
    let text = Strings.tr("Meeting notes\n\n• Review the prototype\n• Confirm the next release date",
                          "会议笔记\n\n• 体验新版原型\n• 确认下次发布时间",
                          "会議メモ\n\n• 試作品を確認する\n• 次のリリース日を決める")
    island.setText(text)
    settle(0.15)
    let initialFrame = panel.frame
    let content = try #require(panel.contentView)
    let trigger = try #require(descendants(of: content, as: SymbolButton.self).first { $0.toolTip == Strings.tipTools })
    #expect(trigger.accessibilityPerformPress())
    settle(0.15)
    let picker = try #require(island.palette)
    func tile(_ id: String) -> NSButton? {
        descendants(of: picker, as: NSButton.self).first { $0.identifier?.rawValue == id }
    }
    #expect(tile("usage")?.toolTip == UsageTool.manifest.localizedName)
    #expect(island.tools.contains { $0.id == "usage" })
    #expect(tile("chat") == nil)
    #expect(island.tool("solve") == nil)
    #expect(!panel.isKeyWindow && !panel.canBecomeKey)
    #expect(panel.isHiddenFromScreenSharing)
    #expect(panel.frame.maxY == initialFrame.maxY)
    for tool in island.tools {
        let button = try #require(tile(tool.id))
        #expect(picker.bounds.contains(button.convert(button.bounds, to: picker)))
        #expect(button.bounds.height > 0)
    }
    try snapshot(island, "island-tools")
    let segment = try #require(descendants(of: picker, as: NSSegmentedControl.self).first)
    segment.selectedSegment = 1
    #expect(segment.sendAction(segment.action, to: segment.target))
    settle(0.1)
    #expect(island.palette?.placement == .window)
    try snapshot(island, "island-workspace")
    let note = try #require(tile("note"))
    // Dispatch the button action directly. performClick spins an AppKit event loop that
    // can stop the Swift Testing run loop after this test has already returned.
    #expect(note.sendAction(note.action, to: note.target))
    #expect(opened == ["note"])
    #expect(island.palette == nil)
    #expect(island.currentToolID == "note")
    #expect(panel.frame == initialFrame)
    island.showPalette(.window)
    let windowUsage = try #require(descendants(of: content, as: NSButton.self).first { $0.identifier?.rawValue == "usage" })
    #expect(windowUsage.sendAction(windowUsage.action, to: windowUsage.target))
    #expect(opened == ["note", "usage"])
    #expect(island.palette == nil && island.currentToolID == "note")
    island.showPalette(.island)
    pressEscape(in: panel)
    #expect(island.palette == nil && island.isExpanded)
    island.showPalette(.island)
    let workbench = try #require(descendants(of: content, as: NSButton.self).first { $0.identifier?.rawValue == "solve" })
    #expect(workbench.sendAction(workbench.action, to: workbench.target))
    #expect(island.palette == nil && island.currentToolID == "solve")
    #expect(island.textView?.string == text)
    #expect(!panel.isKeyWindow && !panel.canBecomeKey)

    island.showPalette(.island)
    registry.disabled.insert("interview")
    island.refreshTools()
    #expect(!descendants(of: content, as: NSButton.self).contains { $0.identifier?.rawValue == "interview" })
    island.setExpanded(false, animated: false)
    #expect(island.palette == nil)
}

@MainActor
@Test func moreMenuGroupsWindowAndSettingsCommands() throws {
    _ = NSApplication.shared
    let registry = ToolRegistry()
    for tool in BuiltInTools.registry.tools { try registry.register(tool) }
    let app = AppDelegate(show: nil, registry: registry, ai: AIService())
    registry.disabled = ["interview"]
    let island = IslandController(geometry: notched, size: .small, registry: registry, ai: AIService())
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    defer { island.pane.window.orderOut(nil) }
    island.setExpanded(true, animated: false)
    island.setPinned(true)
    island.openWorkspace = { _ in }
    island.openStore = {}
    island.showTool("solve")
    let menu = app.commandMenu(for: island)
    #expect(menu.items.filter { !$0.isSeparatorItem }.count <= 8)
    #expect(menu.item(withTitle: Strings.toolActions)?.submenu?.items.map(\.keyEquivalent) == ["1", "2", "o", "v", "k"])
    #expect(menu.item(withTitle: Strings.islandOptions)?.submenu?.item(withTitle: Strings.hideFromSharing)?.representedObject as? IslandController === island)
    #expect(menu.item(withTitle: Strings.aiSettings)?.keyEquivalent == ",")
    #expect(menu.item(withTitle: PluginStoreTool.manifest.localizedName)?.keyEquivalent == "p")
    #expect(menu.item(withTitle: Strings.help)?.submenu?.item(withTitle: Strings.about) != nil)
    #expect(menu.item(withTitle: Strings.help)?.submenu?.item(withTitle: Strings.releases) != nil)
    let new = try #require(menu.item(withTitle: Strings.workspace + "…"))
    #expect(NSApp.sendAction(try #require(new.action), to: new.target, from: new))
    settle(0.15)
    #expect(island.palette?.placement == .window)
    try snapshot(island, "island-small-window-picker")

    let pane = PaneController(tool: NoteTool.self, frame: NSRect(x: 300, y: 200, width: 480, height: 360))
    let noteMenu = app.commandMenu(for: pane)
    #expect(noteMenu.items.filter { !$0.isSeparatorItem }.count <= 8)
    #expect(noteMenu.item(withTitle: Strings.insertFile)?.keyEquivalent == "o")
    #expect(noteMenu.item(withTitle: Strings.saveAs)?.keyEquivalent == "s")
    let windows = try #require(noteMenu.item(withTitle: Strings.workspace)?.submenu)
    #expect(windows.items.map { $0.identifier?.rawValue } == registry.available.map { $0.manifest.id })
    #expect(windows.item(withTitle: SolveTool.manifest.localizedName)?.keyEquivalentModifierMask == [.command, .control])
}

@MainActor
@Test func modelChoicesStayInsideTheIslandAndDismissWithIt() throws {
    _ = NSApplication.shared
    let registry = ToolRegistry()
    try registry.register(SolveTool.self)
    let service = AIService()
    service.addAPIProviders(secrets: InMemorySecretStore())
    let island = IslandController(geometry: notched, registry: registry, ai: service)
    let panel = island.pane.window
    panel.alphaValue = 0
    panel.ignoresMouseEvents = true
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.show()
    defer { island.setExpanded(false, animated: false); panel.orderOut(nil) }
    island.setExpanded(true, animated: false)
    let tool = try #require(island.currentTool as? SolveTool)
    let button = tool.modelControl
    let host = try #require(button.choiceHost)
    let initial = panel.frame
    #expect(button.sendAction(button.action, to: button.target))
    panel.displayIfNeeded()
    let sheet = try #require(host.panel)
    #expect(sheet.window === panel && sheet.frame == host.bounds && sheet.frame.width > 0)
    #expect(sheet.current.items.count == OpenAIProvider.suggestedModels.count)
    #expect(panel.frame.height > initial.height)
    let choice = sheet.current.items[1]
    if ProcessInfo.processInfo.environment["OFFAIR_MENU_TEST"] != nil {
        // Exercise the SwiftUI button inside the actual nonactivating panel.
        island.pointerLocation = { NSPoint(x: panel.frame.midX, y: panel.frame.midY) }
        handleEvents(for: 0.15)
        click(panel, at: sheet.convert(NSPoint(x: sheet.bounds.midX, y: sheet.bounds.maxY - 61), to: nil))
        handleEvents(for: 0.15)
        island.pointerLocation = { NSPoint(x: -500, y: -500) }
    } else {
        sheet.choose(choice)
    }
    #expect(panel.frame == initial)
    #expect(button.selectedItem === choice.representedObject as? NSMenuItem)
    #expect(host.panel == nil && !island.isPinned && !panel.isKeyWindow)
    tool.modeControl.openChoices()
    island.dismiss()
    #expect(host.panel == nil && island.isExpanded)
    button.openChoices()
    settle(0.95)
    #expect(!island.isExpanded && host.panel == nil)
}

@MainActor
@Test func commandTilesUseTheCurrentWindowAndRespectDisabledChoices() throws {
    _ = NSApplication.shared
    let pane = PaneController(tool: NoteTool.self, frame: NSRect(x: 300, y: 200, width: 480, height: 360))
    let window = pane.pane.window
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    let app = AppDelegate(show: nil, registry: BuiltInTools.registry, ai: AIService())
    let root = try #require(window.contentView as? ChoiceHost)
    let commands = app.commandMenu(for: pane)
    root.present(commands)
    let sheet = try #require(root.panel)
    sheet.choose(try #require(commands.item(withTitle: Strings.windowOptions)))
    let pin = try #require(sheet.current.item(withTitle: Strings.keepOnTop))
    #expect(pin.state == .off)
    pin.isEnabled = false
    sheet.choose(pin)
    #expect(root.panel === sheet && !pane.isPinned)
    pin.isEnabled = true
    sheet.choose(pin)
    #expect(root.panel == nil && pane.isPinned)
}
