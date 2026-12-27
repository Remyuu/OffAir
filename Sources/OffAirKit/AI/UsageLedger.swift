import Foundation
import Combine

/// Daily totals only. No prompts, answers, recordings, or credentials.
@MainActor
public final class UsageLedger: ObservableObject {
    public static let shared = UsageLedger(defaults: .standard)

    public struct Rate: Codable, Equatable {
        public var input, output, read, write: Double
        public init(input: Double, output: Double, read: Double, write: Double) {
            self.input = input
            self.output = output
            self.read = read
            self.write = write
        }
    }

    public struct Bucket: Codable {
        public let day: Date
        public let model: String
        public private(set) var requests = 0, metered = 0, cacheReported = 0
        public private(set) var input = 0, output = 0, read = 0, write = 0
        public var total: Int { input + output + read + write }
        public var cost: Double?
        public var hitRate: Double? {
            let base = input + read + write
            guard base > 0, cacheReported == metered, metered > 0 else { return nil }
            return Double(read) / Double(base)
        }

        mutating func record(_ finish: AIFinish?, inclusive: Bool) {
            requests += 1
            guard let finish, let raw = finish.inputTokens, let out = finish.outputTokens,
                  raw >= 0, out >= 0 else { return }
            metered += 1
            let hits = max(0, finish.cacheReadTokens ?? 0), writes = max(0, finish.cacheWriteTokens ?? 0)
            if finish.cacheReadTokens != nil { cacheReported += 1 }
            input += inclusive ? max(0, raw - hits - writes) : raw
            output += out
            read += hits
            write += writes
        }

        mutating func merge(_ other: Bucket, price: Rate?) {
            requests += other.requests
            metered += other.metered
            cacheReported += other.cacheReported
            input += other.input
            output += other.output
            read += other.read
            write += other.write
            guard let price, let previous = cost, other.requests == other.metered else { cost = nil; return }
            let ordinary = Double(other.input) * price.input + Double(other.output) * price.output
            let cache = Double(other.read) * price.read + Double(other.write) * price.write
            cost = previous + (ordinary + cache) / 1_000_000
        }
    }

    @Published public private(set) var rows: [Bucket]
    @Published public private(set) var prices: [String: Rate]
    private let defaults: UserDefaults?
    private let calendar: Calendar

    public init(defaults: UserDefaults? = nil, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        let decoder = JSONDecoder()
        rows = (try? decoder.decode([Bucket].self, from: defaults?.data(forKey: "usage.days") ?? Data())) ?? []
        prices = (try? decoder.decode([String: Rate].self, from: defaults?.data(forKey: "usage.prices") ?? Data())) ?? [:]
    }

    public static func key(provider: String, model: String) -> String { provider + " / " + model }

    public func record(provider: String, model: String, at date: Date, finish: AIFinish?) {
        let day = calendar.startOfDay(for: date)
        let key = Self.key(provider: provider, model: finish?.model ?? model)
        let index = rows.lastIndex { $0.day == day && $0.model == key } ?? rows.count
        if index == rows.count { rows.append(Bucket(day: day, model: key)) }
        rows[index].record(finish, inclusive: provider == OpenAIProvider.providerID)
        defaults?.set(try? JSONEncoder().encode(rows), forKey: "usage.days")
    }

    public func setRate(_ price: Rate, for key: String) {
        guard [price.input, price.output, price.read, price.write].allSatisfy({ $0 >= 0 && $0.isFinite }) else { return }
        prices[key] = price
        defaults?.set(try? JSONEncoder().encode(prices), forKey: "usage.prices")
    }

    /// A nil range covers all recorded days. Empty calendar days stay visible on the chart.
    public func report(days: Int?, now: Date = Date()) -> (total: Bucket, daily: [Bucket]) {
        let today = calendar.startOfDay(for: now)
        let first = days.flatMap { calendar.date(byAdding: .day, value: 1 - max(1, $0), to: today) } ?? rows.map(\.day).min() ?? today
        var total = Bucket(day: today, model: "", cost: 0)
        var daily: [Date: Bucket] = [:]
        for row in rows where row.day >= first && row.day <= today {
            let rate = prices[row.model]
            total.merge(row, price: rate)
            daily[row.day, default: Bucket(day: row.day, model: "", cost: 0)].merge(row, price: rate)
        }
        var series = [Bucket]()
        var day = first
        while day <= today {
            series.append(daily[day] ?? Bucket(day: day, model: "", cost: 0))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return (total, series)
    }
}
