import SwiftUI
import OffAirKit

@MainActor
final class UsageTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "usage", name: ["en": "Token Usage", "zh-Hans": "Token 用量", "ja": "トークン使用量"],
        symbol: "chart.bar.fill", surface: .windowOnly,
        window: .init(defaultSize: NSSize(width: 450, height: 620), minimumSize: NSSize(width: 392, height: 550)))

    let ledger: UsageLedger
    init(context: ToolContext) { ledger = .shared }
    init(ledger: UsageLedger) { self.ledger = ledger }

    func makeView() -> NSView {
        let view = NSHostingView(rootView: UsageDashboard(ledger: ledger))
        view.sizingOptions = []
        return view
    }
}

@MainActor
private struct UsageDashboard: View {
    @ObservedObject var ledger: UsageLedger
    @State private var period = 2
    @State private var metric = 0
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
        TimelineView(.periodic(from: .now, by: 60)) { time in
            let report = ledger.report(days: ranges[period], now: time.date)
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Label(UsageTool.manifest.localizedName, systemImage: "chart.bar.fill")
                        .font(.system(size: 19, weight: .semibold))
                    Spacer()
                    Button { settings.toggle() } label: { Image(systemName: settings ? "chart.bar" : "gearshape").font(.title3) }
                        .buttonStyle(.plain).accessibilityLabel(tr("Model prices", "模型单价", "モデル単価"))
                }
                if settings { rateForm } else {
                    Picker("", selection: $period) {
                        ForEach(0..<4, id: \.self) { i in
                            Text([tr("Today","当天","今日"),tr("7 days","近 7 天","7 日間"),tr("30 days","近 30 天","30 日間"),tr("All","全部","すべて")][i]).tag(i)
                        }
                    }.pickerStyle(.segmented).labelsHidden()
                    figures(report.total)
                    trend(report.daily)
                    Text(tr("OffAir requests only. Prices are estimates at your current rates.", "仅统计本机 OffAir 的请求。点齿轮设置每个模型的单价，费用按当前单价估算。", "この Mac の OffAir のみ。現在の設定単価による概算です。"))
                        .foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: WorkbenchStyle.background)).preferredColorScheme(.dark)
        }
    }

    private func tile(_ name: String, _ value: String, _ footer: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(footer).font(.caption).foregroundStyle(.secondary)
        }.lineLimit(1).minimumScaleFactor(0.65).padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
    }

    private func figures(_ total: UsageLedger.Bucket) -> some View {
        let known = total.metered > 0
        let input = total.input.formatted(.number.notation(.compactName))
        let output = total.output.formatted(.number.notation(.compactName))
        let cost = total.cost.map { String(format: "$%.4f", $0) } ?? "—"
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                tile(tr("Estimated cost", "预估费用", "推定費用"), known ? cost : "—",
                     tr("USD · per model","美元 · 按模型计价","USD · モデル別"))
                tile(tr("Requests", "总请求数", "リクエスト"), total.requests.formatted(),
                     "\(total.metered) " + tr("with usage","次返回用量","件の使用量を取得"))
            }
            HStack(spacing: 8) {
                tile(tr("Total tokens", "消耗 Tokens", "合計トークン"), known ? total.total.formatted() : "—",
                     known ? tr("In \(input) · Out \(output)", "输入 \(input) · 输出 \(output)", "入力 \(input) · 出力 \(output)") : tr("No data", "暂无数据", "データなし"))
                tile(tr("Cache hit rate", "缓存命中率", "キャッシュヒット率"),
                     total.hitRate.map { String(format: "%.1f%%", $0 * 100) } ?? "—",
                     total.cacheReported == 0 ? "—" : tr("Read \(total.read) · Write \(total.write)", "命中 \(total.read) · 创建 \(total.write)", "読込 \(total.read) · 作成 \(total.write)"))
            }
        }
    }

    private func magnitude(_ row: UsageLedger.Bucket) -> Double? {
        if metric == 1 { return Double(row.requests) }
        if row.metered == 0 { return nil }
        return metric == 0 ? Double(row.total) : row.cost
    }

    private func trend(_ rows: [UsageLedger.Bucket]) -> some View {
        let high = rows.compactMap(magnitude).max() ?? 0
        return VStack(spacing: 12) {
            HStack {
                Text(tr("Trend", "使用趋势", "推移")).font(.headline)
                Spacer()
                Picker("", selection: $metric) {
                    Text("Tokens").tag(0)
                    Text(tr("Requests","请求","件数")).tag(1)
                    Text(tr("Cost","费用","費用")).tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 215)
            }
            GeometryReader { proxy in
                ZStack(alignment: .bottomLeading) {
                    VStack { Divider(); Spacer(); Divider(); Spacer(); Divider() }
                    if high > 0 {
                        let step = proxy.size.width / CGFloat(max(1, rows.count))
                        ForEach(rows.indices, id: \.self) { i in
                            let value = magnitude(rows[i]) ?? 0
                            let height = proxy.size.height * CGFloat(value / high)
                            RoundedRectangle(cornerRadius: 4).fill(Color.cyan)
                                .frame(width: min(24, step * 0.72), height: height)
                                .offset(x: (CGFloat(i) + 0.5) * step - min(24, step * 0.72) / 2)
                        }
                    } else {
                        Text(tr("No data for this period","当前时段暂无数据","この期間のデータなし"))
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            HStack {
                if let first = rows.first { Text(first.day, format: .dateTime.month().day()) }
                Spacer()
                if rows.count > 1, let last = rows.last { Text(last.day, format: .dateTime.month().day()) }
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(15).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var rateForm: some View {
        Text(tr("USD per million tokens","每百万 Token 的美元单价","100万トークンあたりの米ドル単価")).font(.headline)
        if models.isEmpty {
            Text(tr("Models appear after their first request.","首次请求后，模型会显示在这里。","リクエスト後にモデルが表示されます。"))
        } else {
            Picker("", selection: $key) {
                ForEach(models, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().onAppear { load(models[0]) }.onChange(of: key) { load($0) }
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
