import Combine
import Foundation
import SQLite3

/// Read the same local data as CC Switch's Usage tab. No prompts, credentials or individual
/// request identifiers are returned. Detail and archived rows share one SQLite snapshot.
struct MacUsage: Sendable {
    static let database = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cc-switch/cc-switch.db")
    enum Failure: Error { case missing, unreadable }

    struct Totals: Sendable {
        var requests = 0, input = 0, output = 0, read = 0, write = 0
        var cost = 0.0
        var total: Int { input + output + read + write }
        var hitRate: Double { Double(read) / Double(max(1, input + read + write)) }

        mutating func add(_ row: Totals) {
            requests += row.requests
            input += row.input
            output += row.output
            read += row.read
            write += row.write
            cost += row.cost
        }
    }
    struct Row: Sendable {
        let date: Date
        let app: String
        let totals: Totals
    }
    struct Point: Sendable {
        let day: Date
        var values = Totals()
    }
    let rows: [Row]
    let now: Date
    var apps: [String] { Set(rows.map(\.app)).sorted() }
    func latest(for app: String) -> Date? {
        rows.lazy.filter { app.isEmpty || $0.app == app }.map(\.date).max()
    }

    func report(days: Int?, app: String = "", calendar: Calendar = .current) -> (total: Totals, points: [Point]) {
        let today = calendar.startOfDay(for: now)
        let hourly = days == 1
        let start = days.flatMap { calendar.date(byAdding: .day, value: 1 - $0, to: today) }
            ?? rows.map(\.date).min().map(calendar.startOfDay) ?? today
        let unit: Calendar.Component = hourly ? .hour : .day
        let count = max(1, (calendar.dateComponents([unit], from: start, to: now).value(for: unit) ?? 0) + 1)
        let step = (count + 30) / 31
        var points = stride(from: 0, to: count, by: step).map {
            Point(day: calendar.date(byAdding: unit, value: $0, to: start) ?? start)
        }
        var total = Totals()
        for row in rows where row.date >= start && row.date <= now && (app.isEmpty || app == row.app) {
            total.add(row.totals)
            let offset = calendar.dateComponents([unit], from: start, to: row.date).value(for: unit) ?? 0
            points[min(points.count - 1, max(0, offset / step))].values.add(row.totals)
        }
        return (total, points)
    }

