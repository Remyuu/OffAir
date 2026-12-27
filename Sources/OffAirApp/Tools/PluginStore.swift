import OffAirKit
import SwiftUI
import UniformTypeIdentifiers

/// An imported task is declarative. It has no access to files, keys, scripts or alternate network hosts.
struct TaskPlugin: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let description: String
    let instruction: String

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 32_768 else { throw CocoaError(.fileReadTooLarge) }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.id.range(of: #"^[a-z][a-z0-9-]{0,47}$"#, options: .regularExpression) != nil,
              !value.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.title.count <= 42,
              !value.title.contains(where: \.isNewline), value.description.count <= 160,
              !value.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.instruction.count <= 8_000
        else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    var action: AIAction {
        AIAction(id: "task-" + id, name: ["en": title], instructions: instruction, prompt: "Apply the task to this material.")
    }
}

@MainActor
final class PluginCatalog: ObservableObject {
    private let defaults: UserDefaults
    let registry: ToolRegistry
    @Published private(set) var tasks: [TaskPlugin]
    @Published private(set) var disabled: Set<String>
    @Published var notice = ""
    var changed: (() -> Void)?
    var launch: ((Workspace.Destination, ToolPlacement) -> Void)?
    private static let base = ["note", "web"]
    static let suggestions: [TaskPlugin] = [
        TaskPlugin(id: "survey", title: Strings.tr("Survey review", "问卷整理", "アンケート整理"),
                   description: Strings.tr("Group questions, options and missing fields.", "整理题干、选项、必填项和缺失信息。", "設問・選択肢・必須項目を整理。"),
                   instruction: "Organize the survey in the source language. Preserve question numbers, group choices and identify missing required information. Return a concise plain-text list."),
        TaskPlugin(id: "minutes", title: Strings.tr("Meeting minutes", "会议纪要", "議事録"),
                   description: Strings.tr("Decisions, owners and deadlines.", "从纪要或截图中提取决策、负责人和时间。", "決定事項・担当者・期限を抽出。"),
                   instruction: "Prepare meeting notes in the source language. List decisions and next steps, with owners and dates only if given. Keep open questions separate."),
        TaskPlugin(id: "mail", title: Strings.tr("Draft reply", "邮件回复", "返信の下書き"),
                   description: Strings.tr("Turn a message into an editable draft.", "根据邮件和备注拟一份回复，供你核对。", "メールとメモから返信案を作成。"),
                   instruction: "Write a concise, polite email reply in the language of the message. Do not invent commitments. Mark facts to supply in brackets.")
    ]

    init(registry: ToolRegistry, defaults: UserDefaults = .standard) {
        self.registry = registry
        self.defaults = defaults
        tasks = (try? JSONDecoder().decode([TaskPlugin].self, from: defaults.data(forKey: "plugins.tasks") ?? Data())) ?? []
        disabled = Set(defaults.stringArray(forKey: "plugins.disabled") ?? []).subtracting(Self.base)
        registry.disabled = disabled
    }

    func canToggle(_ id: String) -> Bool { !Self.base.contains(id) && registry.tool(id: id) != nil }

    func toggle(_ id: String) {
        guard canToggle(id) else { return }
        if disabled.contains(id) { disabled.remove(id) } else { disabled.insert(id) }
        defaults.set(Array(disabled), forKey: "plugins.disabled")
        registry.disabled = disabled
        changed?()
    }

    func install(_ task: TaskPlugin) {
        guard !tasks.contains(where: { $0.id == task.id }) else {
            notice = Strings.tr("Already installed.", "已安装同名 ID 的插件。", "同じ ID が既にあります。")
            return
        }
        tasks.append(task)
        save()
    }

    func remove(_ id: String) {
        tasks.removeAll { $0.id == id }
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(tasks), forKey: "plugins.tasks")
        notice = ""
        changed?()
    }

    func importTask(_ url: URL) {
        do {
            let task = try TaskPlugin.decode(Data(contentsOf: url, options: .mappedIfSafe))
            guard !Self.suggestions.contains(where: { $0.id == task.id }) else { throw CocoaError(.fileReadCorruptFile) }
            install(task)
        } catch {
            notice = Strings.tr("Check the JSON task file and its ID.", "请检查 JSON 模板格式和插件 ID。", "JSON の形式と ID を確認してください。")
        }
    }
}

@MainActor
final class PluginStoreTool: OffAirTool {
    static let manifest = ToolManifest(id: "store", name: ["en": "Plugin Store", "zh-Hans": "插件商店", "ja": "プラグインストア"],
                                       symbol: "puzzlepiece.extension",
                                       window: .init(defaultSize: NSSize(width: 760, height: 666), minimumSize: NSSize(width: 620, height: 430)))
    private let context: ToolContext
    let catalog: PluginCatalog
    convenience init(context: ToolContext) { self.init(context: context, catalog: PluginCatalog(registry: BuiltInTools.registry)) }
    init(context: ToolContext, catalog: PluginCatalog) {
        self.context = context
        self.catalog = catalog
    }

