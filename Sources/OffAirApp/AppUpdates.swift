import AppKit
import Sparkle

/// One Sparkle session for the interactive app. A script may open many short-lived windows.
@MainActor
final class AppUpdates: NSObject, SPUStandardUserDriverDelegate, NSMenuItemValidation {
    static func isSupported(_ info: [String: Any]?) -> Bool {
        guard let info, info["CFBundleIdentifier"] as? String == "io.github.remyuu.offair",
              info["CFBundleExecutable"] as? String == Strings.projectName,
              info["SUFeedURL"] as? String == "https://github.com/Remyuu/OffAir/releases/latest/download/appcast.xml",
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32 else { return false }
        return true
    }

    private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
    private var updater: SPUUpdater { controller.updater }
    private let showReminder: (Bool) -> Void
    private var userRequested = false
    private var pending = false {
        didSet { if pending != oldValue { showReminder(pending) } }
    }

    init(showReminder: @escaping (Bool) -> Void) {
        self.showReminder = showReminder
        super.init()
    }

    func start() { controller.startUpdater() }

    static let toggleID = NSUserInterfaceItemIdentifier("updateToggle")

    func menuItems() -> [NSMenuItem] {
        func item(_ title: String, _ action: Selector) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        let check = item(pending ? Strings.updateAvailable : Strings.checkUpdates, #selector(checkNow))
        check.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        let toggles = [item(Strings.checkAutomatically, #selector(toggleChecks)),
                       item(Strings.installAutomatically, #selector(toggleInstall))]
        for entry in toggles { entry.identifier = Self.toggleID }
        return [check] + toggles
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkNow):
            return updater.canCheckForUpdates
        case #selector(toggleChecks):
            item.state = updater.automaticallyChecksForUpdates ? .on : .off
            return true
        case #selector(toggleInstall):
            let allowed = updater.automaticallyChecksForUpdates && updater.allowsAutomaticUpdates
            item.state = allowed && updater.automaticallyDownloadsUpdates ? .on : .off
            return allowed
        default:
            return false
        }
    }

    @objc private func checkNow() {
        guard updater.canCheckForUpdates else { return }
        userRequested = true
        Foreground.take()
        updater.checkForUpdates()
    }

    @objc private func toggleChecks() { updater.automaticallyChecksForUpdates.toggle() }
    @objc private func toggleInstall() { updater.automaticallyDownloadsUpdates.toggle() }

    // A scheduled reminder must not take the keyboard during a presentation.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }
    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        MainActor.assumeIsolated { pending = !handleShowingUpdate }
    }
    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            pending = false
            if userRequested {
                userRequested = false
                Foreground.giveBack()
            }
        }
    }
}
