import AppKit
import OffAir
import OffAirKit

/// The app's protected settings window. All AI tools share the same OpenAI key and GPT model.
@MainActor
final class SettingsTool: NSObject, OffAirTool {
    static let manifest = ToolManifest(
        id: "settings",
        name: ["en": "AI Settings", "zh-Hans": "AI 设置", "ja": "AI 設定"],
        symbol: "gearshape",
        window: ToolManifest.WindowLayout(defaultSize: NSSize(width: 490, height: 340), minimumSize: NSSize(width: 450, height: 330)))

    let keyField = NSSecureTextField()
    let state = NSTextField(labelWithString: "")
    let save = NSButton(title: Strings.tr("Save", "保存", "保存"), target: nil, action: nil)
    let remove = NSButton(title: Strings.removeKey, target: nil, action: nil)
    let model = TaskMenu()
    let check = NSButton(title: Strings.checkKey, target: nil, action: nil)
    let result = NSTextField(wrappingLabelWithString: "")

    private let compact: Bool
    private let service: AIService
    private var provider: OpenAIProvider? { service.provider(id: OpenAIProvider.providerID) as? OpenAIProvider }
    private var pending: Task<Void, Never>?
    private var listed: [String]?

    convenience init(context: ToolContext) {
        self.init(context: context, service: .shared)
    }

    init(context: ToolContext, service: AIService) {
        self.service = service
        compact = context.surface.placement == .island
        super.init()
    }

