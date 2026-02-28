# WTW — Walkie Talkie Wednesdays

A lightweight macOS menu bar app that adds push-to-talk (PTT) and quick-toggle mute to Google Meet. Press a global keyboard shortcut to unmute while held, or double-tap to toggle mute on/off.

## Requirements

- macOS 13.0 or later
- [WTW Chrome Extension](https://github.com/cannuk/wtw-extension) — **required** for the app to control Google Meet

The native app communicates with the Chrome extension over a local WebSocket (port 48923). Without the extension installed and running in Chrome, the app has nothing to connect to.

## Install

### Download (recommended)

1. Grab the latest `WTW-x.x.x.dmg` from [Releases](https://github.com/cannuk/wtw-app/releases)
2. Open the DMG and drag **WTW.app** to your **Applications** folder
3. Launch WTW — it will appear in your menu bar as a walkie-talkie icon
4. On first launch, macOS will warn the app is from an unidentified developer. Right-click the app and choose **Open**, then click **Open** in the dialog

### Build from source

Requires Xcode Command Line Tools (Swift 5.9+):

```bash
# Clone
git clone https://github.com/cannuk/wtw-app.git
cd wtw-app

# Build and run
make run

# Or build a release DMG
make package
```

## Setup

1. Install the [WTW Chrome Extension](https://github.com/cannuk/wtw-extension) in Chrome
2. Launch WTW — the menu bar icon appears
3. Join a Google Meet call — the extension connects automatically
4. Grant **Accessibility** permission when prompted (required for key-up detection outside Chrome)

## Usage

### Push-to-Talk (PTT)

- **Hold** the shortcut key to unmute; releasing re-mutes
- **Double-tap** the shortcut key to toggle mute on/off permanently

### Default Shortcut

**⌥M** (Option + M). Change it via the menu bar: click the walkie-talkie icon → **Change Shortcut…**

### Menu Bar

Click the walkie-talkie icon to see:

- Connection status (browser extension + Google Meet)
- Mic and camera state (click to toggle)
- Current PTT shortcut
- Launch at Login toggle

### Menu Bar Icon States

| Icon Color | Meaning |
|---|---|
| Default (template) | No meeting / disconnected |
| Green | Mic is on (unmuted) |
| Red | Mic is muted |
| Yellow | PTT active (temporarily unmuted) |

## How It Works

```
┌──────────────┐    WebSocket     ┌──────────────────┐    DOM injection    ┌─────────────┐
│  WTW App     │◄────────────────►│  Chrome Extension │◄──────────────────►│ Google Meet │
│  (menu bar)  │   localhost:48923│  (content script) │                    │  (browser)  │
└──────────────┘                  └──────────────────┘                    └─────────────┘
```

1. The **Chrome extension** injects into Google Meet tabs, reads mic/camera state from the DOM, and listens for mute/unmute commands
2. The **native app** runs a WebSocket server on `localhost:48923`
3. The extension connects to the app and sends state updates (`mic: muted/on`, `video: off/on`)
4. When the user presses the PTT shortcut, the app sends `mute`/`unmute` commands back to the extension
5. The extension clicks the corresponding Meet button in the DOM

## Makefile

| Command | Description |
|---|---|
| `make build` | Debug build |
| `make release` | Release build |
| `make run` | Build and launch the app |
| `make package` | Release build + DMG installer |
| `make clean` | Remove build artifacts |

## Permissions

On first launch macOS will show several permission prompts. All are required for full functionality:

### Incoming Network Connections

macOS will ask **"Do you want the application WTW to accept incoming network connections?"** — click **Allow**. The app runs a local WebSocket server on `localhost:48923` that the Chrome extension connects to. This is local-only traffic and does not expose anything to the internet.

### Accessibility

macOS will prompt to grant Accessibility access in **System Settings → Privacy & Security → Accessibility**. This is required for the PTT shortcut to detect key-up (release) events when apps other than WTW are focused. Without it, the shortcut key-down will work but releasing the key won't re-mute — PTT will get "stuck on."

### Login Items

WTW registers itself as a Login Item on first launch so it starts automatically when you log in. You can disable this anytime via:

- The WTW menu bar menu → uncheck **Launch at Login**, or
- **System Settings → General → Login Items** → toggle WTW off

## License

MIT
