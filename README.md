# OffAir

Windows that you can see and your screen share cannot.

OffAir keeps a window on your own display while leaving it out of the picture that meeting apps and browsers send to your viewers. Put your speaker notes, a dashboard or a chat in it and share your whole screen.

It comes as three things built on the same code:

- **a Swift library** you add to your own Mac app,
- **an app** that lives at the top of your screen, around the camera housing, and opens when you point at it,
- **a command-line tool** that any script or program can drive.

![The island closed and open](docs/images/island.png)

*The island closed and open, rendered from the app's own views. On a MacBook the middle of the closed island is where the camera housing sits.*

[中文说明](README.zh-CN.md)

## What it does and what it cannot do

OffAir relies on one system setting, `NSWindow.sharingType = .none`, and checks with the window server that the setting took effect. Everything else in the project exists to make that one setting dependable: switching it on and off, keeping menus and dialogs out of the share too, and stopping text from echoing into windows the app does not control.

Measured on an Apple silicon MacBook Pro with macOS 27.2.1, sharing the entire screen:

| Capturing software | Sees the window? |
|---|---|
| Zoom 6.7.2, screen share and local recording | No |
| Microsoft Teams, screen share watched from a second device | No |
| Chrome 159 and Safari 27.2, `getDisplayMedia` | No |
| macOS screenshot and screen recording (⇧⌘5, `screencapture`) | No |
| ScreenCaptureKit streams and screenshots, every configuration tried | No |
| `CGWindowListCreateImage`, `CGDisplayCreateImage` | No |
| **`CGDisplayStream`** | **Yes** |
| **`AVCaptureScreenInput`** | **Yes** |

The capture interfaces in this table were measured against the island as well: open, closed, and while it opens and closes. The applications were measured with a plain window carrying the same setting.

So this is not protection against every recorder.

