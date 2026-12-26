import AppKit
import OffAir

/// `offair doctor`: asks the window server how it treats the window setting on this system.
/// The windows it uses are fully transparent and sit far outside every display.
@MainActor
enum Doctor {
    static func run(json: Bool) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let offScreen = NSRect(x: -6000, y: -6000, width: 120, height: 80)
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        func name(_ state: WindowSharingState?) -> String { state.map { "\($0)" } ?? "unknown" }

        // 1. Hidden before it is first shown.
        let plain = NSWindow(contentRect: offScreen, styleMask: [.borderless], backing: .buffered, defer: false)
        plain.isReleasedWhenClosed = false
        plain.alphaValue = 0
        plain.ignoresMouseEvents = true
        plain.hideFromScreenSharing()
        plain.orderFrontRegardless()
        settle()
        let once = plain.windowServerSharingState

        // 2. Made shareable, then hidden again, on the same window.
        plain.sharingType = .readOnly
        settle()
        plain.sharingType = .none
        settle()
        let again = plain.windowServerSharingState
        plain.orderOut(nil)

        // 3. The same round trip through OffAirWindow.
        let pane = OffAirWindow(contentRect: offScreen, styleMask: [.borderless])
        pane.window.alphaValue = 0
        pane.window.ignoresMouseEvents = true
        pane.window.orderFrontRegardless()
        settle()
        pane.isProtected = false
        settle()
        pane.isProtected = true
        settle()
        let toggled = pane.window.windowServerSharingState
        pane.window.orderOut(nil)

        let none = WindowSharingState.none
        let ok = once == none && toggled == none
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"

        if json {
            let object: [String: Any] = [
                "app": Strings.appName,
                "offair": offairVersion,
                "macos": version,
                "hide_once": name(once),
                "hide_again_same_window": name(again),
                "offair_window_toggle": name(toggled),
                "ok": ok,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
                FileHandle.standardOutput.write(data + Data("\n".utf8))
            }
        } else {
            func mark(_ pass: Bool) -> String { pass ? "ok  " : "FAIL" }
            print(Strings.identity())
            print("macOS \(version)")
            print("")
            print("\(mark(once == none))  hide a window once                   window server reports: \(name(once))")
            print("\(again == none ? "ok  " : "note")  hide the same window a second time   window server reports: \(name(again))")
            print("\(mark(toggled == none))  OffAirWindow, off and on again       window server reports: \(name(toggled))")
            print("")
            if again != none {
                print("A window that was hidden once cannot be hidden again on this system.")
                print("OffAirWindow replaces the window instead, which is why the third line is ok.")
                print("")
            }
            print("This shows that the system accepts the setting. It cannot show whether a given")
            print("recorder respects it: share your screen with the software you use and look.")
        }
        return ok ? 0 : 1
    }
}
