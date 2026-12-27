# OffAir

[简体中文](README.zh-CN.md) · **[Download 0.9.0 for Mac](https://github.com/Remyuu/OffAir/releases/download/0.9.0/OffAir-0.9.0-arm64.zip)** · [Release notes](https://github.com/Remyuu/OffAir/releases/tag/0.9.0)

Keep speaker notes, a reference page or a live translation at the top of your Mac screen. Hover over the island to read a note. Open the grid to capture a question, switch models or check token usage across apps.

![Design review notes and the tool picker inside the island](docs/images/island.png)

> OffAir asks macOS to exclude its windows from screen sharing. **Some recorders can still capture them.** Try a sample note and check the audience view on another device before you present. [See the limits](#what-it-does-and-what-it-cannot-do).

[Get started](#get-started) · [Capture a question](#capture-a-question) · [Token usage](#token-usage) · [Speech and templates](#speech-and-templates) · [Command line](#command-line) · [Build](#build-from-source)

## Get started

1. Download the ZIP for **Apple silicon with macOS 13 or later**. Unzip it, move OffAir.app to Applications and open it. The app is signed ad hoc and has no Apple notarization. macOS may block the first launch. You can also [build from source](#build-from-source).
2. Move the pointer to the camera housing or the small pill at the top centre of a display without a notch. OffAir has no Dock or menu bar icon. Opening the app again briefly reveals the island.
3. Click the grid to switch tools. Pin the island to keep it open. Hovering leaves the keyboard with your current app. Click text to start typing. Notes and web pages work without an API key.

Tools, usage, plugins and AI settings open in the island by default. For more room, select **Main Window** in the grid before choosing a tool. The two surfaces have separate contents. Use Back to revisit a page. **Save notes and export answers before closing a window or quitting.** Temporary queues do not survive a restart.

![Folded island beside the tool grid with Main Window selected](docs/images/island-tools.png)

## Capture a question

Open **⋯ → AI Settings**, paste your OpenAI API key and press Return to save it in the login keychain. **Check key and models** shows which models your account lists. In AI Workbench, click the model name to change it while an answer is arriving. The new selection applies to future submissions in this workbench. Submitted items keep their model.

| Set a shared default | Switch models in the workbench |
|---|---|
| ![API key and model controls inside the island](docs/images/settings.png) | ![Fifteen model choices inside the island with the current one checked](docs/images/models.png) |

Screen capture requires **macOS 14 or later** and screen recording permission. Each action takes one screenshot and excludes OffAir itself.

| Action | Workbench shortcut | What happens next |
|---|---|---|
| Select Area | ⇧⌘1 | Drag to select, review the image, then start. Auto-start on import sends it immediately. |
| Solve Screen | ⇧⌘2 | **Immediately submits the entire display under the pointer to OpenAI**, even with auto-start off. |

Move sensitive content out of view before capturing a display. Screen sharing settings do not restrict model requests. API charges may apply. [Models and data handling](docs/AI.md)

| Choose a capture mode | Configure each global shortcut |
|---|---|
| ![Capture a question or solve the whole screen](docs/images/capture.png) | ![Two independent sets of global shortcut controls](docs/images/shortcuts.png) |

Click the keyboard icon to enable either global shortcut. Both start off. Choose the keys above or use ⌃⌥1 and ⌃⌥2. While OffAir is running, enabled shortcuts work from other apps even with the island folded or the app hidden. A focused workbench window receives the capture first. Otherwise it goes to the island.

### Work through a queue

Click the item number to jump to another question. Click the trash icon to remove a bad capture. In the main window, select multiple rows and press Delete. Removing a running item cancels the request locally. Work already sent may still be billed.

<img src="docs/images/workbench-island.png" width="540" alt="The first of four answers in the island with model, navigation and delete controls">

Import images, PDFs or UTF-8 text with ⌘O, or paste with ⇧⌘V. Put short questions on separate lines and leave a blank line between multiline questions. Each PDF page becomes an image. Select two to four pending images to submit together. A queue holds up to 500 items and 160 MiB. Stop, resume or retry failed rows. Check results before copying or exporting CSV.

![Four questions with the selected answer, source text and export controls](docs/images/solve.png)

## Token usage

Open **Usage** in the tool grid. **This Mac** shows the total for the selected apps and dates. The colour strip breaks it down into input, output, cache reads and cache writes. Switch the trend between tokens, requests and cost. Hover over the line to inspect a period.

| This Mac | OffAir API |
|---|---|
| ![Token breakdown, cache hit rate and a 30-day usage line](docs/images/usage.png) | ![A short report for calls made by OffAir](docs/images/api-usage.png) |

This Mac reads compatible usage records already synced locally. It refreshes on opening, every minute while visible and on demand. Unsynced activity is missing from the totals. OffAir reports when the database is unavailable. The separate OffAir API page counts calls from this installation. Use the gear to set model rates. Costs are estimates.

## Speech and templates

| Plugin Store | Live Translation |
|---|---|
| ![Six built-in tools and three task templates](docs/images/store.png) | ![Bilingual transcript of a travel lamp design review](docs/images/voice.png) |

- Live Translation and Interview Assistant use microphone or system audio. The language must support on-device speech recognition. After a pause or a final transcription, the model receives text and any background you supplied. Stop listening with Stop or by switching tools.
- Manage tools in the store and install reusable workbench instructions as templates. Review instructions before importing. [Sample JSON](docs/plugins/checklist.json) · [Template format](docs/PLUGINS.md)

## What it does and what it cannot do

Click the small eye to inspect the current window. **Green** means the window server confirmed the exclusion setting, **orange** means the window is visible to sharing and **red** means verification failed. The interactive app blanks content while requested protection cannot be confirmed.

![An orange visible warning and the protection details view](docs/images/island-states.png)

In earlier tests on macOS 27.2.1, Zoom, Teams, browser sharing and ScreenCaptureKit omitted the protected test window. **CGDisplayStream and AVCaptureScreenInput recorded it.** Other processes can draw visible input method candidates, drag previews and picture-in-picture windows. Test again when you change macOS or recording software.

[Compare window states](docs/images/windows.png) · [Test results](docs/TESTED.md) · [How it works](docs/HOW-IT-WORKS.md)

## Controls and updates

| More | Help and updates |
|---|---|
| ![Common commands in an island panel](docs/images/more.png) | ![Check for updates or change automatic installation preferences](docs/images/updates.png) |

With OffAir focused, use ⌘N for notes, ⇧⌘N for web pages, ⌃⌘N for AI Workbench, ⇧⌘P for plugins and ⌘, for AI settings. Use ⇧⌘T to pin, ⇧⌘H to toggle sharing protection, ⌘W to fold or close and ⌘Q to quit.

Since 0.8.0 the standard Apple silicon app checks daily by default. Sparkle verifies the signed feed and archive, then installs the download on quit. Folding the island or closing a window leaves OffAir running. Open **⋯ → Help** to check now or change the defaults. Older versions and custom builds need manual updates. [Release signing](docs/RELEASING.md)

## Command line

For a ZIP installation, use the first line to define the command in the current shell if needed.

```bash
offair() { /Applications/OffAir.app/Contents/MacOS/OffAir "$@"; }
offair --version
offair doctor --json
pbpaste | offair show --island --on-top -
tail -f build.log | offair show --follow --read-only
offair show --file notes.rtf --frame 1000,80,480,360 --on-top
offair show --url localhost:3000
echo "Speaker notes" | offair show --json --fail-closed -
```

Use standard input to keep text out of process arguments. `--json` prints status changes as JSON lines. `--fail-closed` blanks content while verification fails. See `offair --help` for all options.

## Build from source

Install Xcode or the Command Line Tools. Swift Package Manager downloads Sparkle on the first build.

```bash
git clone https://github.com/Remyuu/OffAir.git
cd OffAir
scripts/make-app.sh
open build/OffAir.app
scripts/test.sh --no-parallel
```

Use `scripts/make-app.sh --install` to install in Applications and link the command if a supported command directory is writable. Set `OFFAIR_LANG` to `en`, `zh-Hans` or `ja` to select a language.

[Swift libraries and custom builds](docs/Library.md) · [Native tool interface](docs/TOOLS.md) · [MIT license](LICENSE)

Screenshots show native OffAir 0.9.0 views with sample notes, answers, transcripts and usage data.