    func makeView() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = compact ? 6 : 10
        stack.edgeInsets = NSEdgeInsets(top: compact ? 10 : 18, left: 22, bottom: compact ? 10 : 18, right: 22)
        func row(_ view: NSView) {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }
        func heading(_ title: String, _ detail: NSTextField, buttons: [NSView] = []) -> NSView {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 14, weight: .semibold)
            detail.textColor = .secondaryLabelColor
            detail.font = .systemFont(ofSize: 12)
            detail.lineBreakMode = .byTruncatingTail
            detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return NSStackView(views: [label, NSView(), detail] + buttons)
        }

        keyField.placeholderString = Strings.keyPlaceholder
        keyField.setAccessibilityLabel(Strings.keyLabel)
        keyField.cell?.sendsActionOnEndEditing = false
        keyField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        keyField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        keyField.target = self
        keyField.action = #selector(saveKey)
        for (button, action) in [(save, #selector(saveKey)), (remove, #selector(removeKey)), (check, #selector(checkKey))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        remove.controlSize = .small
        remove.isHidden = true
        check.isEnabled = false
        row(heading(Strings.keyLabel, state, buttons: [remove]))
        let entry = NSStackView(views: [keyField, save])
        row(entry)
        stack.setCustomSpacing(compact ? 8 : 18, after: entry)

        let divider = NSBox()
        divider.boxType = .separator
        row(divider)
        stack.setCustomSpacing(compact ? 8 : 16, after: divider)

        row(heading(Strings.modelLabel, NSTextField(labelWithString: Strings.modelScope)))
        model.setAccessibilityLabel(Strings.modelLabel)
        model.heading = Strings.modelLabel
        model.controlSize = compact ? .small : .regular
        for group in OpenAIProvider.modelGroups {
            for id in group {
                model.addItem(withTitle: Strings.modelTitle(id))
                model.lastItem?.representedObject = id
                model.lastItem?.toolTip = id
            }
        }
        model.onChange = { [weak self] in self?.chooseModel() }
        model.isEnabled = provider != nil
        if let selected = provider?.model { model.selectItem(at: model.indexOfItem(withRepresentedObject: selected)) }
        row(model)

        result.font = .systemFont(ofSize: 12)
        result.textColor = .secondaryLabelColor
        result.maximumNumberOfLines = 2
        result.lineBreakMode = .byWordWrapping
        result.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        result.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let verification = NSStackView(views: [check, result])
        row(verification)
        stack.setCustomSpacing(compact ? 8 : 16, after: verification)

        let note = NSTextField(wrappingLabelWithString: Strings.settingsNote)
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row(note)

        // The same form fits both a compact settings window and the main window's settings page.
        let container = NSView()
        let card = NSBox()
        card.boxType = .custom
        card.cornerRadius = 16
        card.borderWidth = 1
        card.borderColor = .separatorColor
        card.fillColor = NSColor.white.withAlphaComponent(0.055)
        card.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(card)
        container.addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalTo: container.widthAnchor, constant: -24)
        preferredWidth.priority = .init(490)
        NSLayoutConstraint.activate([
            preferredWidth,
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 580),
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            card.topAnchor.constraint(equalTo: stack.topAnchor),
            card.bottomAnchor.constraint(equalTo: stack.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
        refresh()
        return container
    }

    func activate() { refresh() }

    func deactivate() {
        pending?.cancel()
        keyField.stringValue = ""
    }

    private func refresh() {
        pending?.cancel()
        listed = nil
        if let selected = provider?.model { model.selectItem(at: model.indexOfItem(withRepresentedObject: selected)) }
        updateModels()
        check.isEnabled = false
        guard let provider else {
            state.stringValue = Strings.aiNoService
            save.isEnabled = false
            keyField.isEnabled = false
            return
        }
        pending = Task { [weak self] in
            let status = await provider.status()
            guard let self, !Task.isCancelled else { return }
            switch status {
            case .ready: self.state.stringValue = Strings.keyStored
            case .missingKey: self.state.stringValue = Strings.keyMissing
            default: self.state.stringValue = Strings.keyUnreadable
            }
            self.remove.isHidden = status == .missingKey
            self.check.isEnabled = status == .ready
        }
    }

    // MARK: Changes

    @objc private func saveKey() {
        let value = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        keyField.stringValue = ""
        guard !value.isEmpty else { return }
        // Catch common paste mistakes locally. Only OpenAI can verify a key.
        guard value.hasPrefix("sk-"), value.count > 3, !value.hasPrefix("sk-ant-"), !value.hasPrefix("sk-or-"),
              !value.contains(where: \.isWhitespace) else {
            result.stringValue = Strings.keyFormat
            return
        }
        store(value)
    }

    @objc private func removeKey() {
        keyField.stringValue = ""
        store(nil)
    }

    private func store(_ value: String?) {
        guard let secrets = service.secrets else { return }
        do {
            try secrets.setSecret(value, for: OpenAIProvider.keyAccount)
            refresh()
        } catch {
            result.stringValue = Strings.tr("Couldn’t update Keychain.", "无法更新钥匙串。", "キーチェーンを更新できませんでした。")
        }
    }

    @objc private func chooseModel() {
        guard let item = model.selectedItem, item.isEnabled, let id = item.representedObject as? String,
              OpenAIProvider.suggestedModels.contains(id) else { return }
        service.settings.setModel(id == OpenAIProvider.defaultModel ? nil : id, for: OpenAIProvider.providerID)
        if listed != nil { updateModels() }
    }

    /// Only an explicit check contacts OpenAI. A late reply must not apply to a replacement key.
    @objc private func checkKey() {
        guard let provider, check.isEnabled else { return }
        pending?.cancel()
        check.isEnabled = false
        result.stringValue = Strings.checking
        pending = Task { [weak self] in
            do {
                let models = try await provider.availableModels()
                guard let self, !Task.isCancelled else { return }
                self.listed = models
                self.updateModels()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.listed = nil
                self.updateModels()
                self.result.stringValue = Strings.describe(error)
            }
            self?.check.isEnabled = true
        }
    }

    private func updateModels() {
        for item in model.itemArray {
            guard let id = item.representedObject as? String else { continue }
            item.isEnabled = listed?.contains(id) ?? true
        }
        // Never change the user's choice or silently move them to a different price tier.
        guard let listed else { result.stringValue = ""; return }
        if listed.isEmpty { result.stringValue = Strings.noMatchingModels }
        else if model.selectedItem?.isEnabled != true { result.stringValue = Strings.modelNotListed }
        else { result.stringValue = Strings.keyAccepted(listed.count) }
    }
}
