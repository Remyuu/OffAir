# OffAir

[简体中文](README.zh-CN.md) · **[Download for Mac](https://github.com/Remyuu/OffAir/releases/latest)** · [Release notes for 0.8.0](https://github.com/Remyuu/OffAir/releases/tag/0.8.0)

Keep your speaker notes, a web page or a live translation at the top of your Mac screen. Hover over the island to take a quick look, or open the main window to work through images and PDFs. Notes and web browsing work without an AI key.

OffAir asks macOS to exclude its windows from screen sharing. **Some recorders still capture them.** Before a presentation, try a sample note and check the view on a second device. See [screen sharing tests and limits](#screen-sharing-tests-and-limits).

![OffAir 0.8.0 showing speaker notes and the island tool picker](docs/images/island.png)

[Install](#install) · [Automatic updates](#automatic-updates) · [Shortcuts](#shortcuts) · [AI tools](#ai-tools) · [Command line](#the-command-line) · [Swift libraries](#the-library)

## Install

The [0.8.0 ZIP](https://github.com/Remyuu/OffAir/releases/download/0.8.0/OffAir-0.8.0-arm64.zip) runs on **Apple silicon with macOS 13 or later**. The app is available in English, Simplified Chinese and Japanese.

1. Save any notes or results you want to keep and quit the previous version. Versions before 0.8.0 need this one manual upgrade.
2. Unzip the download, move **OffAir.app** into **Applications** and open it. The release is signed ad hoc and has no Apple notarization. macOS may block the first launch. You can also [build from source](#build-from-source).
3. Move the pointer to the camera housing, or the small pill at the top centre of a display without a notch. OffAir has no Dock or menu bar icon. Opening the app again briefly reveals the island.

### Automatic updates

Starting with 0.8.0, the standard Apple silicon app checks GitHub daily by default. Sparkle verifies the signed update feed, downloads the update in the background and verifies the archive before extraction. The update installs when you **quit OffAir**. Closing the main window or folding the island leaves the app running.

Open **⋯ More → Help** on the island. Update checks send no notes, images or model credentials.

<img src="docs/images/updates.png" width="450" alt="More and Help menus with automatic checks and installation on quit enabled">

| Menu item | What it does |
|---|---|
| Check for Updates… | Check now or review a pending update. A download arrow replaces ⋯ when an update needs your attention. |
| Check Automatically | Turn scheduled checks on or off. Manual checks remain available. |
| Install Updates on Quit | Turn this off to review updates before installing. This option requires automatic checks. |

Intel builds and builds with a custom name, icon or bundle identifier link to GitHub Releases for manual updates. The Swift libraries and scripted commands such as `offair show` and `offair doctor` never start Sparkle. [How releases are signed](docs/RELEASING.md)

## Using the island and main window

Click the **grid** to pick a tool. The checkmark shows the current tool. Choose **Main Window** before picking a tool for more room. A note in the island and a note in the main window have separate contents.

![The folded island and the tool picker with Main Window selected](docs/images/island-tools.png)

- **Reading and typing.** Hovering leaves the keyboard with your current app. Click in the text to type. Press Esc or click elsewhere to hand the keyboard back. Pin the island to keep it open.
- **Switching pages.** Use the back arrow to return. Switching pages preserves notes and queues, stops capture and batch work on the previous page, and restores sharing protection. Save or export your work before closing the main window, which clears temporary content across its pages.
- **Working side by side.** Open a separate window from **⋯ → Window Settings**. If the folded island covers a menu near the camera, turn off **⋯ → Island Settings → Show State Beside the Camera**.

### Shortcuts

These shortcuts apply when OffAir has the keyboard.

| Keys | Action |
|---|---|
| ⌘N · ⇧⌘N · ⌥⌘N | Open Note, Web Page or AI Chat in the main window |
| ⌃⌘N | Open AI Workbench |
| ⇧⌘P · ⌘, | Open the Plugin Store or AI Settings |
| ⇧⌘T | Keep the island open or the current window on top |
| ⇧⌘H | Toggle screen sharing protection for the current window |
| ⌘W · ⌘Q | Close the window or fold the island · Quit OffAir |

## AI tools

Open **⋯ → [AI Settings…](docs/images/settings.png)**, paste your OpenAI API key and press Return to save it in the login keychain. Chat, AI Workbench and both speech tools share one GPT model. Version 0.8.0 lists 15 model options and defaults to GPT-6.3 Astra. **Check key and models** dims choices missing from your account’s model list. You choose whether to switch.

**What leaves your Mac.** The app sends requests directly to OpenAI. They can include conversation history, text, images, PDF pages rendered as images, transcribed speech and any instructions you add. Screen sharing protection does not limit these requests. API charges may apply. [Data handling and model settings](docs/AI.md)

### AI Workbench

1. Pick a task such as translation, summary, text extraction, rewriting, a quick answer or a step-by-step explanation. You can also supply your own instructions.
2. Press **⌘O** to import images, UTF-8 TXT files or PDFs, **⇧⌘V** to paste, or **⇧⌘1** to select an area. You can also take a photo with the camera button. Area capture requires macOS 14 or later and screen recording permission. The optional global shortcut is under **⋯ → Island Settings** and starts off.
3. Review the queue, then start. For questions, put short ones on separate lines and separate multiline ones with blank lines. Each PDF page becomes a separate image. Select two to four pending images to send them together. The queue holds up to 500 items and 160 MiB in total. With automatic processing enabled, successful imports start sending immediately.
4. Stop, resume or retry failed rows. Check the answers before copying them or exporting CSV.

![AI Workbench showing a batch of questions and simulated answers](docs/images/solve.png)

[See the compact island view](docs/images/workbench-island.png)

### Speech, usage and plugins

- **Live Translation and Interview Assistant** can listen to your microphone or system audio. They require on-device speech recognition for the chosen language and the relevant macOS permissions. The model receives transcripts and optional context. Stop listening with Stop, by switching tools or by closing the window.
- **Token Usage** tracks model calls from this installation. Set prices per million tokens in the gear menu for cost estimates. Missing usage or pricing can leave estimates unavailable.
- **Plugin Store** lets you open tools, manage optional tools and install task templates. Try the [sample JSON template](docs/plugins/checklist.json). Templates contain instructions and run in AI Workbench. Read the instructions before importing. [Template format](docs/PLUGINS.md)

| Plugin Store | Live Translation |
|---|---|
| ![Seven built-in tools and three templates in the main window](docs/images/store.png) | ![Chinese speech translated into English at an astronomy club meeting](docs/images/voice.png) |

[View the Token Usage dashboard](docs/images/usage.png). Screenshots use native OffAir 0.8.0 views with simulated answers, speech transcripts and usage data.

## Screen sharing tests and limits

Click the status mark to inspect the current window. **Green** means the window server confirmed the setting, **orange** means protection is off and **red** means OffAir could not confirm protection. OffAir checks `NSWindow.sharingType` through the window server. Only a viewer or recording can show what a particular app captured.

![Island status and protection details](docs/images/island-states.png)

These measurements come from a full-screen share on an Apple silicon MacBook Pro running macOS 27.2.1.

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

The table reports earlier tests. Meeting apps were tested with a plain window. Capture interfaces were also tested while the island opened, folded and moved between states. The 0.8.0 checks verified window server state without repeating each meeting app test.

- Test again after upgrading macOS or changing capture software. Developers have reported different results on the [Apple Developer Forums](https://developer.apple.com/forums/thread/792152) and in [a related discussion](https://developer.apple.com/forums/thread/859592).
- Other processes draw input method candidates, drag previews and picture-in-picture windows. They may appear in a share. People nearby and cameras pointed at the display can still see it.
- Window titles use the app name so a list of windows does not expose your note text.

[Compare note windows](docs/images/windows.png) · [Test methods and results](docs/TESTED.md) · [How window protection works](docs/HOW-IT-WORKS.md)

## Build from source

Use macOS 13 or later and a Swift toolchain from Xcode or the Command Line Tools. Swift Package Manager downloads Sparkle on the first build.

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
```

Run `scripts/make-app.sh --install` to copy the app to `/Applications` and link `offair` when a supported command directory is writable. For signing, see the [release procedure](docs/RELEASING.md).

## The command line

For a ZIP installation, define this function in the current shell. Skip this step if the `offair` command is already on your path.

```bash
offair() { /Applications/OffAir.app/Contents/MacOS/OffAir "$@"; }
```

Use `offair --version` to print the version and `offair doctor --json` to check whether macOS accepts the window settings.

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
echo "Speaker notes" | offair show --json --fail-closed -
```

```json
{"event":"status","hidden":true,"level":"hidden","problems":[],"sharing_state":"none","window":26430}
{"event":"closed"}
```

A new `status` line is printed whenever the verified state changes. `--fail-closed` blanks the content for as long as the protection cannot be confirmed. There is deliberately no option that takes the text itself: arguments are visible to every process on the machine. `offair --help` lists all options.

`offair show` does not take the keyboard from the app in front when it uses the island. To see how your own recorder copes with the island opening and closing, let it do so on a timer: `offair show --island --cycle 0.5 -`.

## The library

Add the package in Swift Package Manager. Link `OffAir` for window protection and `OffAirKit` for building tools.

```swift
.package(url: "https://github.com/Remyuu/OffAir.git", from: "0.8.0")
```

**Request protection for an existing window.** Call this once, before the window is shown.

```swift
import OffAir

window.hideFromScreenSharing()

// Later, once it is on screen: what does the system say?
window.isHiddenFromScreenSharing     // true when the window server confirms it
```

**A window you can switch.** Repeatedly switching protection on the same `NSWindow` can fail (see [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)). `OffAirWindow` handles that by moving your content into a fresh window whenever the setting changes, at the same place, with the same toolbar and delegate.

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

Implement `OffAirTool` from `OffAirKit`, register the type in [BuiltInTools.swift](Sources/OffAirApp/Tools/BuiltInTools.swift) and rebuild. This minimal example displays a fixed time.

```swift
@MainActor
final class CountdownTool: OffAirTool {
    static let manifest = ToolManifest(id: "countdown", name: ["en": "Countdown"], symbol: "timer")
    init(context: ToolContext) {}
    func makeView() -> NSView { NSTextField(labelWithString: "25:00") }
}

try ToolRegistry.shared.register(CountdownTool.self)
```

[Tool interface](docs/TOOLS.md) · [Template format](docs/PLUGINS.md) · [Model requests](docs/AI.md)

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

Use your own name and icon. The script checks installed apps, system processes, [reserved names](scripts/reserved-names.txt) and icon sources. Renamed apps remain visible in Activity Monitor and `ps`. About, `doctor` and the `OffAirVersion` bundle key identify the original project. Apps using the Swift library keep their own identity.

## Layout

| Path | What is in it |
|---|---|
| `Sources/OffAir` | The library. No dependencies beyond AppKit, WebKit and SwiftUI. |
| `Sources/OffAirKit` | Tool protocol, manifests, registry and model services. |
| `Sources/OffAirApp` | The app and the `offair` command, built on both. Its own tools are in `Tools`. |
| `Tests` | Tests that talk to the real window server. `scripts/test.sh` runs them. |
| `scripts` | `make-app.sh` bundles the app, `make-icon.swift` draws its icon and `package-release.sh` signs release assets. |
| `docs` | How it works, what was tested, how to write a tool, and how the models are reached. |

Run `scripts/test.sh --no-parallel` and check the final test summary. Set `OFFAIR_LANG` to `en`, `zh-Hans` or `ja` to select a language. Camera tests use simulated input. Three checks are opt-in.

| Environment variable | What the test does |
|---|---|
| `OFFAIR_KEYBOARD_TEST=1` | Takes keyboard focus briefly. Avoid typing during the test. |
| `OFFAIR_POINTER_TEST=1` | Shows the island using the real pointer position. |
| `OFFAIR_KEYCHAIN_TEST=1` | Writes, reads, edits and deletes a temporary login keychain entry. macOS may prompt for access. |

## License

[MIT](LICENSE). The app includes the Sparkle license.
