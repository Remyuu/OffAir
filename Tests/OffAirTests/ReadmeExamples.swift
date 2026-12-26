import AppKit
import SwiftUI
import WebKit
@testable import OffAir

// The code shown in the README, kept here so that it keeps compiling.

@MainActor
private func hideAWindowYouAlreadyHave(_ window: NSWindow) -> Bool {
    window.hideFromScreenSharing()
    return window.isHiddenFromScreenSharing
}

@MainActor
private func aWindowYouCanSwitch(_ myView: NSView) -> OffAirWindow {
    let pane = OffAirWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320))
    pane.window.title = "Notes"
    pane.contentView = myView
    pane.onStatusChange = { status in
        switch status.level {
        case .hidden: break
        case .visible: break
        case .failing: print(status.problems)
        }
    }
    pane.show()
    pane.isProtected = false
    pane.isProtected = true
    return pane
}

@MainActor
private func aPanelOfYourOwn(_ frame: NSRect) -> OffAirWindow {
    let panel = OffAirWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
    panel.window.level = .statusBar
    return panel
}

@MainActor
private func keepMenusAndDialogsOut(_ mainWindow: NSWindow) {
    OffAirGuard.shared.start()
    OffAirGuard.shared.exclude(mainWindow)
}

@MainActor
private func viewsThatDoNotLeak() -> [NSView] {
    let (scrollView, textView) = OffAirTextView.makeScrollable()
    let webView = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
    return [scrollView, textView, webView]
}

private struct SecretsView: View {
    var body: some View { Text("secret") }
}

private struct ExampleScene: Scene {
    var body: some Scene {
        WindowGroup {
            SecretsView()
                .hiddenFromScreenSharing()
        }
    }
}
