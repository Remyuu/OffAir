# What was tested

All of this was measured on one machine: an Apple silicon MacBook Pro with a 2x built-in display, macOS 27.2.1 (26B131), in December 2026. Results on other macOS versions are unknown.

## Method

A test window showed a random six-character code. A second, unprotected area next to it showed a different code. Each capture method recorded the part of the screen that held both, and text recognition looked for the two codes in what was recorded.

- "Not readable" means the protected code was not found while the unprotected code was. The capture worked and the window was left out.
- "Readable" means the protected code was found.

Two rounds of measurements are recorded here.

- **The windows of OffAir 0.2.0**, the island and the note window, against one variant of each capture interface. This is the next section.
- **Earlier and wider measurements**, taken before the current interface existed, with two kinds of window that carry the same setting OffAir applies, `sharingType = .none`, reported as sharing state `none` by the window server: a bare test window, used for the applications, and an earlier build of the app with a plainer interface, used for the many variants of the capture interfaces and for the menus. These are the sections after it.

## The island and the note window of 0.2.0

Ten capture paths: a ScreenCaptureKit stream in SDR and in HDR, the ScreenCaptureKit screenshot of the display and of a region, `CGWindowListCreateImage`, `CGDisplayCreateImage`, `screencapture`, `screencapture -v`, `CGDisplayStream` and `AVCaptureScreenInput`. The first eight are called "the eight" below, the last two "the two older ones".

| What was on screen | The eight | The two older ones |
|---|---|---|
| Note window, protected, next to an unprotected window | Not readable, the unprotected window readable | Readable |
| Island, open, protected | Not readable | Readable |
| Island, open, protection switched off | Readable | Readable |

**While the island opens and closes.** The island opened and closed twice a second for three seconds while two streams recorded the area below the menu bar that the open island covers, over a black background. The ScreenCaptureKit stream delivered 55 frames: the content was readable in none of them, and every one of them was black. `CGDisplayStream` delivered 61 frames, with the content readable in 40.

**While the island is closed.** The closed island sits in the menu bar, so these pictures were compared and not kept. Each path captured the island's place twice, once with the island there and once after it had quit. For the ScreenCaptureKit stream and screenshot, `CGDisplayCreateImage` and `screencapture`, the island's two sides did not differ between the two pictures: the mean difference was 0.00 on a scale of 255, and no pixel changed by more than a tenth of the scale. For the two older interfaces 98% of those pixels changed, and the green mark was there.

The island is a non-activating panel above the menu bar, replaced by a new panel whenever protection is switched. The window server reported state `none` for it in every protected case above.

Not covered by a capture: the island on a display without a camera housing, its web page, and its sizes other than the medium one. How the island looks while it opens and closes was checked by recording it through `CGDisplayStream`.

Pointing at the island and clicking into it were exercised by the automated tests: hover with the real pointer, by putting an island where the pointer already was, and clicks by handing the events to the window directly. Nobody has operated the island by hand yet.

## Name and icon of 0.3.0

The app was built under the name Scratchpad on the test machine and started. `lsappinfo` reported the name Scratchpad for it and `ps` the process name Scratchpad. Started through a linked command, the process name was the same and `ps` also showed the path of the link. `doctor` answered "Scratchpad, built from OffAir 0.3.0", through the link as well. The text of the About panel is checked by a test; nobody opened the panel, and nobody looked at the renamed app in Activity Monitor.

`make-app.sh` was run with 39 names, identifiers, command names and icons that it must refuse, and refused each: malformed values, system processes, applications on the test machine by file name, by executable name and by identifier, names from the list, and icons inside other applications, directly and through a link. Names with `&`, `<` and Chinese characters built into valid bundles.

`--install` was run in a scratch folder in place of `/Applications`, with stand-ins for other software. It replaced its own earlier builds and a link of its own, and left alone an app of the same name, an app of the same name and identifier, a file and a link of the command's name, and commands that exist elsewhere on the machine.

