import AppKit
import OffAir
import OffAirKit

/// The commands of the tool in front, as a menu.
///
/// It sits in the main menu, which is never seen, and is what makes the shortcuts of a tool's commands work.
/// It is filled when a key is pressed, not before, because the tool in front changes.
///
/// AppKit does not call `menuNeedsUpdate(_:)` when it looks for a key equivalent (seen on macOS 27.2).
/// It does ask `menuHasKeyEquivalent`, so the menu is filled there as well; answering `false` makes
/// AppKit go on to match the key against the items, which are the tool's by then.
@MainActor
final class ToolCommandMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: Strings.tool)
    /// Says which tool is in front.
    var currentTool: () -> OffAirTool? = { nil }

    override init() {
        super.init()
        menu.delegate = self
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        currentTool()?.menuItems().forEach(menu.addItem)
    }

    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool {
        menuNeedsUpdate(menu)
        return false
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var panes: [PaneController] = []
    private(set) var island: IslandController?
    private let session: ShowSession?
    /// The tools the app offers.
    let registry: ToolRegistry
    /// The models the tools may ask.
    let ai: AIService
    private let toolCommands = ToolCommandMenu()
    private var updates: AppUpdates?
    private lazy var captureShortcuts = CaptureShortcuts { [weak self] in self?.capture($0) }
    private(set) var workspace: Workspace?
    private weak var fileMenu: NSMenu?
    private let catalog: PluginCatalog

    /// The shortcuts for opening tools. They belong to the app, not to the tools, so that two tools cannot ask for the same one.
    private static let toolShortcuts: [String: (key: String, modifiers: NSEvent.ModifierFlags)] = [
        "note": ("n", .command),
        "web": ("n", [.command, .shift]),
        "solve": ("n", [.command, .control]),
    ]

    /// - Parameters:
    ///   - show: Options of `offair show`, or `nil` when the app was simply opened.
    ///   - registry: Where the tools come from. Leave out to use the app's.
    ///   - ai: The models the tools may ask. Leave out to use the app's, with keys from the keychain.
    init(show: ShowOptions?, registry: ToolRegistry? = nil, ai: AIService? = nil) {
        session = show.map(ShowSession.init)
        self.registry = registry ?? BuiltInTools.registry
        catalog = PluginCatalog(registry: self.registry)
        let models = ai ?? AIService.shared
        if ai == nil { models.usage = .shared }
        self.ai = models
        super.init()
        toolCommands.currentTool = { [weak self] in self?.currentSurface?.currentTool }
        if models.providers.isEmpty {
            // Keys are filed under the app's identifier: a build under another name keeps its own.
            let identifier = Strings.bundleInfo(executable: Bundle.main.executableURL)?["CFBundleIdentifier"] as? String
            models.addAPIProviders(secrets: KeychainStore(service: identifier ?? "io.github.remyuu.offair"))
        }
        catalog.launch = { [weak self] destination, placement in
            guard let self else { return }
            if case .template = destination, self.registry.disabled.contains("solve") {
                self.catalog.notice = Strings.tr("Enable AI Workbench first.", "请先启用 AI 工作台。", "AI ワークスペースを有効にしてください。")
                return
            }
            if placement == .island { self.showPreferred(destination) }
            else { self.showWorkspace(destination) }
        }
        catalog.changed = { [weak self] in self?.refreshPlugins() }
        models.showSettings = { [weak self] in self?.showAISettings() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        // Menus, dialogs and popovers of this app stay out of screen sharing as well.
        OffAirGuard.shared.start()
        if let session {
            session.start(in: self)
        } else {
            let island = openIsland()
            if AppUpdates.isSupported(Bundle.main.infoDictionary) {
                updates = AppUpdates { [weak island] available in island?.setUpdateAvailable(available) }
                updates?.start()
            }
            if registry.available.contains(where: { $0.manifest.id == "solve" }) { captureShortcuts.restore() }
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
        let created = IslandController(isProtected: isProtected, registry: registry, ai: ai)
        created.catalog = catalog
        created.openStore = { [weak self] in self?.showWorkspace(.store) }
        created.openWorkspace = { [weak self] id in self?.showWorkspace(.tool(id)) }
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

    /// Opens a window for a tool.
    @discardableResult
    func openPane(_ tool: OffAirTool.Type, frame: NSRect? = nil, isProtected: Bool = true) -> PaneController {
        adopt(PaneController(tool: tool, frame: frame ?? nextFrame(tool.manifest.window.defaultSize), isProtected: isProtected, ai: ai))
    }

    /// All interactive launchers share this one window. Scripted windows are independent.
    @discardableResult
    func showWorkspace(_ destination: Workspace.Destination) -> PaneController {
        Foreground.take()
        if let workspace {
            let window = workspace.pane.pane.window
            if window.isMiniaturized { window.deminiaturize(nil) }
            if !workspace.show(destination) { NSSound.beep() }
            workspace.pane.show()
            return workspace.pane
        }
        let created = Workspace(catalog: catalog, ai: ai, frame: nextFrame(Workspace.defaultSize))
        workspace = created
        if !created.show(destination) { NSSound.beep() }
        return adopt(created.pane)
    }

    /// Commands prefer the island. The window tab and standalone commands opt into larger surfaces.
    func showPreferred(_ destination: Workspace.Destination) {
        if case .tool(let id) = destination, registry.tool(id: id)?.manifest.surface == .windowOnly {
            showWorkspace(destination)
        } else if let island {
            island.showPage(destination)
            island.peek(for: 4)
            island.focusContent()
        } else {
            showWorkspace(destination)
        }
    }

    func showAISettings() { showPreferred(.settings) }

    /// Takes a new window into the app's care and shows it.
    private func adopt(_ pane: PaneController) -> PaneController {
        pane.menuProvider = { [weak self] pane in self?.commandMenu(for: pane) ?? NSMenu() }
        pane.onClose = { [weak self] closed in
            if self?.workspace?.pane === closed { self?.workspace = nil }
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

    @objc private func openTool(_ sender: NSMenuItem) {
        guard let id = sender.identifier?.rawValue else { return }
        if sender.representedObject is PaneController { showWorkspace(.tool(id)) }
        else { showPreferred(.tool(id)) }
    }

    /// Only an explicit request for an independent copy creates another window.
    @objc private func newWindow(_ sender: NSMenuItem) {
        guard let id = sender.identifier?.rawValue,
              let tool = registry.available.first(where: { $0.manifest.id == id }) else { return }
        Foreground.take()
        openPane(tool)
    }

    @objc private func chooseWindowTool(_ sender: NSMenuItem) {
        (surface(for: sender) as? IslandController)?.showPalette(.window)
    }

    @objc private func toggleProtection(_ sender: Any?) {
        guard let chosen = surface(for: sender) else { return }
        chosen.setProtected(!chosen.pane.isProtected)
    }

    @objc private func toggleKeepOnTop(_ sender: Any?) {
        guard let chosen = surface(for: sender) else { return }
        chosen.setPinned(!chosen.isPinned)
    }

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

    @objc private func openReleases() { NSWorkspace.shared.open(Strings.projectURL.appendingPathComponent("releases")) }

    @objc private func showStore() { showPreferred(.store) }

    private func refreshPlugins() {
        island?.refreshTools()
        workspace?.refresh()
        if let fileMenu {
            fileMenu.removeAllItems()
            workspaceItems().forEach(fileMenu.addItem)
            fileMenu.addItem(.separator())
            fileMenu.addItem(item(Strings.closeWindow, #selector(closeCurrent(_:)), "w", mine: true))
        }
        if registry.disabled.contains("solve") {
            captureShortcuts.disable()
        }
        for pane in panes {
            pane.setEnabled(!registry.disabled.contains(pane.manifest.id))
        }
    }

    @objc private func openAISettings() { showAISettings() }

    func capture(_ mode: CaptureMode) {
        guard let island, NSApp.modalWindow == nil, !registry.disabled.contains("solve") else { return }
        if let pane = panes.first(where: { $0.pane.window.isKeyWindow }),
           let workbench = pane.currentTool as? SolveTool {
            workbench.capture(mode)
            return
        }
        // Restore an explicitly hidden app without taking focus from the question.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        island.showTool("solve")
        island.peek(for: 6)
        (island.currentTool as? SolveTool)?.capture(mode)
    }

    @objc func showCaptureShortcuts(_ sender: NSView) {
        guard island != nil, !registry.disabled.contains("solve") else { return }
        sender.choiceHost?.present(captureShortcuts.menu(), layout: .shortcuts)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let chosen = surface(for: item)
        switch item.action {
        case #selector(toggleProtection(_:)):
            item.state = chosen?.pane.isProtected == true ? .on : .off
            return chosen != nil
        case #selector(toggleKeepOnTop(_:)):
            item.state = chosen?.isPinned == true ? .on : .off
            return chosen != nil
        case #selector(newWindow(_:)), #selector(openTool(_:)):
            return registry.available.contains { $0.manifest.id == item.identifier?.rawValue }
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

    /// Explicit window commands keep their placement when called from a standalone window.
    private func workspaceItems() -> [NSMenuItem] {
        registry.available.map { tool in
            let manifest = tool.manifest
            let shortcut = AppDelegate.toolShortcuts[manifest.id]
            let entry = item(manifest.localizedName, #selector(openTool(_:)), shortcut?.key ?? "", shortcut?.modifiers ?? .command, mine: true)
            entry.identifier = NSUserInterfaceItemIdentifier(manifest.id)
            entry.image = NSImage(systemSymbolName: manifest.symbol, accessibilityDescription: nil)
            return entry
        }
    }

    private func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, mine: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        if mine { item.target = self }
        return item
    }

    /// Only the current tool's commands and a few common destinations belong at the top level.
    /// The invisible main menu below remains the source of keyboard shortcuts.
    func commandMenu(for surface: ContentSurface) -> NSMenu {
        let menu = NSMenu()
        let host = surface as? IslandController

        func command(_ title: String, _ symbol: String, _ action: Selector,
                     _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let entry = item(title, action, key, modifiers, mine: true)
            entry.representedObject = surface
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return entry
        }

        func group(_ title: String, _ symbol: String, _ entries: [NSMenuItem]) {
            guard !entries.isEmpty else { return }
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            let submenu = NSMenu(title: title)
            entries.forEach(submenu.addItem)
            holder.submenu = submenu
            menu.addItem(holder)
        }

        let commands = surface.currentTool?.menuItems() ?? []
        if commands.count > 2 {
            group(Strings.toolActions, "bolt", commands)
        } else {
            commands.forEach(menu.addItem)
        }
        if host?.openWorkspace != nil {
            menu.addItem(command(Strings.workspace + "…", "macwindow", #selector(chooseWindowTool(_:))))
        } else if let pane = surface as? PaneController, pane !== workspace?.pane {
            let entries = workspaceItems()
            for item in entries { item.representedObject = pane }
            group(Strings.workspace, "macwindow", entries)
        }

        var options = [
            command(Strings.hideFromSharing, "eye.slash", #selector(toggleProtection(_:)), "h", [.command, .shift]),
            command(host == nil ? Strings.keepOnTop : Strings.keepOpen, "pin", #selector(toggleKeepOnTop(_:)), "t", [.command, .shift]),
        ]
        if let active = surface.currentTool {
            let manifest = type(of: active).manifest
            if registry.available.contains(where: { $0.manifest.id == manifest.id }) {
                options.append(.separator())
                let independent = command(Strings.newWindow(manifest), "plus.rectangle", #selector(newWindow(_:)))
                independent.identifier = NSUserInterfaceItemIdentifier(manifest.id)
                options.append(independent)
            }
        }
        if let host {
            options.append(.separator())

            for (size, title) in [(IslandController.Size.small, Strings.sizeSmall), (.medium, Strings.sizeMedium), (.large, Strings.sizeLarge)] {
                let entry = item(Strings.size + " · " + title, #selector(chooseSize(_:)), mine: true)
                entry.identifier = NSUserInterfaceItemIdentifier(size.rawValue)
                options.append(entry)
            }
            if host.geometry.hasNotch {
                options.append(.separator())
                options.append(command(Strings.showStateWhenClosed, "macbook", #selector(toggleStateWhenClosed)))
            }
        }
        if island != nil && registry.available.contains(where: { $0.manifest.id == "solve" }) {
            let shortcuts = NSMenuItem(title: Strings.taskShortcut, action: nil, keyEquivalent: "")
            shortcuts.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
            shortcuts.submenu = captureShortcuts.menu()
            options.append(shortcuts)
        }
        group(host == nil ? Strings.windowOptions : Strings.islandOptions, "slider.horizontal.3", options)

        if surface !== workspace?.pane {
            menu.addItem(.separator())
            menu.addItem(command(PluginStoreTool.manifest.localizedName, PluginStoreTool.manifest.symbol, #selector(showStore), "p", [.command, .shift]))
            menu.addItem(command(Strings.aiSettings, "gearshape", #selector(openAISettings), ","))
        }
        menu.addItem(.separator())
        let updateItems = updates?.menuItems() ?? [command(Strings.releases, "arrow.up.right", #selector(openReleases))]
        group(Strings.help, "questionmark.circle", updateItems + [
            .separator(),
            command(Strings.helpOnline, "safari", #selector(openHelp)),
            command(Strings.about, "info.circle", #selector(showAbout)),
        ])
        let quit = item(Strings.quit, #selector(NSApplication.terminate(_:)), "q")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quit)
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
            item(PluginStoreTool.manifest.localizedName, #selector(showStore), "p", [.command, .shift], mine: true),
            item(Strings.aiSettings, #selector(openAISettings), ",", mine: true),
            .separator(),
            item(Strings.quit, #selector(NSApplication.terminate(_:)), "q"),
        ])
        fileMenu = add(Strings.file, workspaceItems() + [
            NSMenuItem.separator(),
            item(Strings.closeWindow, #selector(closeCurrent(_:)), "w", mine: true),
        ])
        let toolHolder = NSMenuItem()
        toolHolder.submenu = toolCommands.menu
        main.addItem(toolHolder)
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
