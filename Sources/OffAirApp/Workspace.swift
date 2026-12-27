import AppKit
import OffAirKit

/// The island and the main window have separate tools. The main window retains one
/// page per destination until it closes, including a separate queue for each template.
@MainActor
final class Workspace: NSObject {
    enum Destination: Hashable {
        case store, settings, tool(String), template(String)
        @MainActor static let usage = Self.tool(UsageTool.manifest.id)
    }

    static let defaultSize = NSSize(width: 810, height: 666)
    let pane: PaneController
    private(set) var current: Destination = .store
    private var pages: [Destination: PanePage] = [:]
    private var history: [Destination] = []
    private let catalog: PluginCatalog
    private let ai: AIService
    private let back = SymbolButton(symbol: "chevron.left", tip: Strings.tipBack)
    private let store = WorkbenchButton(title: PluginStoreTool.manifest.localizedName, target: nil, action: nil)
    private let usage = WorkbenchButton(title: Strings.paletteUsage, target: nil, action: nil)
    private let settings = WorkbenchButton(title: SettingsTool.manifest.localizedName, target: nil, action: nil)

    init(catalog: PluginCatalog, ai: AIService, frame: NSRect) {
        self.catalog = catalog
        self.ai = ai
        let bar = NSStackView(views: [back, store, usage, settings])
        bar.spacing = 3
        bar.alignment = .centerY
        for button in [store, usage, settings] { button.controlSize = .small }
        pane = PaneController(manifest: PluginStoreTool.manifest, frame: frame, ai: ai, navigation: bar) {
            PluginStoreTool(context: $0, catalog: catalog)
        }
        super.init()
        pages[.store] = pane.page
        back.target = self
        back.action = #selector(goBack)
        for button in [store, usage, settings] {
            button.target = self
            button.action = #selector(navigate(_:))
        }
        updateBar()
    }

    private func updateBar() {
        back.isEnabled = !history.isEmpty
        usage.isHidden = !canShow(.usage)
        let compact = !pane.page.items.isEmpty
        for (button, destination, symbol) in [(store, Destination.store, PluginStoreTool.manifest.symbol),
                                              (usage, .usage, UsageTool.manifest.symbol),
                                              (settings, .settings, SettingsTool.manifest.symbol)] {
            button.configure(symbol, style: current == destination ? .secondary : .quiet, iconOnly: compact)
            button.setAccessibilitySelected(current == destination)
        }
        pane.fitToolbar()
    }

    @objc private func navigate(_ sender: NSButton) {
        show(sender === store ? .store : sender === usage ? .usage : .settings)
    }

    @objc func goBack() {
        if let previous = history.last { visit(previous, returning: true) }
    }

    private func canShow(_ destination: Destination) -> Bool {
        switch destination {
        case .store, .settings: return true
        case .tool(let id): return catalog.registry.available.contains { $0.manifest.id == id }
        case .template(let id): return canShow(.tool("solve")) && catalog.tasks.contains { $0.id == id }
        }
    }

    func refresh() {
        if !canShow(current) { show(.store) }
        history.removeAll { !canShow($0) }
        // A removed template must not be reused if a different file is installed with the same ID.
        for case let .template(id) in pages.keys where !catalog.tasks.contains(where: { $0.id == id }) {
            pages.removeValue(forKey: .template(id))
        }
        updateBar()
    }

    @discardableResult
    func show(_ destination: Destination) -> Bool { visit(destination, returning: false) }

    @discardableResult
    private func visit(_ destination: Destination, returning: Bool) -> Bool {
        guard canShow(destination), pane.pane.window.attachedSheet == nil else { return false }
        guard current != destination else {
            return destination != .settings || pane.pane.setProtected(true)
        }
        guard let page = pages[destination] ?? makePage(destination), pane.display(page) else { return false }
        pages[destination] = page
        history.removeAll { $0 == destination }
        if !returning { history.append(current) }
        current = destination
        updateBar()
        return true
    }

    private func makePage(_ destination: Destination) -> PanePage? {
        switch destination {
        case .store: return pages[.store]
        case .settings:
            return pane.makePage(SettingsTool.manifest) { SettingsTool(context: $0, service: ai) }
        case .tool(let id):
            guard let tool = catalog.registry.tool(id: id) else { return nil }
            return pane.makePage(tool.manifest) { tool.init(context: $0) }
        case .template(let id):
            guard let task = catalog.tasks.first(where: { $0.id == id }) else { return nil }
            let page = pane.makePage(SolveTool.manifest) { SolveTool(context: $0) }
            // Configure only after makeView has installed the options and the queue.
            _ = page.view
            (page.tool as? SolveTool)?.configure(plugin: task)
            return page
        }
    }
}
