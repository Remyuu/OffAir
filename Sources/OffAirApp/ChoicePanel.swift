import SwiftUI

/// The tool area, below the camera and any screen-sharing warning.
final class ChoiceHost: NSView {
    weak var banner: NSView?
    var onPanelChange: (() -> Void)?
    private(set) weak var panel: ChoicePanel?

    @discardableResult func dismissChoices() -> Bool {
        guard let panel else { return false }
        panel.removeFromSuperview()
        self.panel = nil
        onPanelChange?()
        return true
    }

    func present(_ menu: NSMenu, layout: ChoicePanel.Layout = .commands) {
        dismissChoices()
        let sheet = ChoicePanel(menu, layout: layout)
        panel = sheet
        sheet.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sheet)
        NSLayoutConstraint.activate([
            sheet.topAnchor.constraint(equalTo: banner?.bottomAnchor ?? topAnchor),
            sheet.bottomAnchor.constraint(equalTo: bottomAnchor),
            sheet.leadingAnchor.constraint(equalTo: leadingAnchor),
            sheet.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        onPanelChange?()
        window?.makeFirstResponder(sheet)
    }
}

extension NSView {
    var choiceHost: ChoiceHost? { self as? ChoiceHost ?? superview?.choiceHost }
}

/// Reuse command targets, validation and shortcut state without opening a menu window.
final class ChoicePanel: NSView {
    enum Layout { case commands, options, queue, shortcuts }
    private var pages: [(NSMenu, Layout)] = []
    private var grid: NSHostingView<ChoiceGrid>?
    private weak var previous: NSResponder?
    var current: NSMenu { pages.last!.0 }

    init(_ menu: NSMenu, layout: Layout) {
        super.init(frame: .zero)
        display(menu, layout)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let newWindow { previous = newWindow.firstResponder }
        else if window?.firstResponder === self { window?.makeFirstResponder(previous) }
        super.viewWillMove(toWindow: newWindow)
    }
    override func cancelOperation(_ sender: Any?) { back() }

    private func back() {
        guard pages.count > 1 else { choiceHost?.dismissChoices(); return }
        pages.removeLast()
        let page = pages.removeLast()
        display(page.0, page.1)
    }

    private func display(_ menu: NSMenu, _ layout: Layout) {
        pages.append((menu, layout))
        for item in menu.items {
            if let validator = item.target as? NSMenuItemValidation {
                item.isEnabled = validator.validateMenuItem(item)
            }
        }
        let view = ChoiceGrid(title: menu.title.isEmpty ? Strings.tipMore : menu.title,
                              items: menu.items.filter { !$0.isSeparatorItem && !$0.isHidden },
                              layout: layout, nested: pages.count > 1,
                              back: { [weak self] in self?.back() },
                              close: { [weak self] in self?.choiceHost?.dismissChoices() },
                              choose: { [weak self] in self?.choose($0) })
        grid?.removeFromSuperview()
        let content = NSHostingView(rootView: view)
        content.sizingOptions = []
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        grid = content
    }

    func choose(_ item: NSMenuItem) {
        guard item.menu === current, item.isEnabled else { return }
        if let submenu = item.submenu {
            display(submenu, submenu.title == Strings.taskShortcut ? .shortcuts : .commands)
            return
        }
        guard let action = item.action else { return }
        if let keys = item.target as? CaptureShortcuts {
            NSApp.sendAction(action, to: keys, from: item)
            pages.removeLast()
            display(keys.menu(), .shortcuts)
        } else if item.identifier == AppUpdates.toggleID {
            NSApp.sendAction(action, to: item.target, from: item)
            let page = pages.removeLast()
            display(page.0, page.1)
        } else {
            choiceHost?.dismissChoices()
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }
}

@MainActor
private struct ChoiceGrid: View {
    let title: String
    let items: [NSMenuItem]
    let layout: ChoicePanel.Layout
    let nested: Bool
    let back: () -> Void
    let close: () -> Void
    let choose: (NSMenuItem) -> Void

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                if nested {
                    Button(action: back) { Image(systemName: "chevron.left") }
                        .accessibilityLabel(Strings.tipBack)
                }
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.secondary)
                }.accessibilityLabel(Strings.tr("Close", "关闭", "閉じる"))
            }.buttonStyle(.plain).padding(.horizontal, 4).frame(height: 24)
            ScrollViewReader { proxy in
                ScrollView {
                    if layout == .shortcuts {
                        ForEach(items.indices, id: \.self) { i in
                            if items[i].action == nil {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(items[i].title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                                    HStack {
                                        let choices = items.dropFirst(i + 1).prefix { $0.action != nil }
                                        ForEach(Array(choices), id: \.self) { tile($0) }
                                    }
                                }.padding(.bottom, 6)
                            }
                        }
                    } else {
                        let count = layout == .queue ? 1 : layout == .options ? min(3, max(1, items.count)) : 2
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: count), spacing: 7) {
                            ForEach(items, id: \.self) { tile($0).id($0) }
                        }
                    }
                }.onAppear {
                    if layout == .queue || layout == .options, let selected = items.first(where: { $0.state == .on }) {
                        proxy.scrollTo(selected, anchor: .center)
                    }
                }
            }
        }
        .padding(12).frame(maxWidth: 540, maxHeight: 400, alignment: .top)
        .background(Color(white: 0.075), in: RoundedRectangle(cornerRadius: 17))
        .padding(.horizontal, 8).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.94))
        .environment(\.colorScheme, .dark)
    }

    private func tile(_ item: NSMenuItem) -> some View {
        let selected = item.state == .on
        let commands = layout == .commands
        return Button { choose(item) } label: {
            HStack(spacing: 5) {
                if commands, let image = item.image {
                    Image(nsImage: image).renderingMode(.template).foregroundStyle(Color(red: 0.66, green: 0.78, blue: 1))
                }
                Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(commands ? 2 : 1)
                    .minimumScaleFactor(0.83).multilineTextAlignment(.leading)
                if commands || layout == .queue { Spacer(minLength: 0) }
                if item.submenu != nil { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                else if selected { Image(systemName: "checkmark").font(.caption.bold()) }
            }.padding(.horizontal, 7).frame(maxWidth: .infinity).frame(height: commands ? 39 : 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(TileStyle(selected: selected)).disabled(!item.isEnabled)
        .opacity(item.isEnabled ? 1 : 0.42)
    }

    private struct TileStyle: ButtonStyle {
        let selected: Bool
        @State private var hover = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.foregroundStyle(selected ? Color.black : Color.white)
                .background(selected ? Color(red: 0.65, green: 0.76, blue: 1) :
                    Color.white.opacity(configuration.isPressed ? 0.25 : hover ? 0.16 : 0.075),
                    in: RoundedRectangle(cornerRadius: 9))
                .onHover { hover = $0 }
        }
    }
}
