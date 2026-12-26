# How it works

Everything here was observed on macOS 27.2.1 on Apple silicon. Other versions may differ; `offair doctor` repeats the central checks on your system.

## The setting

Every window has a sharing type. The default, `.readOnly`, lets other processes read the window's pixels. `NSWindow.sharingType = .none` forbids it. The window server keeps its own copy of this value, visible as `kCGWindowSharingState` in `CGWindowListCopyWindowInfo`, and it is the window server's copy that decides what capture interfaces receive.

With the state at `none`:

- ScreenCaptureKit leaves the window out of display streams and screenshots. Whatever is behind the window shows through, as if it were not there.
- `CGWindowListCreateImage`, `CGDisplayCreateImage` and the `screencapture` tool leave it out as well.
- `CGDisplayStream` and `AVCaptureScreenInput` deliver frames that include the window.

You keep seeing the window in all cases. It is an ordinary window on your display.

## What "confirmed" means

`window.isHiddenFromScreenSharing`, `OffAirWindow.status` and the green capsule in the app all read the window server's copy of the state. They do not read `sharingType` back, for the reason in the next section.

Two things follow.

The window server reports a window only after it has been ordered in and the run loop has come around once. Before that there is no state to read, and nothing on screen to capture. `OffAirWindow` waits for that moment; if a visible window is still unreported after a second, it counts as a failure.

Confirmation covers the setting, not the recorder. If a recorder uses an interface that ignores the setting, the state is still `none` and OffAir still says "hidden".

## Hiding the same window twice does not work

Take a window that is on screen and change its sharing type step by step:

| Step | `sharingType` reads | Window server reports |
|---|---|---|
| new window | `.readOnly` | `readOnly` |
| set `.none` | `.none` | `none` |
| set `.readOnly` | `.none` | `readOnly` |
| set `.none` | `.none` | `readOnly` |

After the first `.none`, the property reads `.none` forever, and a second `.none` never reaches the window server. Going through `.readWrite` first does not help, and neither does making the changes before the window is first shown. An app that toggles the property and trusts what it reads back shows its window to viewers while believing it is hidden.

`OffAirWindow` therefore never changes the setting of an existing window. Each underlying `NSWindow` gets its sharing type once, at creation. When you change `isProtected`, a new window is created with the wanted type, and the content view or content view controller, the toolbar, title bar accessories, delegate, frame, level, size limits, child windows and first responder move over. The old window is ordered out without being closed, so no close notification fires. The new window has its setting before it is ever shown, which leaves no frame in which it is on screen unprotected.

Consequences for your code:

- `OffAirWindow.window` changes when protection is switched. Hold on to the `OffAirWindow`. Use `onWindowReplaced` if you keep state per `NSWindow`.
- The switch is refused while the window is in full screen.
- The SwiftUI modifier and `NSWindow.hideFromScreenSharing()` cannot replace a window they do not own. They are reliable for switching protection on once.

## The island

The app's island is an `OffAirWindow` whose window is a borderless, non-activating panel at status bar level, on the display with the camera housing. Everything above applies to it unchanged: it gets its sharing type at creation, and switching protection replaces the panel.

Three things about it are not obvious.

**It must not take the keyboard by itself.** AppKit hands the keyboard to a window on its own initiative at times, when an app starts for one. A panel that can become key then takes the keyboard away from the app in front, without any sign on screen, because an app without a Dock icon and a menu bar shows none. The island's panel therefore refuses to become key until something that is typed into is clicked, and refuses again once it has let go. Pointing at the island, opening it and pressing its buttons leave the keyboard where it was.

**Giving the keyboard back.** A non-activating panel that is key keeps the keyboard until it leaves the screen. On Escape the island orders its panel out and in again within one screen update, and the window that had the keyboard before has it again. When OffAir did come forward, for a file panel, it afterwards activates the app that was in front before.

**Opening and closing.** The panel takes the size of the open island at once and a black shape inside it grows from the camera housing, so the window server never has to animate a window. The shape and the two views in it are animated together, explicitly: left to implicit animations, the views lag behind the shape and the content slides. Closing, the views keep their frames until the animation is over, because a text view stops drawing as soon as its frame leaves the visible area and the text would vanish before the island has closed.

The closed island is above the menu bar and wider than the camera housing. It can cover the end of a long menu bar; the app has a setting that keeps it to the width of the housing.

## Other windows of the same app

Hiding one window does not hide what the app shows elsewhere.

| Where content can appear | What OffAir does |
|---|---|
| Context menu of a text view. The stock menu starts with "Look Up “selected text”". | `OffAirTextView` offers Cut, Copy, Paste and Select All only. |
| Context menu of a web view, with Look Up, Translate, Share and Services. | `OffAirWebView` keeps copy, paste, back, forward and reload. |
| The Look Up popover opened by a force click. Another process draws it. | The gesture is removed from both views. |
| Correction bubbles, completion lists, data detectors, Writing Tools. | Switched off in `OffAirTextView`. |
| Menus, sheets, panels and popovers in general. | `OffAirGuard` marks every window the app opens as not shareable. |
| The thumbnail in the Dock after minimising. | `OffAirWindow` hides the content while minimised. |
| The window title, which capture software can list. | The app uses a fixed title. In your own app, choose one that says nothing. |

`OffAirGuard` has the same limit as the main setting: the two older stream interfaces ignore it. That is why the views above remove content from menus instead of only hiding the menus.

Not solvable from inside an app:

- The candidate window of an input method belongs to the input method.
- The drag image that follows the pointer is drawn by the system.
- Picture-in-picture video belongs to a system process.

## What was tried and dropped

- **A capture-proof video layer as a mask.** `AVSampleBufferDisplayLayer.preventsCapture` does keep its content out of every capture interface tried, the two older ones included. While a screen share is running, the layer is also blank on the presenter's own display. A window its owner cannot read is no use, so the layer is not part of OffAir.
- **Text brighter than white.** On a display with HDR headroom, text can be drawn above the level that 8-bit capture clips to white. It is readable in the shared picture anyway.
- **Hiding when a recorder starts.** The window server knows when something is watching the screen, but not through which interface. Hiding on that signal would blank the window during every ordinary screen share.
