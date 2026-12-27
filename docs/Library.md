# Swift libraries and custom builds

Add the package in Swift Package Manager. Link `OffAir` for window protection and `OffAirKit` for building tools.

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.9.0")
```

**Request protection for an existing window.** Call this once, before the window is shown.

```swift
import OffAir

window.hideFromScreenSharing()

// Later, once it is on screen: what does the system say?
window.isHiddenFromScreenSharing     // true when the window server confirms it
```

**A window you can switch.** Repeatedly switching protection on the same `NSWindow` can fail (see [docs/HOW-IT-WORKS.md](HOW-IT-WORKS.md)). `OffAirWindow` handles that by moving your content into a fresh window whenever the setting changes, at the same place, with the same toolbar and delegate.

```swift
let pane = OffAirWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320))
pane.window.title = "Notes"
pane.contentView = myView
pane.onStatusChange = { status in
    switch status.level {
    case .hidden:  break                    // on, and confirmed by the window server
    case .visible: break                    // switched off
    case .failing: print(status.problems)   // on, but not holding
    }
}
pane.show()

pane.isProtected = false    // viewers see it now
pane.isProtected = true     // hidden again, verified again
```

The island uses a panel. You can also supply your own window class.

```swift
let panel = OffAirWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
panel.window.level = .statusBar
```

**Request protection for menus and dialogs.** Context menus, save panels and popovers are separate windows.

```swift
OffAirGuard.shared.start()                  // every window the app opens from now on
OffAirGuard.shared.exclude(mainWindow)      // except the ones viewers should see
```

**Limit text and web previews.** A stock text view writes the selection into its context menu ("Look Up “…”"), which is a window of its own. `OffAirTextView` and `OffAirWebView` offer plain editing commands only and switch off the pop-ups that quote your content.

```swift
let (scrollView, textView) = OffAirTextView.makeScrollable()
let webView = OffAirWebView(frame: .zero, configuration: WKWebViewConfiguration())
```

**SwiftUI.**

```swift
WindowGroup {
    SecretsView()
        .hiddenFromScreenSharing()
}
```

### Building native tools

Implement `OffAirTool` from `OffAirKit`, register the type in [BuiltInTools.swift](../Sources/OffAirApp/Tools/BuiltInTools.swift) and rebuild. This minimal example displays a fixed time.

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

[Tool interface](TOOLS.md) · [Template format](PLUGINS.md) · [Model requests](AI.md)

## Name and icon

You can choose your own name and icon when building the app.

```bash
OFFAIR_APP_NAME="Scratchpad" OFFAIR_ICON=~/scratchpad.icns scripts/make-app.sh --install
```

| Variable | What it sets | Default |
|---|---|---|
| `OFFAIR_APP_NAME` | The name of the app, of its bundle and of its executable. Activity Monitor, Finder and `ps` show it, and so do the app's menu, its About panel and the titles of its windows. | `OffAir` |
| `OFFAIR_ICON` | The icon, an `.icns` file. | the icon of this project |
| `OFFAIR_BUNDLE_ID` | The bundle identifier. The app keeps its settings under it. | `io.github.remyuu.offair` |
| `OFFAIR_COMMAND` | The name of the command that `--install` links. | `offair` |

Use your own name and icon. The script checks installed apps, system processes, [reserved names](../scripts/reserved-names.txt) and icon sources. Renamed apps remain visible in Activity Monitor and `ps`. About, `doctor` and the `OffAirVersion` bundle key identify the original project. Apps using the Swift library keep their own identity.

## Layout

| Path | What is in it |
|---|---|
| `Sources/OffAir` | The library. No dependencies beyond AppKit, WebKit and SwiftUI. |
| `Sources/OffAirKit` | Tool protocol, manifests, registry and model services. |
| `Sources/OffAirApp` | The app and the `offair` command, built on both. Its own tools are in `Tools`. |
| `Tests` | Tests that talk to the real window server. `scripts/test.sh` runs them. |
| `scripts` | `make-app.sh` bundles the app, `make-icon.swift` draws its icon and `package-release.sh` signs release assets. |
| `docs` | How it works, what was tested, how to write a tool, and how the models are reached. |
