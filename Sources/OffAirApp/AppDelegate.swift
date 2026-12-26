import AppKit
import OffAir
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var panes: [PaneController] = []
    private let session: ShowSession?

    /// - Parameter show: Options of `offair show`, or `nil` when the app was simply opened.
    init(show: ShowOptions?) {
        session = show.map(ShowSession.init)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        // Menus, dialogs and popovers of this app stay out of screen sharing as well.
        OffAirGuard.shared.start()
        if let session {
            session.start(in: self)
        } else {
            let pane = openPane(.note)
            NSApp.activate(ignoringOtherApps: true)
            showIntroductionOnce(for: pane)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Windows

    @discardableResult
    func openPane(_ kind: PaneController.Kind, frame: NSRect? = nil, isProtected: Bool = true) -> PaneController {
        let size = kind == .note ? NSSize(width: 480, height: 360) : NSSize(width: 860, height: 600)
        let pane = PaneController(kind: kind, frame: frame ?? nextFrame(size), isProtected: isProtected)
        pane.onClose = { [weak self] closed in
            self?.panes.removeAll { $0 === closed }
            self?.session?.paneClosed(closed)
        }
        panes.append(pane)
        pane.show()
        return pane
    }

    /// New windows start near the top-right corner, where they are out of the way while you present.
    private func nextFrame(_ size: NSSize) -> NSRect {
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let step = CGFloat(panes.count % 6) * 28
        let width = min(size.width, visible.width - 80), height = min(size.height, visible.height - 80)
        return NSRect(x: visible.maxX - width - 40 - step, y: visible.maxY - height - 40 - step, width: width, height: height)
    }

    private var keyPane: PaneController? {
        panes.first { $0.pane.window.isKeyWindow } ?? panes.first { $0.pane.window.isMainWindow } ?? panes.last
    }

    /// The first time the app runs, open the details once so the limits are seen before the window is trusted.
    private func showIntroductionOnce(for pane: PaneController) {
        let key = "introductionShown"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak pane] in pane?.showDetails() }
    }

    // MARK: Menu actions

    @objc private func newNote() { openPane(.note) }

    @objc private func newWeb() { openPane(.web) }

    @objc private func insertFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.rtfd, .rtf, .plainText, .image]
        panel.sharingType = .none
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target = keyPane?.textView != nil ? keyPane! : openPane(.note)
        target.insertFile(url)
    }

    @objc private func saveNote() {
        guard let pane = keyPane, pane.textView != nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.rtfd]
        panel.nameFieldStringValue = Strings.savedNoteName
        panel.sharingType = .none
        panel.beginSheetModal(for: pane.pane.window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try pane.saveNote(to: url) } catch { NSApp.presentError(error) }
        }
    }

    @objc private func toggleProtection() {
        guard let pane = keyPane else { return }
        pane.setProtected(!pane.pane.isProtected)
    }

    @objc private func toggleKeepOnTop() {
        guard let pane = keyPane else { return }
        pane.setPinned(!pane.isPinned)
    }

    @objc private func openHelp() { NSWorkspace.shared.open(PaneController.helpURL) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleProtection):
            item.state = keyPane?.pane.isProtected == true ? .on : .off
            return keyPane != nil
        case #selector(toggleKeepOnTop):
            item.state = keyPane?.isPinned == true ? .on : .off
            return keyPane != nil
        case #selector(saveNote):
            return keyPane?.textView != nil
        default:
            return true
        }
    }

    // MARK: Menu bar

    private func buildMenu() {
        let main = NSMenu()

        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, mine: Bool = false) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = modifiers
            if mine { i.target = self }
            return i
        }

        @discardableResult
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }

        add(Strings.appName, [
            item(Strings.about, #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item(Strings.hideApp, #selector(NSApplication.hide(_:)), "h"),
            item(Strings.hideOthers, #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(Strings.showAll, #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item(Strings.quit, #selector(NSApplication.terminate(_:)), "q"),
        ])
        add(Strings.file, [
            item(Strings.newNote, #selector(newNote), "n", mine: true),
            item(Strings.newWeb, #selector(newWeb), "n", [.command, .shift], mine: true),
            .separator(),
            item(Strings.insertFile, #selector(insertFile), "o", mine: true),
            item(Strings.saveAs, #selector(saveNote), "s", mine: true),
            .separator(),
            item(Strings.closeWindow, #selector(NSWindow.performClose(_:)), "w"),
        ])
        let find = item(Strings.find, #selector(NSTextView.performFindPanelAction(_:)), "f")
        find.tag = Int(NSTextFinder.Action.showFindInterface.rawValue)
        add(Strings.edit, [
            item(Strings.undo, Selector(("undo:")), "z"),
            item(Strings.redo, Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item(Strings.cut, #selector(NSText.cut(_:)), "x"),
            item(Strings.copy, #selector(NSText.copy(_:)), "c"),
            item(Strings.paste, #selector(NSText.paste(_:)), "v"),
            item(Strings.selectAll, #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            find,
        ])
        let bigger = item(Strings.bigger, #selector(NSFontManager.modifyFont(_:)), "+")
        bigger.tag = Int(NSFontAction.sizeUpFontAction.rawValue)
        bigger.target = NSFontManager.shared
        let smaller = item(Strings.smaller, #selector(NSFontManager.modifyFont(_:)), "-")
        smaller.tag = Int(NSFontAction.sizeDownFontAction.rawValue)
        smaller.target = NSFontManager.shared
        let bold = item(Strings.bold, #selector(NSFontManager.addFontTrait(_:)), "b")
        bold.tag = Int(NSFontTraitMask.boldFontMask.rawValue)
        bold.target = NSFontManager.shared
        add(Strings.format, [bigger, smaller, .separator(), bold])
        add(Strings.view, [
            item(Strings.hideFromSharing, #selector(toggleProtection), "h", [.command, .shift], mine: true),
            item(Strings.keepOnTop, #selector(toggleKeepOnTop), "t", [.command, .shift], mine: true),
        ])
        NSApp.windowsMenu = add(Strings.window, [
            item(Strings.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(Strings.zoom, #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.helpMenu = add(Strings.help, [item(Strings.helpOnline, #selector(openHelp), mine: true)])
        NSApp.mainMenu = main
    }
}
