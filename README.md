# OffAir

Windows that you can see and your screen share cannot.

OffAir keeps a window on your own display while leaving it out of the picture that meeting apps and browsers send to your viewers. Put your speaker notes, a dashboard or a chat in it and share your whole screen.

It comes as three things built on the same code:

- **a Swift library** you add to your own Mac app,
- **an app** with a note window and a web window,
- **a command-line tool** that any script or program can drive.

![The note window, hidden from sharing and with protection switched off](docs/images/windows.png)

*The note window with protection on and off, rendered from the app's own views.*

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

Then check it yourself. Type something into the note, press ⇧⌘5 and take a screenshot of the screen: the note is missing from the picture. Do the same with the meeting or streaming software you use.

```bash
offair doctor
```

reports how your macOS version handles the setting.

## The app

- **Note window** (⌘N): rich text and images. Type, paste or drop.
- **Web window** (⇧⌘N): any page, with its own address bar.
- The capsule in the toolbar shows the state at a glance: green when the window is hidden and the system confirms it, orange when you have switched protection off, red when protection is on but not holding. Click it for details and the switch, or press ⇧⌘H.
- ⇧⌘T keeps a window above the others.
- The window title is always "OffAir". Capture software can list window titles, so it never carries your content.

The app speaks English, Simplified Chinese and Japanese.

## The command line

For scripts and for programs written in any language:

```bash
# Show text in a hidden window. It arrives on standard input.
pbpaste | offair show -

# Keep appending whatever a command prints.
tail -f build.log | offair show --follow --read-only

# A file or a web page, placed and kept on top.
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000/admin

# Ask for the verified state as JSON lines.
echo "launch codes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

A new `status` line is printed whenever the verified state changes. `--fail-closed` blanks the content for as long as the protection cannot be confirmed. There is deliberately no option that takes the text itself: arguments are visible to every process on the machine. `offair --help` lists all options.

## The library

Add the package:

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.1.0")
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

## Layout

| Path | What is in it |
|---|---|
| `Sources/OffAir` | The library. No dependencies beyond AppKit, WebKit and SwiftUI. |
| `Sources/OffAirApp` | The app and the `offair` command, built on the library. |
| `Tests` | Tests that talk to the real window server. `scripts/test.sh` runs them. |
| `scripts` | `make-app.sh` bundles the app, `make-icon.swift` draws its icon. |
| `docs` | How it works, and what was tested. |

The test windows are fully transparent, so running the tests does not flash anything on your screen.

## License

MIT. See [LICENSE](LICENSE).
