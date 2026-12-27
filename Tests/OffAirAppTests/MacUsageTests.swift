import AppKit
import SQLite3
import Testing
@testable import OffAirApp

func sampleUsage() -> MacUsage {
    let now = Date()
    let rows: [MacUsage.Row] = (0..<30).map { i in
        let day = Calendar.current.date(byAdding: .day, value: -i, to: now)!
        let calls = 1 + (i * 31) % 19
        let total = MacUsage.Totals(requests: calls, input: 2100 * calls, output: 560 * calls,
                                    read: 13500 * calls, write: 80 * calls, cost: 0.047 * Double(calls))
        return MacUsage.Row(date: day, app: i % 2 == 0 ? "codex" : "claude", totals: total)
    }
    return MacUsage(rows: rows, now: now)
}

@Test func macUsageDeduplicatesProxyAndSessionRowsAndIncludesArchivedDays() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #expect(throws: MacUsage.Failure.missing) { try MacUsage.read(from: file) }
    #expect(!FileManager.default.fileExists(atPath: file.path))
    var db: OpaquePointer?
    try #require(sqlite3_open(file.path, &db) == SQLITE_OK)
    defer { sqlite3_close(db); try? FileManager.default.removeItem(at: file) }
    #expect(throws: MacUsage.Failure.unreadable) { try MacUsage.read(from: file) }
    let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43200)
    let now = Int(date.timeIntervalSince1970)
    let sql = """
    CREATE TABLE proxy_request_logs(
        request_id,app_type,data_source,model,request_model,status_code,created_at INTEGER,
        input_token_semantics,input_tokens,output_tokens,cache_read_tokens,cache_creation_tokens,total_cost_usd);
    INSERT INTO proxy_request_logs VALUES
        ('p','codex','proxy','other','gpt',200,\(now-400),1,100,10,70,5,'0.5'),
        ('s','codex','codex_session','openai/gpt',NULL,200,\(now-300),1,100,10,70,0,'0.5'),
        ('t','codex','codex_session','gpt',NULL,200,\(now-1200),0,100,10,70,0,'0.5'),
        ('a','agy','agy_session','m',NULL,200,\(now-3600),2,50,2,20,3,'1.25'),
        ('c','claude-desktop',NULL,'m',NULL,200,\(now),0,30,10,30,5,'0.25'),
        ('future','codex','proxy','x',NULL,200,\(now+60),0,200,0,0,0,'1');
    CREATE TABLE usage_daily_rollups(date,app_type,request_count,input_token_semantics,input_tokens,
        output_tokens,cache_read_tokens,cache_creation_tokens,total_cost_usd);
    INSERT INTO usage_daily_rollups VALUES
        (date(\(now),'unixepoch','localtime','-4 days'),'codex',10,2,1000,50,4000,200,'2.5'),
        (date(\(now),'unixepoch','localtime'),'codex',10,2,9000,50,4000,200,'2.5');
    """
    try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    let data = try MacUsage.read(from: file, now: date)
    #expect(data.apps == ["agy", "claude", "codex"])
    let today = data.report(days: 1)
    #expect(today.total.requests == 4)
    #expect(today.total.input == 135)
    #expect(today.total.total == 370)
    #expect(today.total.cost == 2.5)
    #expect(today.points.reduce(0) { $0 + $1.values.total } == 370)
    #expect(data.report(days: 7, app: "codex").total.total == 5470)
    #expect(data.report(days: nil).total.requests == 14)
    #expect(data.report(days: nil).total.cost == 5)
    #expect(data.report(days: 7, app: "claude").total.hitRate == 30.0 / 65.0)
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["OFFAIR_HOTKEY_TEST"] != nil))
func captureGlobalHotkeysRegisterIndependentlyAndRestore() throws {
    _ = NSApplication.shared
    let suite = "hotkeys-" + UUID().uuidString
    let settings = try #require(UserDefaults(suiteName: suite))
    defer { settings.removePersistentDomain(forName: suite) }
    settings.set(true, forKey: "regionShortcut")
    let keys = CaptureShortcuts(defaults: settings) { _ in }
    defer { keys.disable() }
    keys.restore()
    #expect(keys.menu().item(withTitle: "⇧⌘1")?.state == .on)
    let menu = keys.menu()
    let display = try #require(menu.item(withTitle: "⌃⌥2"))
    #expect(NSApp.sendAction(try #require(display.action), to: display.target, from: display))
    #expect(keys.menu().item(withTitle: "⌃⌥2")?.state == .on)
    let duplicate = CaptureShortcuts(defaults: settings) { _ in }
    duplicate.restore()
    #expect(duplicate.menu().items.contains { $0.title.contains(Strings.taskConflict) })
    keys.disable()
    #expect(keys.menu().items.filter { $0.state == .on }.allSatisfy { $0.title == Strings.shortcutOff })
}
