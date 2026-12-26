import AppKit
import Testing
@testable import OffAir

// These tests talk to the real window server, so they need a logged-in graphical session.
// No window is ever put on screen.

// Windows are placed far outside every display and are fully transparent, so nothing shows up
// on screen. They still have to be ordered in: the window server reports a window only after that.

private let offScreen = NSRect(x: -6000, y: -6000, width: 200, height: 120)

/// Lets the run loop come around so the window server learns about pending window changes.
@MainActor
private func settle() {
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
}

@MainActor
private func makePlainWindow() -> NSWindow {
    _ = NSApplication.shared
    let w = NSWindow(contentRect: offScreen, styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.alphaValue = 0
    w.ignoresMouseEvents = true
    return w
}

@MainActor
private func makePane(isProtected: Bool = true) -> OffAirWindow {
    _ = NSApplication.shared
    let pane = OffAirWindow(contentRect: offScreen, styleMask: [.borderless], isProtected: isProtected)
    pane.window.alphaValue = 0
    pane.window.ignoresMouseEvents = true
    return pane
}

@MainActor
@Test func plainWindowIsShareableByDefault() {
    let w = makePlainWindow()
    #expect(w.windowServerSharingState == nil, "not reported before it is on screen")
    w.orderFrontRegardless()
    settle()
    #expect(w.windowServerSharingState == .readOnly)
    #expect(!w.isHiddenFromScreenSharing)
}

@MainActor
@Test func hidingIsConfirmedByTheWindowServer() {
    let w = makePlainWindow()
    w.hideFromScreenSharing()
    w.orderFrontRegardless()
    settle()
    #expect(w.windowServerSharingState == WindowSharingState.none)
    #expect(w.isHiddenFromScreenSharing)
}

@MainActor
@Test func offAirWindowStartsHidden() {
    let pane = makePane()
    #expect(pane.isProtected)
    #expect(pane.status.level == .hidden)
    pane.window.orderFrontRegardless()
    settle()
    pane.refreshStatus()
    #expect(pane.window.isHiddenFromScreenSharing)
    #expect(pane.status.level == .hidden)
}

@MainActor
@Test func togglingReplacesTheWindowAndStaysVerified() {
    let pane = makePane()
    let content = NSView()
    pane.contentView = content
    pane.window.title = "Kept"
    pane.window.orderFrontRegardless()
    settle()
    var replaced = 0
    pane.onWindowReplaced = { _, _ in replaced += 1 }

    // Several rounds: the second and later "on" are the ones that fail on a plain NSWindow.
    for _ in 0..<3 {
        let before = pane.window
        pane.isProtected = false
        settle()
        pane.refreshStatus()
        #expect(pane.window !== before)
        #expect(!before.isVisible)
        #expect(pane.window.windowServerSharingState == .readOnly)
        #expect(pane.status.level == .visible)

        pane.isProtected = true
        settle()
        pane.refreshStatus()
        #expect(pane.window.isHiddenFromScreenSharing)
        #expect(pane.status.level == .hidden)
    }
    #expect(replaced == 6)
    #expect(pane.contentView === content)
    #expect(pane.window.title == "Kept")
    #expect(pane.window.frame == offScreen)
    #expect(pane.window.alphaValue == 0)
}

@MainActor
@Test func chromeTravelsToTheNewWindow() {
    _ = NSApplication.shared
    let pane = OffAirWindow(contentRect: offScreen, styleMask: [.titled, .closable, .resizable])
    pane.window.alphaValue = 0
    pane.window.ignoresMouseEvents = true
    let toolbar = NSToolbar(identifier: "test")
    pane.window.toolbar = toolbar
    let accessory = NSTitlebarAccessoryViewController()
    accessory.view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    accessory.layoutAttribute = .trailing
    pane.window.addTitlebarAccessoryViewController(accessory)
    pane.window.level = .floating
    pane.window.minSize = NSSize(width: 123, height: 45)
    pane.window.orderFrontRegardless()
    settle()
    let frame = pane.window.frame
    let minSize = pane.window.minSize   // AppKit raises the height to fit the title bar and toolbar

    pane.isProtected = false
    pane.isProtected = true
    settle()
    pane.refreshStatus()
    #expect(pane.window.toolbar === toolbar)
    #expect(pane.window.titlebarAccessoryViewControllers.first === accessory)
    #expect(pane.window.level == .floating)
    #expect(pane.window.minSize == minSize)
    #expect(pane.window.frame == frame)
    #expect(pane.window.alphaValue == 0)
    #expect(pane.window.ignoresMouseEvents)
    #expect(pane.status.level == .hidden)
    pane.window.orderOut(nil)
}

@MainActor
@Test func panelKeepsItsLevelAndStyle() {
    _ = NSApplication.shared
    let pane = OffAirWindow(contentRect: offScreen, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
    pane.window.alphaValue = 0
    pane.window.ignoresMouseEvents = true
    pane.window.level = .statusBar
    pane.window.isMovable = false
    pane.window.orderFrontRegardless()
    settle()
    pane.isProtected = false
    settle()
    pane.isProtected = true
    settle()
    #expect(pane.window is NSPanel)
    #expect(pane.window.styleMask.contains(.nonactivatingPanel))
    #expect(pane.window.level == .statusBar, "a panel's own level survives the replacement")
    #expect(!pane.window.isMovable)
    #expect(pane.window.isHiddenFromScreenSharing)
    pane.window.orderOut(nil)
}

@MainActor
@Test func closingIsReportedOnceAndNotOnReplacement() {
    let pane = makePane()
    var closed = 0
    pane.onClose = { closed += 1 }
    pane.window.orderFrontRegardless()
    pane.isProtected = false
    pane.isProtected = true
    settle()
    #expect(closed == 0)
    pane.close()
    #expect(closed == 1)
}

@MainActor
@Test func guardHidesOtherWindowsButNotExcludedOnes() {
    let aux = makePlainWindow()
    let shown = makePlainWindow()
    let pane = makePane(isProtected: false)
    for w in [aux, shown, pane.window] { w.orderFrontRegardless() }
    OffAirGuard.shared.exclude(shown)
    OffAirGuard.shared.start()
    defer { OffAirGuard.shared.stop() }
    settle()
    #expect(aux.isHiddenFromScreenSharing)
    #expect(shown.windowServerSharingState == .readOnly)
    // A managed window keeps the state its OffAirWindow asked for.
    #expect(pane.window.windowServerSharingState == .readOnly)
}

@MainActor
@Test func textViewMenuHasEditingCommandsOnly() throws {
    _ = NSApplication.shared
    let (_, tv) = OffAirTextView.makeScrollable()
    tv.string = "launch codes"
    tv.selectAll(nil)
    let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    let menu = try #require(tv.menu(for: event))
    let allowed: Set<Selector> = [#selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:)), #selector(NSText.selectAll(_:))]
    for item in menu.items where !item.isSeparatorItem {
        #expect(item.action.map(allowed.contains) == true)
        #expect(!item.title.contains("launch codes"))
        #expect(item.submenu == nil)
    }
    #expect(menu.items.filter { !$0.isSeparatorItem }.count == 4)
}

@Test func statusLevels() {
    #expect(OffAirStatus(isRequested: false).level == .visible)
    #expect(OffAirStatus(isRequested: true).level == .hidden)
    #expect(OffAirStatus(isRequested: true, problems: [.notApplied(reported: .readOnly)]).level == .failing)
    #expect(!OffAirStatus(isRequested: true, problems: [.auxiliaryWindowsExposed(count: 1)]).isHidden)
}
