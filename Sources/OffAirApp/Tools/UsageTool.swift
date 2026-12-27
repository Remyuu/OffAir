import SwiftUI
import OffAirKit

@MainActor
final class UsageTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "usage", name: ["en": "Token Usage", "zh-Hans": "Token 用量", "ja": "トークン使用量"],
        symbol: "chart.bar.fill",
        window: .init(defaultSize: NSSize(width: 450, height: 620), minimumSize: NSSize(width: 392, height: 550)))

    let ledger: UsageLedger
    let compact: Bool
    let reader: MacUsageReader
    convenience init(context: ToolContext) {
        self.init(ledger: .shared, compact: context.surface.placement == .island)
    }

    init(ledger: UsageLedger, compact: Bool = false, reader: MacUsageReader? = nil) {
        self.reader = reader ?? MacUsageReader()
        self.ledger = ledger
        self.compact = compact
    }

    func activate() { reader.start() }
    func deactivate() { reader.stop() }

    func makeView() -> NSView {
        let view = NSHostingView(rootView: UsageDashboard(ledger: ledger, reader: reader, compact: compact))
        view.sizingOptions = []
        return view
    }
}

@MainActor
private struct UsageDashboard: View {
    @ObservedObject var ledger: UsageLedger
    @ObservedObject var reader: MacUsageReader
    @State private var app = ""
    let compact: Bool
    @State private var period = 2
    @State private var metric = 0
    @State private var hoverIndex: Int?
    @State private var settings = false
    @State private var key = ""
    @State private var values = ["", "", "", ""]
    @State private var feedback = ""
    private let tr = Strings.tr
    private let ranges: [Int?] = [1, 7, 30, nil]

