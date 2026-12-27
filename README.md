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

**[Download the latest release](https://github.com/Remyuu/OffAir/releases/latest)** for Apple silicon and macOS 13 or later. Unzip the `-arm64.zip` asset and put OffAir.app in Applications. If you have a version older than 0.8.0, upgrade manually once. The build is signed ad hoc and has no Apple notarization. macOS may block the first launch. You can also build from source below.

### Automatic updates

Starting in 0.8.0, the standard app uses Sparkle to check GitHub daily by default. It downloads updates in the background and installs them when you quit, asking for authorization if needed. Folding the island or closing the workspace leaves the app running.

Under **More → Help** you can check now, turn off automatic checks, or turn off just **Install Updates on Quit**. A download arrow replaces the More icon when an update needs attention. Checks send no notes, pictures or model credentials. The feed and archive have separate signatures. See the [release procedure](docs/RELEASING.md).

Builds with a custom name, icon or bundle identifier and Intel builds link to GitHub releases instead. The two Swift libraries, `offair show` and `doctor` do not start the updater.

### Build from source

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
- Click the **grid button** and pick a tool to switch in the island. The current tool has a checkmark. For more room, choose **Main Window** first. The island and main window keep their own content.
- **Tools, plugins, usage and AI settings share one main window.** Use the back arrow to return. Changing pages keeps notes and queues in memory, stops capture and batch processing on the previous page and restores sharing protection. Closing the window clears temporary content on all its pages.
- In the **Plugin Store**, click a card to open a tool. Choose **Manage** to disable tools or remove templates. Press ⇧⌘P to open the store when OffAir has the keyboard.
- ⌘N, ⇧⌘N and ⌥⌘N switch to the note, web page and chat in the main window. To work side by side, use the current tool’s new window command under **⋯ › Window Settings**.
- The pin keeps the island open. Every tool window starts with screen sharing protection on. Click the status indicator to check or change it. When OffAir has the keyboard, ⇧⌘H switches protection, ⌃⌘N opens AI Workbench, ⌘, opens settings and ⌘Q quits.
- On a display **without a camera housing** the island is a small pill at the top centre.
- The title of every window is the name of the app, never your content: capture software can list window titles.

![Switching tools in the island](docs/images/island-tools.png)

![The island with protection switched off, and the details](docs/images/island-states.png)

![The ordinary note window with protection on and off](docs/images/windows.png)

![AI Workbench with a batch of questions](docs/images/solve.png)

*The views are rendered by the app. Answers come from the scripted test provider.*

The closed island is 36 points wider than the camera housing on each side, and it sits above the menu bar. In an app with enough menus to reach the housing it covers the end of the nearest one. **⋯ › Island Settings › Show State Beside the Camera** switches the two sides off: the closed island is then no wider than the housing, and you find it by pointing at the housing.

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
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.8.0")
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

The [Plugin Store](docs/PLUGINS.md) manages bundled tools and installs local AI templates. Try the [sample JSON template](docs/plugins/checklist.json). Native tools are Swift classes conforming to OffAirTool from the OffAirKit library.

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

See [the interface](docs/TOOLS.md) and [the template format](docs/PLUGINS.md).

## Models

OffAir currently uses only OpenAI’s GPT models. Open **AI Settings** (⌘,), save your OpenAI API key in the login keychain, and choose one of 15 models for all AI tools. The default is GPT-6.3 Astra. **Check key and models** dims models missing from your account’s list without switching your selection. Requests go directly to OpenAI and may incur charges, even when the window is hidden from screen sharing.

- **AI Workbench** supports quick answers, explanations, translation, summaries, transcription of images, editing and custom tasks. In the workbench press ⇧⌘1 to select an area, ⇧⌘V to paste, or ⌘O to import images, UTF-8 TXT and PDFs. Area capture requires macOS 14 or later and screen recording permission. To enable the system-wide shortcut, choose **⋯ › Island Settings** on the island.
- **Batch processing** sends one request per text question, file image or PDF page. Select two to four queued images to combine them. Other text operations keep each document together. Preview before starting, or enable automatic processing for new items. Stop, resume, retry failed rows, copy results or export CSV. Work stays in memory until you close the window or export it. The queue holds up to 500 inputs or 160 MiB.
- **Live Translation and Interview Assistant** use the microphone or system audio after you press Listen. They require local speech recognition for the chosen language. The model receives transcribed text and optional interview context. You can also type a question. Stop listening by pressing Stop, switching tools in the island or closing the window.
- **Token Usage** tracks local OffAir model requests only. Use the gear to set USD prices per million tokens per model. The panel estimates costs using those rates. Missing data is shown as a dash.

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