    func makeView() -> NSView {
        let view = NSHostingView(rootView: StoreView(catalog: catalog, placement: context.surface.placement) { [weak self] in
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.allowsMultipleSelection = false
            self?.context.surface.present(panel) { [weak self] response in
                if response == .OK, let url = panel.url { self?.catalog.importTask(url) }
            }
        })
        view.sizingOptions = []
        return view
    }
}

@MainActor
private struct StoreView: View {
    @ObservedObject var catalog: PluginCatalog
    let placement: ToolPlacement
    private var inIsland: Bool { placement == .island }
    let chooseFile: () -> Void
    @State private var filter = 0
    @State private var managing = false
    @State private var query = ""
    private let accent = Color(nsColor: WorkbenchStyle.accent)
    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 10)]
    private let tr = Strings.tr

    private func subtitle(_ id: String) -> String {
        switch id {
        case "translate": return tr("Translate microphone or Mac audio.", "逐句翻译麦克风或系统声音", "マイクや Mac の音声を翻訳")
        case "interview": return tr("Draft answers based on your experience.", "结合岗位和经历生成回答", "質問と経歴から回答案を作成")
        case "solve": return tr("Capture a screen or area, or process files in batches.", "全屏或框选答题、批量处理与翻译", "全画面・範囲選択とファイルの一括処理")
        case "usage": return tr("Track tokens, cache hits and cost estimates.", "查看每日用量、缓存命中率和预估费用", "トークン、キャッシュと推定費用の推移")
        case "web": return tr("Browse reference pages while sharing.", "共享时查阅网页和资料", "画面共有中に資料を閲覧")
        case "note": return tr("Keep text and images handy.", "随手记录文字和图片", "メモと画像をすぐに参照")
        default: return ""
        }
    }

    private func matches(_ text: String, installed: Bool) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (term.isEmpty || text.localizedCaseInsensitiveContains(term)) && (filter == 0 || (filter == 1) == installed)
    }

    var body: some View {
        let tools = catalog.registry.tools.map { $0.manifest }.filter {
            matches($0.localizedName + " " + Strings.paletteName($0) + " " + subtitle($0.id),
                    installed: !catalog.disabled.contains($0.id))
        }
        let choices = catalog.tasks + PluginCatalog.suggestions.filter { task in !catalog.tasks.contains { $0.id == task.id } }
        let tasks = choices.filter { task in matches(task.title + task.description, installed: catalog.tasks.contains(task)) }
        return VStack(alignment: .leading, spacing: inIsland ? 7 : 14) {
            header
            if !catalog.notice.isEmpty {
                HStack {
                    Text(catalog.notice).foregroundStyle(.orange)
                    Spacer()
                    Button { catalog.notice = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                        .accessibilityLabel(tr("Dismiss", "关闭提示", "閉じる"))
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !tools.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            heading(tr("Built-in Tools", "内置工具", "内蔵ツール"), tools.count)
                            LazyVGrid(columns: inIsland ? [GridItem(.flexible())] : columns, spacing: inIsland ? 5 : 10) {
                                ForEach(tools.filter { $0.surface == .hidden }, id: \.id) { tool in
                                    toolCard(tool)
                                }
                            }
                            ForEach(tools.filter { $0.surface == .windowOnly }, id: \.id) { tool in
                                toolCard(tool)
                            }
                        }
                    }
                    if !tasks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            heading(tr("AI Templates", "AI 模板", "AI テンプレート"), tasks.count)
                            LazyVGrid(columns: inIsland ? [GridItem(.flexible())] : columns, spacing: inIsland ? 5 : 10) {
                                ForEach(tasks) { task in taskCard(task) }
                            }
                        }
                    }
                    if tools.isEmpty && tasks.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").font(.title).foregroundStyle(.secondary)
                            Text(tr("No matching plugins", "没有匹配的插件", "一致する項目なし"))
                            Button(tr("Show all", "查看全部", "すべて表示")) { query = ""; filter = 0 }
                        }.frame(maxWidth: .infinity).padding(.vertical, 60)
                    }
                }.padding(.bottom, 4)
            }
            Label(tr("Templates use your selected AI service.", "AI 模板使用你在设置中选择的模型服务。", "テンプレートは選択中の AI サービスを使用します。"),
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, inIsland ? 14 : 22).padding(.vertical, inIsland ? 8 : 16)
        .background(Color(nsColor: WorkbenchStyle.background)).preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: inIsland ? 6 : 16) {
            HStack(spacing: 12) {
                Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 21)).foregroundStyle(accent)
                if !inIsland {
                    Text(PluginStoreTool.manifest.localizedName).font(.system(size: 21, weight: .semibold))
                    Spacer()
                }
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(tr("Search tools and templates", "搜索工具和模板", "ツールやテンプレートを検索"), text: $query)
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel(tr("Clear search", "清空搜索", "検索をクリア"))
                    }
                }
                .padding(.horizontal, 10).frame(maxWidth: 226, minHeight: 31)
                .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
                Button(action: chooseFile) {
                    Label(tr("Import JSON", "导入 JSON", "JSON 読み込み"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(accent)
                        .padding(.horizontal, 11).frame(height: 31)
                        .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain)
            }
            HStack {
                Picker(tr("Filter", "筛选", "絞り込み"), selection: $filter) {
                    Text(tr("All", "全部", "すべて")).tag(0)
                    Text(tr("Enabled", "已启用", "有効")).tag(1)
                    Text(tr("Discover", "发现", "見つける")).tag(2)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button { managing.toggle() } label: {
                    Label(managing ? tr("Done", "完成", "完了") : tr("Manage", "管理", "管理"),
                          systemImage: managing ? "checkmark" : "slider.horizontal.3")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(managing ? accent : Color.primary)
                        .padding(.horizontal, 8).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("store.manage")
            }
        }.padding(.bottom, inIsland ? 5 : 12).overlay(alignment: .bottom) { Divider() }
    }

    private func heading(_ title: String, _ count: Int) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(String(count)).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2).background(.white.opacity(0.08), in: Capsule())
        }
    }

    private func toolCard(_ tool: ToolManifest) -> some View {
        let enabled = !catalog.disabled.contains(tool.id)
        return card(tool.localizedName, subtitle(tool.id), tool.symbol, Color(nsColor: WorkbenchStyle.toolTint(tool.id)),
                    compact: inIsland || tool.surface == .windowOnly, enabled: enabled && tool.isAvailable,
                    action: { catalog.launch?(.tool(tool.id), placement) }) {
            if !tool.isAvailable {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if managing {
                if catalog.canToggle(tool.id) {
                    Toggle(tool.localizedName, isOn: Binding(get: { !catalog.disabled.contains(tool.id) }, set: { newValue in
                        if newValue == catalog.disabled.contains(tool.id) { catalog.toggle(tool.id) }
                    }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                        .accessibilityIdentifier("store.toggle." + tool.id)
                } else {
                    Image(systemName: "lock").foregroundStyle(.secondary)
                }
            } else if !enabled {
                actionButton(tr("Enable", "启用", "有効化")) { catalog.toggle(tool.id) }
            }
        }
    }

    private func taskCard(_ task: TaskPlugin) -> some View {
        let installed = catalog.tasks.contains(task)
        let symbol = ["survey": "list.clipboard", "minutes": "text.badge.checkmark", "mail": "envelope"][task.id] ?? "sparkles"
        return card(task.title, task.description, symbol, .purple, compact: inIsland, enabled: installed,
                    action: { catalog.launch?(.template(task.id), placement) }) {
            if !installed {
                actionButton(tr("Install", "安装", "追加")) { catalog.install(task) }
            } else if managing {
                actionButton(tr("Remove", "卸载", "削除"), color: .red) { catalog.remove(task.id) }
            }
        }
    }

    private func actionButton(_ label: String, color: Color? = nil, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(color ?? accent).fixedSize()
                .padding(.horizontal, 10).frame(height: 24)
                .background((color ?? accent).opacity(0.13), in: Capsule())
        }.buttonStyle(.plain)
    }

    @ViewBuilder
    private func card<Controls: View>(_ name: String, _ detail: String, _ symbol: String, _ color: Color,
                                      compact: Bool, enabled: Bool, action: @escaping () -> Void,
                                      @ViewBuilder controls: () -> Controls) -> some View {
        let open = enabled && !managing
        let content = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(color).font(.system(size: 16, weight: .medium))
                    .frame(width: 32, height: 32).background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                Text(name).font(.system(size: 13.5, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.94).layoutPriority(1)
                if compact { Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 4) }
                Spacer(minLength: 0)
                if open {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                } else { controls() }
            }
            if !compact {
                Text(detail).font(.system(size: 12)).foregroundStyle(Color(nsColor: WorkbenchStyle.secondary))
                    .lineLimit(2, reservesSpace: true).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }.padding(.horizontal, 13).padding(.vertical, compact ? 9 : 12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        if open {
            Button(action: action) { content }.buttonStyle(StoreCardStyle())
                .accessibilityLabel(name)
                .accessibilityHint(tr("Open here", "在这里打开", "ここで開く"))
        } else {
            content
        }
    }
}

private struct StoreCardStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed ? 0.13 : hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 14))
            .onHover { hovering = $0 }
    }
}