## Tools of 0.4.0

In 0.4.0 the note and the web page became tools, and the island and the windows became what holds them. No capture was repeated for it. The island and the windows are the same `OffAirWindow` as before, and the automated tests ask the window server for their sharing state, as they did.

**Pictures.** The tests draw twenty pictures of the island and the windows. They were drawn from 0.3.0 and from 0.4.0, in English, Simplified Chinese and Japanese, and compared pixel by pixel, with the three pictures of the details drawn light on both sides. All sixty were the same. Before that, those three came out light in some runs and dark in others, in 0.3.0 as well, because they followed the appearance that another test had left behind.

**Tools.** A test puts four tools into an island: the note, the web page, one that writes down what it is told, and one that is declared visible. It checks that the one declared visible is left out, that a tool is made when it is first shown, and that a tool is told when it comes to the front and when it leaves. A window of the tool declared visible was not hidden from sharing, according to the window server, and stayed that way when asked to hide. Another test switches the protection of a web window off and on again. After each switch the window is a new one and the page's controls are in its toolbar. After the first, the address field loaded a page and the reload button's action reached the tool. The actions were sent to their targets and not clicked.

**Menus.** The app's start was run inside the test process, with windows that cannot be seen, and the menus were read. With the note in front, the "more" menu of the island offered Insert File and Save Note As. With the web page in front it did not, which is new in 0.4.0. A key event for a tool's command, handed to the main menu, ran the command.

Not checked: this version was not started on screen, and nobody has operated it by hand. The panels of Insert File and Save Note As were not opened. No shortcut was pressed on a keyboard. The button of an island that holds more than two tools has a test and no picture.

## Models of 0.5.0

In 0.5.0 a tool can ask a model. The app comes with an AI chat tool and with two services, the Claude API and the OpenAI API; the settings window holds a key and a model for each. No capture was repeated for it. The island and the windows are the same `OffAirWindow` as before.

**Build and tests.** `swift build` finished with no errors or warnings. `scripts/test.sh` ran 60 tests in each of English, Simplified Chinese and Japanese; all passed. Three tests are left out unless asked for: the one with the real pointer, the one that takes the keyboard, and the one that uses the keychain. The output had no layout warnings.

**Pictures.** The tests draw thirty pictures of the island, the windows, the chat and the settings. The twenty pictures of 0.4.0 were compared pixel by pixel with those of 0.4.0, in the three languages, and were the same. Six are new: `chat-empty`, `chat-answered`, `island-open-chat-empty`, `island-open-chat`, `settings-empty` and `settings`. All six were looked at in English, the settings window also in Simplified Chinese and Japanese, and the island with the chat in Japanese: no text overlaps or is squeezed. With no key stored, the space under the Check button is larger than with a key stored. Four more pictures show the island with all three tools, for the README. Its closed shape is the same with two or three tools.

**Requests.** No request from OffAir has gone to either service. The tests put a transport in place of the network that answers from memory. They check the request each service receives: the address, the headers, the API version, the model, the system instruction, the earlier turns, a picture, the effort setting, the output limit, and that the key is in the header and nowhere in the body. They check how a streamed answer is read piece by piece, that no character is torn where a piece ends, and that thinking is not part of the answer. They check refusals, an answer cut off at the length limit, errors before and after the answer has started, an interrupted stream, and that a request without a key is never sent. The key check asks for the list of models.

**Chat and settings.** With a provider that answers from a script, the chat writes the answer as it arrives, carries the earlier turns into the next question, drops what a service wrote before it refused, keeps an answer cut off at the length limit and marks it, gives the question back when a request fails, and stops an answer when told to. The island keeps the chat hidden from sharing according to the window server. An answer already on its way when the island closes still arrives, and nothing new is asked. The settings window stores a key in memory, empties the field and shows only that a key is stored; no view and no setting holds the key. Its controls were sent actions directly, not clicked: storing, checking, changing the model, choosing the service and removing the key.