    static func read(from path: URL = database, now: Date = Date()) throws -> MacUsage {
        guard FileManager.default.fileExists(atPath: path.path) else { throw Failure.missing }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            throw Failure.unreadable
        }
        sqlite3_busy_timeout(db, 500)
        sqlite3_exec(db, "PRAGMA trusted_schema=OFF", nil, nil, nil)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { throw Failure.unreadable }
        sqlite3_bind_int64(statement, 1, Int64(now.timeIntervalSince1970))
        var rows: [Row] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW, let name = sqlite3_column_text(statement, 1) else { throw Failure.unreadable }
            func number(_ i: Int32) -> Int { Int(sqlite3_column_int64(statement, i)) }
            let totals = Totals(requests: number(2), input: number(3), output: number(4), read: number(5),
                                write: number(6), cost: sqlite3_column_double(statement, 7))
            let app = String(cString: name)
            rows.append(Row(date: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                            app: app == "claude-desktop" ? "claude" : app, totals: totals))
        }
        return MacUsage(rows: rows, now: now)
    }

    // CC Switch services/sql_helpers.rs and usage_stats.rs distinguish fresh (2), inclusive (1)
    // and legacy (0) input. Only subtract cache already included in the stored input count.
    private static let fresh = """
        CASE WHEN app_type IN ('codex','gemini','agy','grokbuild') THEN
            CASE WHEN input_token_semantics=1 AND input_tokens>=cache_read_tokens+cache_creation_tokens
                   THEN input_tokens-cache_read_tokens-cache_creation_tokens
                 WHEN input_token_semantics=0 AND input_tokens>=cache_read_tokens THEN input_tokens-cache_read_tokens
                 ELSE input_tokens END
        ELSE input_tokens END
        """

    private static func model(_ field: String) -> String {
        "lower(replace(trim(\(field)), rtrim(trim(\(field)), replace(trim(\(field)), '/', '')), ''))"
    }

    // Details are de-duplicated against successful proxy calls, even across midnight.
    // Archived days have already been de-duplicated and replaced the corresponding details.
    private static let query = """
        SELECT max(created_at), app_type, count(*), sum(\(fresh)), sum(output_tokens),
               sum(cache_read_tokens), sum(cache_creation_tokens), sum(CAST(total_cost_usd AS REAL))
        FROM proxy_request_logs s
        WHERE created_at BETWEEN 0 AND ?1
          AND NOT (coalesce(s.data_source,'proxy') IN ('session_log','codex_session','gemini_session','opencode_session')
            AND EXISTS (SELECT 1 FROM proxy_request_logs WHERE coalesce(data_source,'proxy')='proxy' AND status_code BETWEEN 200 AND 299)
            AND EXISTS (
                SELECT 1 FROM proxy_request_logs p
                WHERE p.app_type IN (s.app_type, CASE s.app_type WHEN 'claude' THEN 'claude-desktop' ELSE s.app_type END)
                  AND coalesce(p.data_source,'proxy')='proxy' AND p.status_code BETWEEN 200 AND 299
                  AND p.created_at BETWEEN s.created_at-600 AND s.created_at+600
                  AND p.input_tokens=s.input_tokens AND p.output_tokens=s.output_tokens
                  AND p.cache_read_tokens=s.cache_read_tokens
                  AND (p.cache_creation_tokens=s.cache_creation_tokens
                    OR (s.cache_creation_tokens=0 AND s.data_source!='session_log')
                    OR (p.cache_creation_tokens=0 AND p.input_token_semantics=0 AND s.data_source='codex_session'))
                  AND (lower(trim(p.model))='unknown' OR lower(trim(s.model))='unknown'
                    OR (\(model("s.model"))!='' AND (\(model("s.model"))=\(model("p.model"))
                      OR (\(model("s.model"))=\(model("p.request_model")) AND \(model("p.request_model"))!='unknown'
                        AND ((s.app_type='codex' AND s.data_source='codex_session')
                          OR (s.app_type='claude' AND s.data_source='session_log' AND p.request_id NOT LIKE 'session:%'))))))
            ))
        GROUP BY app_type, CASE WHEN created_at>=strftime('%s',?1,'unixepoch','localtime','start of day','utc')
                               THEN strftime('%Y-%m-%d %H',created_at,'unixepoch','localtime')
                               ELSE date(created_at,'unixepoch','localtime') END
        UNION ALL
        SELECT strftime('%s',date,'utc'), app_type, sum(request_count), sum(\(fresh)), sum(output_tokens),
               sum(cache_read_tokens), sum(cache_creation_tokens), sum(CAST(total_cost_usd AS REAL))
        FROM usage_daily_rollups WHERE date >= '1970-01-01' AND date < date(?1,'unixepoch','localtime')
        GROUP BY date, app_type
        """
}

/// Only poll while this page is active. Keep the previous snapshot through a transient lock.
@MainActor
final class MacUsageReader: ObservableObject {
    @Published var showOffAir = false {
        didSet {
            if !showOffAir && timer != nil { start() }
        }
    }
    @Published private(set) var snapshot: MacUsage?
    @Published private(set) var failure: MacUsage.Failure?
    @Published private(set) var loading = false
    var load: @Sendable () throws -> MacUsage = { try MacUsage.read() }
    private var timer: Task<Void, Never>?

    func start() {
        stop()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func refresh() async {
        guard !showOffAir, !loading else { return }
        loading = true
        defer { loading = false }
        let read = load
        do {
            let data = try await Task.detached(priority: .utility) { try read() }.value
            snapshot = data
            failure = nil
        } catch {
            failure = error as? MacUsage.Failure ?? .unreadable
        }
    }
}