- **Recorders built on the two older stream interfaces still record the window.** Nothing an ordinary app can do hides a window from them while keeping it visible to you. Which interface a given product uses is not something you can see from outside, so try the software you actually use before you rely on OffAir.
- **Only this macOS version was tested, and Apple does not promise this behaviour.** A developer reported on Apple's forums that on macOS 15.4 and later ScreenCaptureKit still captured a window that carried this setting, and Apple's reply in that thread is that there is no public API for preventing screen capture ([thread 792152](https://developer.apple.com/forums/thread/792152); see also [859592](https://developer.apple.com/forums/thread/859592)). The test machine did not behave that way. Yours might, and a system update can change it.
- **A camera pointed at the screen sees everything.** So does anyone in the room.
- **Some things on screen do not belong to the app.** The candidate window of a Chinese or Japanese input method, the image that follows the pointer while you drag content out, and picture-in-picture video are drawn by other processes. Paste text in instead of typing it with an input method while you are live.
- **"Confirmed" means the system accepted the setting.** OffAir cannot observe what a recorder actually captured.

The full list of what was tested, how, and what was not is in [docs/TESTED.md](docs/TESTED.md).

## Try it on your Mac

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
```

`scripts/make-app.sh --install` also copies the app to `/Applications` and links the `offair` command. You need macOS 13 or later and the Swift toolchain (Xcode or the Command Line Tools).

OffAir has no Dock icon and adds nothing to the menu bar. Look at the top of the screen: the island opens to introduce itself, then closes around the camera housing.

Then check it yourself. Move the pointer onto the island, press the pin so that it stays open, click into it and type something. Take a screenshot of the screen (⇧⌘3): the island is not in the picture. Do the same with the meeting or streaming software you use.

```bash
offair doctor
```

reports how your macOS version handles the setting.

## The app

OffAir is an island at the top of the screen. It has no Dock icon and no menu bar of its own, so the top-left corner keeps showing the app you are working in.

- **Closed**, it is the camera housing made a little wider. The mark on its left is the state: green when the island is hidden and the system confirms it, orange when you have switched protection off, red when protection is on but not holding.
- **Point at it** and it opens. Move away and it closes. Opening does not touch the keyboard: what you type still goes to the app you are working in.
- **Click into the text** to type in the island. It keeps the keyboard until you click somewhere else or press Escape, and it does not become the active app while it does.
- It holds **a note** (rich text and images: type, paste or drop), **a web page** with its own address bar and **an AI chat**. The button with the four squares lists them.
- The **pin** keeps it open. The capsule on the left opens the details and the switch. **⋯** has the rest: three sizes, saving the note, the AI settings, ordinary windows for the note, web page and chat that are hidden the same way, the Question Helper window that viewers can see, and Quit.
- With the keyboard in the island: ⇧⌘H switches protection, ⇧⌘T pins, ⌘S saves the note, ⌘N, ⇧⌘N, ⌥⌘N and ⌃⌘N open a note, web, chat or question helper window, ⌘, opens the AI settings, ⌘Q quits.
- On a display **without a camera housing** the island is a small pill at the top centre.
- The title of every window is the name of the app, never your content: capture software can list window titles.

![The island with protection switched off, and the details](docs/images/island-states.png)

![The ordinary note window with protection on and off](docs/images/windows.png)

![The Question Helper before and after a quick answer](docs/images/solve.png)

*The island with protection off and its details, the ordinary note window with protection on and off, and the Question Helper before and after a quick answer. All pictures here are rendered from the app's own views.*

The closed island is 36 points wider than the camera housing on each side, and it sits above the menu bar. In an app with enough menus to reach the housing it covers the end of the nearest one. **⋯ › Show State Beside the Camera** switches the two sides off: the closed island is then no wider than the housing, and you find it by pointing at the housing.

The app speaks English, Simplified Chinese and Japanese.

## Name and icon

OffAir has no Dock icon and no menu bar, but it is an ordinary process. Like every running program it is listed in Activity Monitor, under the name and the icon of its bundle.

You choose both when you build the app:

```bash
OFFAIR_APP_NAME="Scratchpad" OFFAIR_ICON=~/scratchpad.icns scripts/make-app.sh --install
```

| Variable | What it sets | Default |
|---|---|---|
| `OFFAIR_APP_NAME` | The name of the app, of its bundle and of its executable. Activity Monitor, Finder and `ps` show it, and so do the app's menu, its About panel and the titles of its windows. | `OffAir` |
| `OFFAIR_ICON` | The icon, an `.icns` file. | the icon of this project |
| `OFFAIR_BUNDLE_ID` | The bundle identifier. The app keeps its settings under it. | `io.github.remyuu.offair` |
| `OFFAIR_COMMAND` | The name of the command that `--install` links. | `offair` |

**The name and the icon must be your own.** They must not be those of a macOS system process or of another company's software. A borrowed name is there to mislead whoever reads the list of processes, and OffAir is not for that. The script refuses what it can recognise:

- the name, the executable name or the identifier of an application that is already on this Mac,
- the name of a macOS system process or command, and an identifier that starts with `com.apple`,
- the names in [`scripts/reserved-names.txt`](scripts/reserved-names.txt), a list of widely used software,
- an icon file that sits inside another application or in a system folder.

It cannot recognise everything, and the rule holds where it cannot.

**The process is not hidden, and a renamed app still says what it is.** It stays in Activity Monitor and in `ps` like any other program, and OffAir will not try to change that. Its About panel and its `doctor` command say that it is built from OffAir, and its `Info.plist` carries an `OffAirVersion` key.

`--install` replaces an app or a command only when an earlier run of the script put it there. When you start the app through the command, `ps` shows the path of the command as well.

If you add the library to an app of your own, none of this applies: the process runs under your app's name and icon.

## The command line

For scripts and for programs written in any language:

```bash
# Show text in a hidden window. It arrives on standard input.
pbpaste | offair show -

# Keep appending whatever a command prints.
tail -f build.log | offair show --follow --read-only

# A file or a web page in a window, placed and kept on top.
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000/admin

# In the island instead of a window, kept open.
pbpaste | offair show --island --on-top -

# Ask for the verified state as JSON lines.
echo "launch codes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

A new `status` line is printed whenever the verified state changes. `--fail-closed` blanks the content for as long as the protection cannot be confirmed. There is deliberately no option that takes the text itself: arguments are visible to every process on the machine. `offair --help` lists all options.

`offair show` does not take the keyboard from the app in front when it uses the island. To see how your own recorder copes with the island opening and closing, let it do so on a timer: `offair show --island --cycle 0.5 -`.

## The library

Add the package:

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.6.0")
```

**Hide a window you already have.** Call this once, before the window is shown.

```swift
import OffAir

window.hideFromScreenSharing()

// Later, once it is on screen: what does the system say?
window.isHiddenFromScreenSharing     // true when the window server confirms it
```

**A window you can switch.** Hiding the same `NSWindow` twice does not work on current macOS (see [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)). `OffAirWindow` handles that by moving your content into a fresh window whenever the setting changes, at the same place, with the same toolbar and delegate.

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

It also carries panels and window classes of your own, which is how the island is built:

```swift
let panel = OffAirWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], windowClass: NSPanel.self)
panel.window.level = .statusBar
```

**Keep menus and dialogs out too.** Context menus, save panels and popovers are separate windows.

```swift
OffAirGuard.shared.start()                  // every window the app opens from now on
OffAirGuard.shared.exclude(mainWindow)      // except the ones viewers should see
```

**Text and web views that do not leak.** A stock text view writes the selection into its context menu ("Look Up “…”"), which is a window of its own. `OffAirTextView` and `OffAirWebView` offer plain editing commands only and switch off the pop-ups that quote your content.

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

## Tools

The note and the web page are *tools*: classes that conform to `OffAirTool`, from the `OffAirKit` library in this package. A tool hands the island or a window a view, says in a manifest what it needs, and works only while it is in front. The island shows whatever tools are registered.

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

[docs/TOOLS.md](docs/TOOLS.md) has the interface and its rules. It is new and will change before 1.0. One rule is worth knowing early: a tool that captures the screen, the system's sound or the camera and lets a model answer freely about it cannot be hidden. It gets a window that everyone watching your screen can see.

## Models

The AI chat asks a model and writes the answer into the island or a window, where your viewers do not see it. It answers what you type. It does not look at your screen, listen to the sound or use the camera.

The **Question Helper** (⌃⌘N) takes a picture of a question: drop or paste an image, choose a file, or use the camera. It sends the picture to the service you chose and writes the answer as it arrives. **Answer** gives the final answer first; **Explain** gives the steps. The picture and the answer are kept in memory. Unlike the chat, its window is visible to everyone watching your screen and cannot be hidden, because it captures a picture and lets a model answer. The camera is only started when you press Camera, and macOS asks for permission the first time.

- Both tools work with the **Claude API** or the **OpenAI API** and a key of your own. Enter it under **⋯ › AI Settings…**. The key is kept in your login keychain, and the window you paste it into is hidden from screen sharing too.
- What you type into the chat, or the picture and note you send from the Question Helper, goes from your Mac straight to the service you chose. OffAir has no server, no account and no telemetry. The tools say where a question will go before you send the first one.
- The conversation, the picture and the answer are kept in memory and are gone when you close the window or quit.
- The requests are written from the two services' documentation. No request has been sent to either service yet, so treat both tools as untried until you have used them with your key.

Tools of your own reach the same models through `context.ai`. [docs/AI.md](docs/AI.md) has what is sent, where the keys are, and how to add another service.

## Layout

| Path | What is in it |
|---|---|
| `Sources/OffAir` | The library. No dependencies beyond AppKit, WebKit and SwiftUI. |
| `Sources/OffAirKit` | What a tool is: the protocol, the manifest, the registry. In `AI`, the way to the models. |
| `Sources/OffAirApp` | The app and the `offair` command, built on both. Its own tools are in `Tools`. |
| `Tests` | Tests that talk to the real window server. `scripts/test.sh` runs them. |
| `scripts` | `make-app.sh` bundles the app, `make-icon.swift` draws its icon. |
| `docs` | How it works, what was tested, how to write a tool, and how the models are reached. |

The test windows are fully transparent, so running the tests does not flash anything on your screen. Three tests reach outside the test run and are left out unless you ask for them. `OFFAIR_KEYBOARD_TEST=1` adds the one that takes the keyboard for a moment, the way a click into the island does: keep your hands off the keyboard while it runs, because a key pressed then goes to the test and can end the run early. `OFFAIR_POINTER_TEST=1` adds the one with the real pointer, which shows an island on screen. `OFFAIR_KEYCHAIN_TEST=1` adds the one that writes a temporary entry of its own into your login keychain, reads it, changes it and removes it; a locked keychain asks for its password. The camera tests use a stand-in camera; no real camera is opened.

## License

MIT. See [LICENSE](LICENSE).