**The keychain.** The keychain test was run on its own with `OFFAIR_KEYCHAIN_TEST=1` and passed. It wrote a temporary entry under a service name of its own into the login keychain, read it, changed it and removed it. The app's own entries were not used.

Not checked: this version was not started on screen, and nobody has operated it by hand. No request was sent with a real key to either service, so the request formats and the streamed answers are untried against the real services. The key was never stored or read through the app's own keychain entries. The island's input field was not clicked to take the keyboard, and Return was not pressed on a keyboard. The model list of the settings was not opened with a click, and the chat's stop button was not clicked.

## Question Helper of 0.6.0

In 0.6.0 the app comes with a fourth tool, the Question Helper. It takes a picture of a question by dropping or pasting an image, choosing a file or using the camera, and sends it to the service chosen in AI Settings. The answer is written as it arrives. **Answer** asks for the final answer first; **Explain** asks for the steps. The tool declares `.camera` and `.aiAnswer`, so it is a shared tool: it gets an ordinary window that cannot be hidden, and it is not offered in the island. No capture was repeated for it.

**Build and tests.** `swift build` and the release product built with no errors or warnings. `scripts/test.sh` ran 66 tests in each of English, Simplified Chinese and Japanese; all passed. Three tests are left out unless asked for: the real pointer, the keyboard and the keychain. The output had no layout warnings.

**Pictures.** The tests draw thirty-two pictures in each language. The thirty of 0.5.0 were the same in English and Japanese as before; the settings window in Simplified Chinese came out 1000×940 as in the earlier good run. Two are new: `solve-empty` and `solve-answered`. Nobody has looked at them by hand. Text recognition read the labels, the placeholder, the question in the test picture and the answer in all three languages. The 0.6.0 README used the English pair.

**The picture and the request.** A test draws a picture in memory. It checks that a PNG within the limit goes as it is, that a 2200×1100 picture is reduced to 2048 pixels on its long side and encoded for upload, that a 1400×1400 picture with transparency and too large for PNG is put on white and goes as JPEG under the limit, and that data that is not a picture is refused. A pasteboard of the test's own gives the picture back; the user's clipboard was not read. The request carries the picture as an image part with its media type, followed by the question text. The quick mode sends the answer-first instruction and `preference: .fast`; the explain mode sends the step-by-step instruction and `.balanced`; an optional note is added to the question text. The request goes through `context.ai`, so the tool never sees a key.

**The window.** The window is declared `.shared`, is not hidden from sharing according to the window server, and cannot be hidden. An island with the note and the Question Helper offers only the note. With a provider that answers from a script, the answer is written as it arrives, a refusal removes what had arrived before it, an answer cut off at the length limit is kept and marked, a missing key is reported and the picture stays for another try, and stopping keeps what had arrived. Starting over cancels an answer still on its way. The controls were sent actions directly, not clicked.

**The camera.** The camera was a stand-in: it records starting, capturing and stopping and gives a picture the test made. The tests check that starting shows its preview and offers Take Photo, that taking a photo stops the live picture and keeps the photo, that leaving the front stops a camera still on and keeps the photo, and that a camera which is not allowed says so and leaves the picture alone. While a start waits for permission or a photo is still being taken, the other controls are off; starting over drops the late answer, so neither a late start nor a late photo replaces the cleared question. The real camera, the system's camera permission prompt and a photo taken by hardware were not used.

Not checked: this version was not started on screen, and nobody has operated it by hand. No request was sent with a real key to either service, so the picture request and the answer are untried against the real services. The real camera was not opened and no photo was taken. The file panel, dragging a picture in and pasting from the user's clipboard were not exercised by hand. No search or question-bank API was called: the tool reads the picture with the model chosen in AI Settings.

## Capture interfaces

One recording program, one capture path at a time, with text and with a web page as content. Both gave the same result.

