# Tools

The island and the windows show *tools*. The app comes with four: the note, the web page, the AI chat and the Question Helper. A tool is a Swift class that conforms to `OffAirTool`, from the `OffAirKit` library in this package.

This interface is new. It will change before 1.0, and the parts a tool will need for the screen and for the system's sound are not in it yet.

## A whole tool

```swift
import AppKit
import OffAirKit

@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "countdown",
        name: ["en": "Countdown", "zh-Hans": "倒计时", "ja": "カウントダウン"],
        symbol: "timer")

    private let label = NSTextField(labelWithString: "")
    private let end = Date().addingTimeInterval(25 * 60)
    private var timer: Timer?

    init(context: ToolContext) {}

    func makeView() -> NSView { label }

    // In front: the island is open and shows this tool, or its window is on screen.
    func activate() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tick()
    }

    // Not in front any more: stop working.
    func deactivate() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let left = max(0, Int(end.timeIntervalSinceNow))
        label.stringValue = String(format: "%d:%02d", left / 60, left % 60)
    }
}
```

Registering it is one line, before the app starts:

```swift
try ToolRegistry.shared.register(CountdownTool.self)
```

In this repository the app's own tools are listed in `Sources/OffAirApp/Tools/BuiltInTools.swift`. For now that is also how a tool gets into the app: put it under `Sources/OffAirApp/Tools` and add it to the list. Using the island from a package of your own comes later.

The island shows every registered tool that may be hidden. With two tools, the button in its header switches between them; with more, it opens a list. The "more" menu offers a window for each tool.

## The rules

1. **The window belongs to the host.** A tool hands over a view. It does not create windows, panels or popovers, because the host is what keeps a window out of screen sharing. An open or save panel goes through `context.surface.present(_:completion:)`.
2. **What a tool needs is declared up front**, in its manifest, before any of its code runs.
3. **A tool works only while it is in front.** It starts in `activate()` and stops in `deactivate()`. On the island, in front means that the island is open and shows the tool. An answer that the user asked a model for may still arrive after that. Nothing new is captured and nothing new is asked.
4. **Content does not leak.** Text goes into `OffAirTextView` and web pages into `OffAirWebView`. Nothing of the content goes into a window title, a tooltip or a notification.
5. **Registration is one line.**

Nothing enforces rules 1, 3 and 4 at run time. Tools are compiled into the app, so they are reviewed as code.

## The manifest

| Field | What it says |
|---|---|
| `id` | Lowercase letters, digits and hyphens, starting with a letter. Never shown. |
| `name` | The name by language, for the menus. |
| `symbol` | A system symbol, shown beside the camera housing while the island is closed. |
| `surface` | `.hidden` (the default) or `.shared`. See below. |
| `needs` | What the tool uses: `.systemAudio`, `.screenCapture`, `.camera`, `.aiAnswer`, `.aiTranslate`, `.network`. |
| `minimumOS` | The oldest macOS the tool runs on. On anything older the tool is left out. |
| `window` | The default and the smallest size of a window of the tool. |

## Hidden and shared

A hidden place keeps your own content out of a screen share: notes, a page, a transcript. It is not there to show what a model answers about the screen, the sound or the camera while other people watch, in an exam or an interview for instance.

So a tool that captures (`.systemAudio`, `.screenCapture` or `.camera`) and also lets a model answer freely (`.aiAnswer`) has to declare `surface: .shared`. The registry refuses it otherwise. A shared tool is not offered in the island. It gets an ordinary window that everyone watching the screen can see, and that window cannot be hidden. The Question Helper is one such tool: it takes a picture of a question from a file, the clipboard or the camera. Transcribing and translating (`.aiTranslate`) are not answering, and a tool that only does those may stay hidden.

A hidden tool can always be made visible by the user, with the switch in the details.

## What a tool is given

`init(context:)` receives a `ToolContext`:

- `context.settings` stores the tool's own settings, under `tool.<id>.<name>` in the app's defaults. It is not a place for secrets.
- `context.surface.placement` is `.island` or `.window`. The island is small, always dark and has no toolbar, so a tool usually styles itself by placement.
- `context.surface.status` says whether the content is hidden from screen sharing right now, as checked against the window server.
- `context.surface.present(_:completion:)` shows an open or save panel, hidden from screen sharing. In a window it is a sheet; on the island it stands alone.
- `context.ai` asks the model the user has set up, for a tool that declared `.aiAnswer` or `.aiTranslate`. The tool sends an `AIRequest` and reads the answer as it arrives. It does not know which service answers, and it never sees a key. [AI.md](AI.md) has an example and the details.

## Optional parts

All of these have defaults that do nothing.

- `preferredFirstResponder`: the view that gets the keyboard when the user clicks into the tool.
- `menuItems()`: the tool's commands. They appear in the "more" menu while the tool is in front, and their key equivalents work for as long as it is.
- `toolbarItems()` and `toolbarWidthChanged(_:)`: controls for the toolbar of a window. On the island a tool draws its controls inside its view.
- `TextReceiving` and `URLReceiving`: adopt these to be filled from outside. `offair show --island` sends text to the island's first tool that takes text, and an address to its first tool that takes addresses.
- `KeyboardInputView`: adopt this on a view of your own that is typed into. The island takes the keyboard only when such a view, a text view, a text field or a web view is clicked.
