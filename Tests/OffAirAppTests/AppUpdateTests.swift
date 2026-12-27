import AppKit
import Testing
@testable import OffAirApp

@MainActor @Test func appUpdatesRequireAStockBundleAndSignedFeed() {
    let stock: [String: Any] = [
        "CFBundleIdentifier": "io.github.remyuu.offair",
        "CFBundleExecutable": "OffAir",
        "SUFeedURL": "https://github.com/Remyuu/OffAir/releases/latest/download/appcast.xml",
        "SUPublicEDKey": Data(repeating: 1, count: 32).base64EncodedString(),
        "SURequireSignedFeed": true,
        "SUVerifyUpdateBeforeExtraction": true,
    ]
    #expect(AppUpdates.isSupported(stock))
    #expect(!AppUpdates.isSupported(nil))
    for key in stock.keys {
        var missing = stock
        missing.removeValue(forKey: key)
        #expect(!AppUpdates.isSupported(missing))
        var changed = stock
        changed[key] = stock[key] is Bool ? false as Any : "custom"
        #expect(!AppUpdates.isSupported(changed))
    }
}

@MainActor @Test func appUpdatesOfferManualChecksAndTwoPreferences() {
    // Creating the menu must work without starting Sparkle or contacting GitHub.
    let updates = AppUpdates { _ in Issue.record("Unexpected user interaction") }
    let items = updates.menuItems()
    #expect(items.map(\.title) == [Strings.checkUpdates, Strings.checkAutomatically, Strings.installAutomatically])
    for item in items {
        #expect(item.target === updates)
        #expect(item.action.map { updates.responds(to: $0) } == true)
    }
    #expect(updates.supportsGentleScheduledUpdateReminders)
    #expect(updates.responds(to: NSSelectorFromString("standardUserDriverWillHandleShowingUpdate:forUpdate:state:")))
    #expect(updates.responds(to: NSSelectorFromString("standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:")))
}