| Capture path | Variants | Result |
|---|---|---|
| ScreenCaptureKit display stream: 1x, 2x, 120 fps, three HDR configurations, 10-bit, Display P3 | 8 | Not readable |
| ScreenCaptureKit stream filtered by window or by app | 3 | Not readable |
| ScreenCaptureKit screenshot interfaces | 4 | Not readable |
| `CGWindowListCreateImage` by region and by window, `CGDisplayCreateImage` | 3 | Not readable |
| `screencapture` tool, by region and by window | 2 | Not readable |
| `screencapture -v`, the recorder behind ⇧⌘5 | 1 | Not readable |
| **`CGDisplayStream`**: default, 10-bit, unlimited frame rate | 3 | **Readable** |
| **`AVCaptureScreenInput`**: 60 and 120 fps | 2 | **Readable** |

Two more checks on the same window, with three interfaces recording at once:

- **While it moves, resizes and changes its content**, for seven seconds. ScreenCaptureKit showed the content in 0 of 162 frames with text and 0 of 148 with a web page. `CGDisplayStream` and `AVCaptureScreenInput` showed it in every frame.
- **While it opens and closes.** Recording started before the window appeared and ended after it was gone. ScreenCaptureKit showed the content in none of its frames. The two older interfaces showed it for as long as it was on screen.

## Applications

Sharing the entire screen in each case.

| Application | How it was checked | Result |
|---|---|---|
| Zoom 6.7.2 (Intel build under Rosetta, default share settings) | Screen share with Zoom's local recording, three passes; the recording was sampled at three frames per second | Not readable |
| Chrome 159, `getDisplayMedia` | Six frames per case, captured by the page | Not readable |
| Safari 27.2, `getDisplayMedia` | Six frames per case, captured by the page | Not readable |
| Microsoft Teams 26225.1706 | A person joined the meeting from a phone and looked at the shared picture | Not visible on the phone, visible to the presenter |

In each case an unprotected window in the same place was readable, so the capture itself worked.

The Teams result is one person's observation, without a recording. The Zoom result is from the local recording; what another participant receives was not checked separately.

## Other windows of the app

Measured with the earlier build. The views in the current version build their menus the same way, and a test checks that the menu holds editing commands only. The island's "⋯" menu holds commands only, none of your content, and was not measured with a capture.

| Case | Result |
|---|---|
| Stock context menu of a text view, which quotes the selection in "Look Up", guard off | Readable through ScreenCaptureKit and through the older interfaces |
| The same stock menu, guard on | Not readable through ScreenCaptureKit, still readable through the older interfaces |
| Menu with editing commands only, as in `OffAirTextView` | Not readable through either |
| Stock context menu of a web view | Readable |
| Reduced menu, as in `OffAirWebView` | Not readable |

Removing the force-click gesture, switching off correction bubbles and hiding the content while minimised were not measured with a capture.

## Not tested

- Any other macOS version, and Intel Macs.
- OBS and other streaming software.
- Sharing a single window or a browser tab instead of the entire screen.
- Other versions and other capture modes of Zoom and Teams, cloud recording, and Zoom's Apple silicon build.
- Firefox and Edge.
- Input method candidate windows, drag images, picture-in-picture.
- Images as content in the current window design.
- The island with a real hand on the pointer and the keyboard, and on a display without a camera housing.
- External displays and AirPlay.


## 0.7.0 local verification

The locally signed 0.7.0 bundle passed codesign verification and its doctor check on macOS 27.2.1. Both initial protection and re-protection through OffAirWindow returned the window server state none. This check does not sample a recording.

All three language runs reported 77 tests, with 74 passing and the keyboard, real pointer and login keychain tests skipped in each run. The host uses the Command Line Tools testing framework. Its linker warns about a macOS 14 test framework with the package targeting macOS 13. This does not verify the app on macOS 13.

