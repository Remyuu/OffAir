# Plugins in OffAir

Open **Plugin Store** from the island tool grid or press ⇧⌘P with OffAir focused. The catalog lives on this Mac and works without a marketplace account.

Click a card with an arrow to open it in the same island or window as the store. The back arrow returns to the store. **Manage** shows switches for optional tools and removal buttons for installed templates. Choose **Done** to return to the launcher.

- **Built-in tools** are Swift classes registered by the host. Disabling an optional tool stops active listening or batch processing, removes its launch commands and suspends its existing windows. Re-enable it to return to those windows. Notes and web pages remain available to the command line.
- **AI templates** run inside AI Workbench. Choose Install on a suggested template, then click its card. Each template keeps its own queue until you remove the template or close its host.
- **Local imports** use the same template format. Try [checklist.json](plugins/checklist.json) with Import JSON. The store accepts a UTF-8 object up to 32 KiB. Choose a new ID when the current one is taken.

| Field | Meaning |
|---|---|
| id | 1–48 characters, starting with a lowercase English letter, followed by lowercase letters, digits or hyphens |
| title | Short, single-line display name, up to 42 characters |
| description | What the action does, up to 160 characters |
| instruction | Plain text sent as the model instruction, up to 8,000 characters |

A template contains no executable code. Its instruction is stored in local preferences and accompanies every request from that template’s page. Read it before importing and keep secrets out of it. A template cannot choose another endpoint or access the host's keys.

## Native tools

For a new microphone, screen or interactive tool, use [OffAirTool](TOOLS.md) and add the type to BuiltInTools in the source tree. Set the window layout in its manifest. The store lists registered native tools. A window-only layout and an island layout both start protected. Keep original content in OffAirTextView or OffAirWebView and request file panels through the host.

A tool declaring screenCapture can use the optional context.screen to ask the user to select a rectangle on macOS 14 or later. Cancel an outstanding selection on deactivation. The host creates protected selection panels and omits its own application from the ScreenCaptureKit filter. The model receives no screen data until the tool explicitly makes a request.

For a new operation that works with the existing workbench, add an AIAction to WorkbenchActions. One action handles a text item or an ordered group of images. It cannot change the provider. An app may record local aggregates by assigning a UsageLedger to its AIService. Library-only services have metering turned off by default.