    private var models: [String] { Array(Set(ledger.rows.map(\.model))).sorted() }
    private var price: UsageLedger.Rate? {
        let numbers = values.compactMap { Double($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }
        guard numbers.count == 4, numbers.allSatisfy({ $0 >= 0 && $0.isFinite }) else { return nil }
        return .init(input: numbers[0], output: numbers[1], read: numbers[2], write: numbers[3])
    }

    var body: some View {
        let report = reader.showOffAir ? nil : reader.snapshot?.report(days: ranges[period], app: app)
        VStack(alignment: .leading, spacing: compact ? 9 : 16) {
            HStack(spacing: 6) {
                ForEach([false, true], id: \.self) { api in
                    Button { reader.showOffAir = api } label: {
                        Label(api ? "OffAir API" : tr("This Mac", "本机用量", "このMac"),
                              systemImage: api ? "square.stack.3d.up" : "laptopcomputer")
                            .font(.system(size: compact ? 12 : 14, weight: .semibold))
                            .foregroundStyle(reader.showOffAir == api ? Color.white : Color.secondary)
                            .padding(.trailing, 7).frame(height: 26)
                    }.buttonStyle(.plain).accessibilityAddTraits(reader.showOffAir == api ? .isSelected : [])
                }
                Spacer(minLength: 0)
                if reader.showOffAir {
                    Button { settings.toggle() } label: { Image(systemName: settings ? "chevron.left" : "gearshape") }
                        .buttonStyle(.plain).accessibilityLabel(tr("Model prices", "模型单价", "モデル単価"))
                } else {
                    UsageChoice(heading: tr("Application", "应用", "アプリ"),
                                values: [""] + (reader.snapshot?.apps ?? []),
                                label: { $0.isEmpty ? tr("All apps", "全部应用", "すべてのアプリ") : Self.appName($0) },
                                selection: $app)
                        .frame(width: compact ? 117 : 140, height: 23)
                    Button { Task { await reader.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).disabled(reader.loading)
                        .accessibilityLabel(tr("Refresh","刷新","更新"))
                }
            }.controlSize(.small)
            if reader.showOffAir && settings {
                ScrollView { VStack(alignment: .leading, spacing: 9) { rateForm }.padding(3) }
            } else {
                HStack {
                    periodPicker
                    Spacer(minLength: 0)
                    if !reader.showOffAir, let total = report?.total, total.requests > 0 {
                        Text(tr("Cache hit", "缓存命中", "ヒット率") + String(format: "  %.1f%%", total.hitRate * 100))
                            .font(.caption).foregroundStyle(mint).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                if reader.showOffAir {
                    TimelineView(.periodic(from: .now, by: 60)) { time in
                        simple(ledger.report(days: ranges[period], now: time.date).total)
                    }
                } else if let data = reader.snapshot, let report {
                    figures(report.total)
                    Divider()
                    trend(report.points)
                    HStack {
                        if reader.failure != nil {
                            Text(tr("Refresh failed · last snapshot", "刷新失败，显示上次结果", "更新失敗・前回の結果")).foregroundStyle(.orange)
                        } else if let latest = data.latest(for: app) {
                            Text(tr("Latest record", "最近记录", "最終記録"))
                            Text(latest, format: .dateTime.month().day().hour().minute())
                        }
                        Spacer()
                        Text(tr("Refreshes every minute", "每分钟刷新", "毎分更新"))
                    }.font(.caption).foregroundStyle(.secondary)
                } else if let failure = reader.failure {
                    let message = failure == .missing
                        ? tr("No local usage database found. Sync your local usage records and refresh.",
                             "未找到本机用量记录，请同步用量后刷新。",
                             "このMacの使用量データがありません。同期してから更新してください。")
                        : tr("Couldn’t read local usage records. Check access and refresh.",
                             "无法读取本机用量记录，请检查访问权限后刷新。",
                             "使用量データを読み込めません。アクセス権を確認して更新してください。")
                    Text(message).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(.horizontal, compact ? 14 : 20).padding(.vertical, compact ? 8 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [mint.opacity(0.075), .clear], startPoint: .topLeading, endPoint: .center))
        .background(Color.black).preferredColorScheme(.dark)
        .onChange(of: reader.snapshot?.apps) { apps in
            if apps?.contains(app) != true { app = "" }
        }
    }

    private static func appName(_ id: String) -> String {
        ["agy": "Antigravity", "claude": "Claude Code", "codex": "Codex",
         "opencode": "OpenCode", "gemini": "Gemini CLI"][id] ?? id
    }

    private func simple(_ total: UsageLedger.Bucket) -> some View {
        func line(_ name: String, value: String) -> some View {
            HStack {
                Text(name).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.system(size: 15, weight: .medium, design: .rounded))
            }
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text(tr("OffAir API calls only", "仅统计 OffAir 的 API 调用", "OffAir の API 呼び出しのみ"))
                .font(.caption).foregroundStyle(.secondary)
            line("Tokens", value: total.metered > 0 ? total.total.formatted() : "—")
            line(tr("Requests","请求","件数"), value: total.requests.formatted())
            line(tr("Input / Output","输入 / 输出","入力 / 出力"), value: "\(total.input.formatted()) / \(total.output.formatted())")
            line(tr("Estimated cost","预估费用","推定費用"), value: total.requests > 0 ? total.cost.map { String(format: "$%.4f", $0) } ?? "—" : "—")
            if total.metered < total.requests {
                Text(tr("Some calls have no token counts.", "部分调用未返回用量。", "一部の呼び出しには使用量がありません。")).font(.caption)
            }
        }.monospacedDigit().frame(maxWidth: .infinity).padding(16).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private let mint = Color(red: 0.45, green: 0.91, blue: 0.76)
    private let blue = Color(red: 0.53, green: 0.69, blue: 1)
    private let amber = Color(red: 1, green: 0.72, blue: 0.42)
    private let lilac = Color(red: 0.81, green: 0.64, blue: 1)

    private var periodPicker: some View {
        let periods = [tr("Today","当天","今日"), tr("7 days","近 7 天","7 日間"),
                       tr("30 days","近 30 天","30 日間"), tr("All","全部","すべて")]
        return HStack(spacing: 3) {
            ForEach(periods.indices, id: \.self) { i in
                Button { period = i } label: {
                    Text(periods[i]).font(.system(size: compact ? 11 : 12, weight: .medium))
                        .padding(.horizontal, 10).frame(height: compact ? 22 : 26)
                        .foregroundStyle(period == i ? Color.black : .white.opacity(0.68))
                        .background(period == i ? mint : Color.white.opacity(0.055), in: Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(period == i ? .isSelected : [])
            }
        }
    }

    private func figures(_ total: MacUsage.Totals) -> some View {
        let amounts = [total.input, total.output, total.read, total.write]
        let colors = [blue, amber, mint, lilac]
        let names = [tr("Input", "输入", "入力"), tr("Output", "输出", "出力"),
                     tr("Cache read", "缓存读取", "キャッシュ読込"), tr("Cache write", "缓存写入", "キャッシュ作成")]
        return VStack(alignment: .leading, spacing: compact ? 8 : 13) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(total.total.formatted()).font(.system(size: compact ? 33 : 40, weight: .semibold, design: .rounded))
                    Text("Tokens").font(.callout.weight(.medium)).foregroundStyle(mint)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(tr("Estimated cost", "预估费用", "推定費用") + "  " + (total.requests > 0 ? String(format: "$%.2f", total.cost) : "—"))
                    Text(tr("Requests", "请求", "リクエスト") + "  " + total.requests.formatted())
                }.font(.callout).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(amounts.indices, id: \.self) { i in
                        colors[i].frame(width: g.size.width * CGFloat(amounts[i]) / CGFloat(max(1, total.total)))
                    }
                }
            }.frame(height: compact ? 6 : 9).background(.white.opacity(0.08)).clipShape(Capsule())
            HStack(spacing: 4) {
                ForEach(amounts.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Circle().fill(colors[i]).frame(width: 6, height: 6)
                            Text(names[i]).foregroundStyle(.secondary).font(.caption)
                        }
                        Text(amounts[i].formatted()).font(.system(size: compact ? 13 : 15, weight: .medium, design: .rounded))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
    }

    private func trend(_ points: [MacUsage.Point]) -> some View {
        let names = ["Tokens", tr("Requests", "请求", "件数"), tr("Cost", "费用", "費用")]
        let values = points.map { point in
            switch metric {
            case 1: return Double(point.values.requests)
            case 2: return point.values.cost
            default: return Double(point.values.total)
            }
        }
        let color = [mint, blue, amber][metric]
        return VStack(spacing: compact ? 5 : 12) {
            HStack(spacing: 13) {
                ForEach(names.indices, id: \.self) { i in
                    Button { metric = i } label: {
                        Text(names[i]).font(.system(size: compact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(metric == i ? color : Color.secondary)
                    }.buttonStyle(.plain).accessibilityAddTraits(metric == i ? .isSelected : [])
                }
                Spacer(minLength: 2)
                if let i = hoverIndex, points.indices.contains(i) {
                    pointLabel(points[i].day)
                    Text(amount(values[i])).foregroundStyle(color)
                } else if let maximum = values.max(), maximum > 0 {
                    Text(tr("Peak", "峰值", "ピーク") + "  " + amount(maximum)).foregroundStyle(.secondary)
                }
            }.font(.caption).lineLimit(1).minimumScaleFactor(0.75)
            if let high = values.max(), high > 0 {
                sparkline(values, high: high, color: color)
            } else {
                Text(tr("No data for this period","当前时段暂无数据","この期間のデータなし"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                if let first = points.first { pointLabel(first.day) }
                Spacer()
                if points.count > 1, let last = points.last {
                    pointLabel(ranges[period] == nil ? reader.snapshot?.now ?? last.day : last.day)
                }
            }.font(.caption).foregroundStyle(.secondary)
        }.monospacedDigit().onChange(of: period) { _ in hoverIndex = nil }
    }

    private func amount(_ value: Double) -> String {
        metric == 2 ? String(format: "$%.4f", value) : value.formatted(.number.precision(.fractionLength(0)))
    }

    private func sparkline(_ values: [Double], high: Double, color: Color) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let step = width / CGFloat(max(1, values.count - 1))
            let dots = values.indices.map { i in
                CGPoint(x: values.count == 1 ? width / 2 : step * CGFloat(i), y: height * (1 - values[i] / high))
            }
            let line = Path { path in path.addLines(dots) }
            let index = min(hoverIndex ?? (dots.count - 1), dots.count - 1)
            ZStack {
                VStack { Divider(); Spacer(); Divider(); Spacer(); Divider() }
                Path { path in
                    path.addPath(line)
                    path.addLine(to: CGPoint(x: width, y: height))
                    path.addLine(to: CGPoint(x: 0, y: height))
                    path.closeSubpath()
                }.fill(LinearGradient(colors: [color.opacity(0.29), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .opacity(dots.count > 1 ? 1 : 0)
                line.stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if hoverIndex != nil {
                    Rectangle().fill(color.opacity(0.4)).frame(width: 1).position(x: dots[index].x, y: height / 2)
                }
                Circle().fill(color).frame(width: 7, height: 7).position(dots[index])
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case let .active(point) = phase, step > 0 {
                    hoverIndex = min(values.count - 1, max(0, Int((point.x / step).rounded())))
                } else { hoverIndex = nil }
            }
        }.padding(4)
    }

    private func pointLabel(_ date: Date) -> Text {
        period == 0 ? Text(date, format: .dateTime.hour().minute()) : Text(date, format: .dateTime.month().day())
    }

    @ViewBuilder private var rateForm: some View {
        Text(tr("USD per million tokens","每百万 Token 的美元单价","100万トークンあたりの米ドル単価")).font(.headline)
        if models.isEmpty {
            Text(tr("Models appear after their first request.","首次请求后，模型会显示在这里。","リクエスト後にモデルが表示されます。"))
        } else {
            UsageChoice(heading: Strings.modelLabel, values: models, label: { $0.components(separatedBy: " / ").last ?? $0 }, selection: $key)
                .frame(height: 23).onAppear { load(models[0]) }.onChange(of: key) { load($0) }
            let labels = [tr("Input","普通输入","入力"), tr("Output","输出","出力"), tr("Cache read","缓存读取","キャッシュ読込"), tr("Cache write","缓存写入","キャッシュ作成")]
            ForEach(0..<4, id: \.self) { i in
                HStack { Text(labels[i]).frame(width: 120, alignment: .leading); TextField("0.00", text: $values[i]) }
            }
            Button(tr("Save rates","保存单价","保存")) {
                if let price {
                    ledger.setRate(price, for: key)
                    feedback = tr("Saved","已保存","保存済み")
                }
            }.disabled(price == nil || key.isEmpty)
            Text(feedback).foregroundStyle(.secondary)
        }
    }

    private func load(_ model: String) {
        key = model
        feedback = ""
        if let rate = ledger.prices[key] { values = [rate.input, rate.output, rate.read, rate.write].map { String($0) } }
        else { values = ["", "", "", ""] }
    }
}

private struct UsageChoice: NSViewRepresentable {
    let heading: String
    let values: [String]
    let label: (String) -> String
    @Binding var selection: String

    func makeNSView(context: Context) -> TaskMenu {
        let button = TaskMenu()
        button.controlSize = .small
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: TaskMenu, context: Context) {
        button.heading = heading
        button.setAccessibilityLabel(heading)
        let titles = values.map(label)
        if titles != button.itemTitles {
            button.removeAllItems()
            button.addItems(withTitles: titles)
        }
        button.selectItem(at: values.firstIndex(of: selection) ?? 0)
        button.onChange = { [weak button] in
            guard let index = button?.indexOfSelectedItem, values.indices.contains(index) else { return }
            selection = values[index]
        }
    }
}