- Window server checks cover the protected workbench window and island, speech tools, plugin store and usage panel. The registry also accepted capture capabilities with a protected layout. No external meeting or recorder was used to certify 0.7.
- Generated images, synthetic PDFs, a private pasteboard and scripted providers exercised import order, grouping, note and mode selection, stop and resume, refusals, rate limits, failed-item retries, closing and CSV quoting. The multi-file private pasteboard printed sandbox extension warnings, but the file order and contents assertions passed.
- Stand-ins exercised region selection, voice transcription, translation, interview context, cancellation and template installation. Usage tests used synthetic events for both protocols and checked day boundaries, cache totals and pricing. The usage panel image contains test data.
- Real camera and microphone capture, system audio, speech language availability, region selection on a physical display, global shortcut conflicts, live provider requests, permission prompts and the file panels still need hands-on validation.

### GPT settings

The app tests use an in-memory key store and a simulated OpenAI endpoint. They select each of the 15 models, check that Chat and AI Workbench share the selection, and verify that an older service key stays untouched. Request tests cover unknown model IDs, a model change after submission, paginated model lists, an empty match and a rejected key. These checks establish local behavior only. No live OpenAI key, account access or billing was tested.

### Island tool picker and main window

The updated test list contained 84 tests. Some uninterrupted runs ended without a completion summary. Four serial groups covered the full list in English, Simplified Chinese and Japanese. Each language had 81 passes and the same three opt-in tests skipped for the real pointer, keyboard and login keychain.

Transparent AppKit windows exercised both picker destinations, the compact command menu and the back button’s navigation logic. Tests checked that browsing tools leaves the island’s keyboard ownership unchanged, that page switches reuse the window, and that notes, web navigation controls and separate template queues survive a round trip. Another check turned off protection before switching to settings and verified that protection was restored. Screenshots were rendered from test views. No real microphone, camera or keyboard input was needed.

## 0.8.0 updates

On Apple silicon with macOS 27.2.1, the release ZIP was unpacked and checked with codesign, `--version` and `doctor --json`. A custom-name build had no feed URL. The pinned Sparkle tools verified the published-format appcast and ZIP signatures and rejected separately modified copies of both.

An isolated test app used a separate bundle identifier, a disposable signing key and a loopback server. The updater reported automatic checks and downloads enabled with an 86,400-second interval. Starting a background check from a simulated 0.7.9 downloaded and extracted the test build. After the test app quit, its replacement passed code signature verification and reported 0.8.0. This exercises the install path without waiting a day or replacing a running user copy. It does not test first-launch Gatekeeper approval on another Mac.

The test list contained 86 tests. Counting unique completed tests across serial runs and smaller filtered retries, each of English, Simplified Chinese and Japanese had 83 passes. The same three opt-in checks for keyboard, real pointer and login keychain were skipped. Some runs ended early with a zero exit status, so the counts were checked by name against the test list.

## 0.9.0 island, capture and usage

Serial runs of `scripts/test.sh --no-parallel` completed in English, Simplified Chinese and Japanese. Each run reported 88 tests, with 84 passes and four opt-in checks skipped. The real hotkey registration test also passed separately with `OFFAIR_HOTKEY_TEST=1`. A targeted run with `OFFAIR_MENU_TEST=1` sent a click directly to a model tile inside a transparent island and verified that the selection changed, the panel returned to its reading size and the keyboard stayed with the previous app. Run these two filters separately. In a combined opt-in run the process exited after the click test without a completion summary.

The three remaining optional checks use the real pointer (`OFFAIR_POINTER_TEST`), take keyboard focus (`OFFAIR_KEYBOARD_TEST`) or create and delete a temporary login keychain entry (`OFFAIR_KEYCHAIN_TEST`). They were left off.

Tests with simulated input covered area and display capture, cancellation, deletion during a batch and changing the model for future submissions. A SQLite fixture covered session and proxy overlap, archived days and cache accounting. The README images use native views with simulated answers, speech and usage. The tests made no billable model requests. Meeting applications and macOS 13 were not retested for this release.
