# What was tested

All of this was measured on one machine: an Apple silicon MacBook Pro with a 2x built-in display, macOS 27.2.1 (26B131), in December 2026. Results on other macOS versions are unknown.

## Method

A test window showed a random six-character code. A second, unprotected area next to it showed a different code. Each capture method recorded the part of the screen that held both, and text recognition looked for the two codes in what was recorded.

- "Not readable" means the protected code was not found while the unprotected code was. The capture worked and the window was left out.
- "Readable" means the protected code was found.

The measurements below were taken before the 0.1.0 interface existed, with two kinds of window that carry the same setting OffAir applies, `sharingType = .none`, reported as sharing state `none` by the window server:

- a bare test window, used for the applications;
- an earlier build of the app with a plainer interface, used for the capture interfaces and for the menus.

OffAir 0.1.0 reports the same state for its windows; the automated tests and `offair doctor` check that. The capture measurements have not been repeated against the 0.1.0 windows yet.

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

Measured with the earlier build. The views in 0.1.0 build their menus the same way, and a test checks that the menu holds editing commands only.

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
- External displays and AirPlay.
