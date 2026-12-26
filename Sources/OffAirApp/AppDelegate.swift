import AppKit
import OffAir
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var panes: [PaneController] = []
    private(set) var island: IslandController?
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
            let island = openIsland()
            // The app has no Dock icon and no menu bar. Opening the island for a moment shows where it lives.
            let key = "introductionShown"
            if UserDefaults.standard.bool(forKey: key) {
                island.peek(for: 2)
            } else {
                // The first time, the details come up, so the limits are seen before the island is trusted.
                UserDefaults.standard.set(true, forKey: key)
                island.setDetailsShown(true)
                island.peek(for: 12)
            }
        }
    }

    /// Opening the app again while it runs shows where the island is.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        island?.peek(for: 2)
        return false
    }

    /// With the island there is always something on screen, so closing a window does not quit.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { island == nil }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationDidResignActive(_ notification: Notification) { Foreground.forget() }

    // MARK: Island and windows

    @discardableResult
    func openIsland(isProtected: Bool = true) -> IslandController {
        if let island { return island }
        let created = IslandController(isProtected: isProtected)
        created.menuProvider = { [weak self] island in self?.commandMenu(for: island) ?? NSMenu() }
        created.onClose = { [weak self, weak created] in
            guard let self, let created else { return }
            self.island = nil
            self.session?.surfaceClosed(created)
            NSApp.terminate(nil)
        }
        island = created
        created.show()
        return created
    }

    @discardableResult
    func openPane(_ kind: PaneController.Kind, frame: NSRect? = nil, isProtected: Bool = true) -> PaneController {
        let size = kind == .note ? NSSize(width: 480, height: 360) : NSSize(width: 860, height: 600)
        let pane = PaneController(kind: kind, frame: frame ?? nextFrame(size), isProtected: isProtected)
        pane.menuProvider = { [weak self] pane in self?.commandMenu(for: pane) ?? NSMenu() }
        pane.onClose = { [weak self] closed in
            self?.panes.removeAll { $0 === closed }
            self?.session?.surfaceClosed(closed)
            // Once the window is gone: with only the island left, the app that was in front gets its place back.
            DispatchQueue.main.async { Foreground.giveBack() }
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

    /// The island or window a keyboard shortcut applies to.
    private var currentSurface: ContentSurface? {
        if let island, island.pane.window.isKeyWindow { return island }
        if let pane = panes.first(where: { $0.pane.window.isKeyWindow }) ?? panes.first(where: { $0.pane.window.isMainWindow }) { return pane }
        return island ?? panes.last
    }

    /// The island or window a command is meant for: the one whose menu it was chosen from, or the current one.
    private func surface(for sender: Any?) -> ContentSurface? {
        ((sender as? NSMenuItem)?.representedObject as? ContentSurface) ?? currentSurface
    }

    // MARK: Commands

    @objc private func newNote() {
        openPane(.note)
        Foreground.take()
    }

    @objc private func newWeb() {
        openPane(.web)
        Foreground.take()
    }

    @objc private func insertFile(_ sender: Any?) {
        let chosen = surface(for: sender)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.rtfd, .rtf, .plainText, .image]
        panel.sharingType = .none
        Foreground.take()
        defer { Foreground.giveBack() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target: ContentSurface = chosen?.textView != nil ? chosen! : openPane(.note)
        target.insertFile(url)
    }

    @objc private func saveNote(_ sender: Any?) {
        guard let chosen = surface(for: sender), let textView = chosen.textView else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.rtfd]
        panel.nameFieldStringValue = Strings.savedNoteName
        panel.sharingType = .none
        let save: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do { try textView.saveRTFD(to: url) } catch { NSApp.presentError(error) }
        }
        Foreground.take()
        if chosen is PaneController {
            panel.beginSheetModal(for: chosen.pane.window, completionHandler: save)
        } else {
            // The island has no title bar to hang a sheet from.
            save(panel.runModal())
            Foreground.giveBack()
        }
    }

    @objc private func toggleProtection(_ sender: Any?) {
        guard let chosen = surface(for: sender) else { return }
        chosen.setProtected(!chosen.pane.isProtected)
    }

    @objc private func toggleKeepOnTop(_ sender: Any?) {
        guard let chosen = surface(for: sender) else { return }
        chosen.setPinned(!chosen.isPinned)
    }

    @objc private func showNotePage() { island?.showPage(.note) }

    @objc private func showWebPage() { island?.showPage(.web) }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let size = IslandController.Size(rawValue: sender.identifier?.rawValue ?? "") else { return }
        island?.setSize(size)
    }

    @objc private func toggleStateWhenClosed() {
        guard let island else { return }
        island.setShowsStateWhenClosed(!island.showsStateWhenClosed)
    }

    /// ⌘W: a window closes, the island folds away.
    @objc private func closeCurrent(_ sender: Any?) {
        if let island, island.pane.window.isKeyWindow {
            island.dismiss()
        } else {
            NSApp.keyWindow?.performClose(sender)
        }
    }

    @objc private func showAbout() {
        Foreground.take()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: offairVersion, .version: "", .credits: AppDelegate.aboutCredits(appName: Strings.appName),
        ])
    }

    /// The About panel links to the project. A build under another name also says what it is built from.
    static func aboutCredits(appName: String) -> NSAttributedString {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: centered,
        ]
        let credits = NSMutableAttributedString()
        if appName != Strings.projectName {
            credits.append(NSAttributedString(string: Strings.builtFrom + "\n", attributes: plain))
        }
        var link = plain
        link[.link] = Strings.projectURL
        let shown = (Strings.projectURL.host ?? "") + Strings.projectURL.path
        credits.append(NSAttributedString(string: shown, attributes: link))
        return credits
    }

    @objc private func openHelp() { NSWorkspace.shared.open(PaneController.helpURL) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let chosen = surface(for: item)
        switch item.action {
        case #selector(toggleProtection(_:)):
            item.state = chosen?.pane.isProtected == true ? .on : .off
            return chosen != nil
        case #selector(toggleKeepOnTop(_:)):
            item.state = chosen?.isPinned == true ? .on : .off
            return chosen != nil
        case #selector(saveNote(_:)):
            return chosen?.textView != nil
        case #selector(showNotePage):
            item.state = island?.page == .note ? .on : .off
            return island != nil
        case #selector(showWebPage):
            item.state = island?.page == .web ? .on : .off
            return island != nil
        case #selector(toggleStateWhenClosed):
            item.state = island?.showsStateWhenClosed == true ? .on : .off
            return island != nil
        case #selector(chooseSize(_:)):
            item.state = island?.size.rawValue == item.identifier?.rawValue ? .on : .off
            return island != nil
        default:
            return true
        }
    }

    // MARK: Menus

    private func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, mine: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        if mine { item.target = self }
        return item
    }

    /// The menu behind the "more" button of the island and of each window.
    /// The app shows no menu bar, so this is where its commands can be found.
    func commandMenu(for surface: ContentSurface) -> NSMenu {
        let menu = NSMenu()
        let onIsland = surface is IslandController

        func add(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
            let entry = item(title, action, key, modifiers, mine: true)
            entry.representedObject = surface
            menu.addItem(entry)
        }

        if onIsland {
            add(Strings.pageNote, #selector(showNotePage))
            add(Strings.pageWeb, #selector(showWebPage))
            menu.addItem(.separator())
        }
        if surface.textView != nil {
            add(Strings.insertFile, #selector(insertFile(_:)), "o")
            add(Strings.saveAs, #selector(saveNote(_:)), "s")
            menu.addItem(.separator())
        }
        add(Strings.hideFromSharing, #selector(toggleProtection(_:)), "h", [.command, .shift])
        add(onIsland ? Strings.keepOpen : Strings.keepOnTop, #selector(toggleKeepOnTop(_:)), "t", [.command, .shift])
        if onIsland {
            let sizes = NSMenu()
            for (size, title) in [(IslandController.Size.small, Strings.sizeSmall), (.medium, Strings.sizeMedium), (.large, Strings.sizeLarge)] {
                let entry = item(title, #selector(chooseSize(_:)), mine: true)
                entry.identifier = NSUserInterfaceItemIdentifier(size.rawValue)
                sizes.addItem(entry)
            }
            let holder = NSMenuItem(title: Strings.size, action: nil, keyEquivalent: "")
            holder.submenu = sizes
            menu.addItem(holder)
            if island?.geometry.hasNotch == true {
                add(Strings.showStateWhenClosed, #selector(toggleStateWhenClosed))
            }
        }
        menu.addItem(.separator())
        add(Strings.newNoteWindow, #selector(newNote), "n")
        add(Strings.newWeb, #selector(newWeb), "n", [.command, .shift])
        menu.addItem(.separator())
        add(Strings.helpOnline, #selector(openHelp))
        add(Strings.about, #selector(showAbout))
        menu.addItem(item(Strings.quit, #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    /// The main menu is never shown, because the app is an accessory. It is still what makes the keyboard shortcuts work.
    private func buildMenu() {
        let main = NSMenu()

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
            item(Strings.about, #selector(showAbout), mine: true),
            .separator(),
            item(Strings.quit, #selector(NSApplication.terminate(_:)), "q"),
        ])
        add(Strings.file, [
            item(Strings.newNoteWindow, #selector(newNote), "n", mine: true),
            item(Strings.newWeb, #selector(newWeb), "n", [.command, .shift], mine: true),
            .separator(),
            item(Strings.insertFile, #selector(insertFile(_:)), "o", mine: true),
            item(Strings.saveAs, #selector(saveNote(_:)), "s", mine: true),
            .separator(),
            item(Strings.closeWindow, #selector(closeCurrent(_:)), "w", mine: true),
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
            item(Strings.hideFromSharing, #selector(toggleProtection(_:)), "h", [.command, .shift], mine: true),
            item(Strings.keepOnTop, #selector(toggleKeepOnTop(_:)), "t", [.command, .shift], mine: true),
        ])
        NSApp.windowsMenu = add(Strings.window, [
            item(Strings.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(Strings.zoom, #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.helpMenu = add(Strings.help, [item(Strings.helpOnline, #selector(openHelp), mine: true)])
        NSApp.mainMenu = main
    }
}
