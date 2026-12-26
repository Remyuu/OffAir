import AppKit
import OffAir
import OffAirKit

/// Where the user enters the keys of the services and chooses which one the tools ask.
///
/// It is shown like a tool, in a window that is hidden from screen sharing: a key that is pasted in
/// while the screen is shared is not seen by the audience. It is not in the registry, so the island
/// does not list it. The app opens it from its menu.
@MainActor
final class SettingsTool: NSObject, OffAirTool, NSComboBoxDelegate {
    static let manifest = ToolManifest(
        id: "settings",
        name: ["en": "AI Settings", "zh-Hans": "AI 设置", "ja": "AI 設定"],
        symbol: "gearshape",
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 500, height: 470), minimumSize: NSSize(width: 460, height: 440)))

    /// What the settings know about a service that is reached with a key.
    private struct KeyedService {
        let id: String
        let account: String
        let defaultModel: String
        let models: [String]
    }

    private static let keyed = [
        KeyedService(id: AnthropicProvider.providerID, account: AnthropicProvider.keyAccount,
                     defaultModel: AnthropicProvider.defaultModel, models: AnthropicProvider.suggestedModels),
        KeyedService(id: OpenAIProvider.providerID, account: OpenAIProvider.keyAccount,
                     defaultModel: OpenAIProvider.defaultModel, models: OpenAIProvider.suggestedModels),
    ]

    /// The controls of one service.
    @MainActor
    final class Section {
        let keyField = NSSecureTextField()
        let state = NSTextField(labelWithString: "")
        let remove = NSButton(title: Strings.removeKey, target: nil, action: nil)
        let model = NSComboBox()
        let check = NSButton(title: Strings.checkKey, target: nil, action: nil)
        let result = NSTextField(wrappingLabelWithString: "")
    }

    let chooser = NSPopUpButton()
    private(set) var sections: [String: Section] = [:]
    private let service: AIService

    convenience init(context: ToolContext) {
        self.init(context: context, service: .shared)
    }

    init(context: ToolContext, service: AIService) {
        self.service = service
        super.init()
    }

    private var services: [KeyedService] {
        SettingsTool.keyed.filter { service.provider(id: $0.id) != nil }
    }

    // MARK: View

    func makeView() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)

        for provider in service.providers {
            chooser.addItem(withTitle: provider.name)
            chooser.lastItem?.identifier = NSUserInterfaceItemIdentifier(provider.id)
        }
        chooser.target = self
        chooser.action = #selector(chooseService)
        if let current = service.current, let index = service.providers.firstIndex(where: { $0.id == current.id }) {
            chooser.selectItem(at: index)
        }
        let choice = NSStackView(views: [label(Strings.toolsAsk), chooser])
        choice.orientation = .horizontal
        choice.spacing = 8
        stack.addArrangedSubview(choice)

        for known in services {
            guard let provider = service.provider(id: known.id) else { continue }
            let section = Section()
            sections[known.id] = section
            let identifier = NSUserInterfaceItemIdentifier(known.id)

            section.keyField.placeholderString = Strings.keyPlaceholder
            section.keyField.identifier = identifier
            section.keyField.target = self
            section.keyField.action = #selector(saveKey(_:))
            section.keyField.cell?.sendsActionOnEndEditing = false
            section.keyField.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
            section.state.textColor = .secondaryLabelColor
            section.state.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            for (button, action) in [(section.remove, #selector(removeKey(_:))), (section.check, #selector(checkKey(_:)))] {
                button.identifier = identifier
                button.target = self
                button.action = action
                button.controlSize = .small
                button.bezelStyle = .rounded
            }
            section.model.identifier = identifier
            section.model.addItems(withObjectValues: known.models)
            section.model.stringValue = provider.model
            section.model.placeholderString = known.defaultModel
            section.model.completes = false
            section.model.delegate = self
            section.model.target = self
            section.model.action = #selector(chooseModel(_:))
            section.result.textColor = .secondaryLabelColor
            section.result.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            section.result.preferredMaxLayoutWidth = 320

            let title = NSTextField(labelWithString: provider.name)
            title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
            let stored = NSStackView(views: [section.state, section.remove])
            stored.spacing = 8
            let grid = NSGridView(views: [
                [label(Strings.keyLabel), section.keyField],
                [NSGridCell.emptyContentView, stored],
                [label(Strings.modelLabel), section.model],
                [NSGridCell.emptyContentView, section.check],
                [NSGridCell.emptyContentView, section.result],
            ])
            grid.rowAlignment = .firstBaseline
            grid.rowSpacing = 6
            grid.columnSpacing = 8
            grid.column(at: 0).xPlacement = .trailing

            let box = NSStackView(views: [title, grid])
            box.orientation = .vertical
            box.alignment = .leading
            box.spacing = 8
            stack.addArrangedSubview(box)
        }

        let note = NSTextField(wrappingLabelWithString: Strings.settingsNote)
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(note)
        note.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -40).isActive = true

        // The form keeps its size at the top of the window. What the window has beyond it stays empty.
        let container = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
        ])
        refresh()
        return container
    }

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    /// The window came to the front: a key may have been changed elsewhere since.
    func activate() { refresh() }

    /// Says for each service whether a key is stored. The key itself is never shown.
    func refresh() {
        for known in services {
            guard let provider = service.provider(id: known.id), let section = sections[known.id] else { continue }
            Task {
                let status = await provider.status()
                switch status {
                case .ready:
                    section.state.stringValue = Strings.keyStored
                    section.remove.isHidden = false
                    section.check.isEnabled = true
                case .missingKey:
                    section.state.stringValue = Strings.keyMissing
                    section.remove.isHidden = true
                    section.check.isEnabled = false
                default:
                    section.state.stringValue = Strings.keyUnreadable
                    section.remove.isHidden = false
                    section.check.isEnabled = false
                }
            }
        }
    }

    // MARK: Changes

    /// The service a control belongs to. Each control carries the service's identifier.
    private func keyedService(of sender: NSView) -> KeyedService? {
        services.first { $0.id == sender.identifier?.rawValue }
    }

    @objc private func chooseService() {
        guard let id = chooser.selectedItem?.identifier?.rawValue else { return }
        service.select(id)
    }

    /// Return in the key field stores what was typed and empties the field.
    @objc func saveKey(_ sender: NSTextField) {
        let typed = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let known = keyedService(of: sender), !typed.isEmpty else { return }
        store(typed, known)
        sender.stringValue = ""
    }

    @objc func removeKey(_ sender: NSButton) {
        guard let known = keyedService(of: sender) else { return }
        store(nil, known)
    }

    private func store(_ key: String?, _ known: KeyedService) {
        let section = sections[known.id]
        section?.result.stringValue = ""
        do {
            guard let secrets = service.secrets else { return }
            try secrets.setSecret(key, for: known.account)
            refresh()
        } catch {
            section?.result.stringValue = "\(error)"
        }
    }

    @objc func chooseModel(_ sender: NSComboBox) {
        guard let known = keyedService(of: sender) else { return }
        let name = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // The default is not written down, so that a later version's default takes effect.
        service.settings.setModel(name == known.defaultModel ? nil : name, for: known.id)
        if name.isEmpty { sender.stringValue = known.defaultModel }
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        guard let box = notification.object as? NSComboBox, box.indexOfSelectedItem >= 0,
              let name = box.itemObjectValue(at: box.indexOfSelectedItem) as? String else { return }
        // The text of the box changes after this notification, so the chosen entry is taken from the list.
        box.stringValue = name
        chooseModel(box)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if let box = notification.object as? NSComboBox { chooseModel(box) }
    }

    /// Asks the service whether it accepts the stored key.
    @objc func checkKey(_ sender: NSButton) {
        guard let known = keyedService(of: sender), let provider = service.provider(id: known.id), let section = sections[known.id] else { return }
        section.result.stringValue = Strings.checking
        section.check.isEnabled = false
        Task {
            do {
                try await provider.verify()
                section.result.stringValue = Strings.keyAccepted
            } catch {
                section.result.stringValue = Strings.describe(error)
            }
            section.check.isEnabled = true
        }
    }
}
