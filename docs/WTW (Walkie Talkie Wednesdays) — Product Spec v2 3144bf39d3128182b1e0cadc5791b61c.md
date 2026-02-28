# WTW (Walkie Talkie Wednesdays) — Product Spec v2

# Overview

WTW (Walkie Talkie Wednesdays) is a macOS menu bar app paired with a Chrome extension that provides global push-to-talk functionality for Google Meet. Unlike audio-interception approaches, WTW drives Meet's own UI controls directly — toggling Meet's native mute and camera buttons. This means Meet's UI, participant indicators, and status signals all remain accurate and in sync.

The system consists of two components that communicate over a local WebSocket connection: a native Swift menu bar app that captures global keyboard events and displays call state, and a Chrome extension that observes and controls the Google Meet interface.

---

# Architecture

```
┌──────────────────────────┐     WebSocket       ┌───────────────────────────┐
│  WTW Swift App            │ ◄─────────────────► │  WTW Chrome Extension     │
│  (macOS menu bar)         │  ws://localhost:    │  Service Worker            │
│                           │  48923              │       ↓                   │
│  • Global hotkey (PTT)    │                     │  Content Script            │
│  • Mic status display     │                     │  (meet.google.com only)    │
│  • Video status display   │                     │                           │
│  • Video toggle control   │                     │  • Clicks Meet mute btn   │
│  • Settings menu          │                     │  • Clicks Meet video btn  │
│                           │                     │  • Observes DOM state     │
└──────────────────────────┘                     └───────────────────────────┘
```

---

# Component 1: Swift Menu Bar App

## Purpose

Captures global keyboard events (key-down and key-up) regardless of which application has focus, displays the current Google Meet mic/video state in the macOS menu bar, and relays commands to the Chrome extension over a local WebSocket.

## Menu Bar Presence

The app lives exclusively in the macOS menu bar — no Dock icon, no main window.

**Menu bar icon:** A compact status display showing two indicators — a microphone icon and a camera icon. Each icon reflects the live state reported by the extension.

**Icon states:**

| State | Mic Icon | Camera Icon |
| --- | --- | --- |
| No active Meet | Gray mic | Gray camera |
| Meet active, mic muted | Red mic with slash | (reflects current state) |
| Meet active, mic live | Green mic | (reflects current state) |
| Meet active, video off | (reflects current state) | Red camera with slash |
| Meet active, video on | (reflects current state) | Green camera |
| Extension disconnected | Gray mic with ! badge | Gray camera with ! badge |

When PTT is engaged (user is holding the shortcut key), the mic icon transitions to the live state and back when released — reflecting what is actually happening in Meet.

**Click behavior:** Clicking the menu bar icon opens the drop-down menu. The icon itself does not act as a PTT button since we need space for the status indicators.

## Drop-down Menu

Clicking the menu bar icon opens the control and settings menu:

| Menu Item | Description |
| --- | --- |
| **Meet Status** | Shows "Connected to Meet in [tab title]" or "No active Meet session" or "Extension not connected." Non-clickable status line |
| --- | Separator |
| **Microphone: On / Muted** | Toggles Meet's mute state. Displays current state inline. Clicking sends a toggle command |
| **Video: On / Off** | Toggles Meet's camera state. Displays current state inline. Clicking sends a toggle command |
| --- | Separator |
| **Set PTT Shortcut…** | Opens a hotkey recorder overlay. Displays current shortcut (e.g., "Current: Right Option") |
| --- | Separator |
| **Start on Login** | Toggle for launching at macOS login |
| **Quit WTW** | Exits the app |

The menu is designed to be extensible — future features can be added as additional menu items or submenus between the separators.

## Global Hotkey System

**Default shortcut:** Right Option key (rarely used by other apps, easy to hold with one hand).

**Hotkey recording:** When "Set PTT Shortcut…" is selected, a small floating panel appears prompting "Press your desired shortcut key or combination." The app captures the next key event and saves it. Supports single keys, modifier keys alone (e.g., Right Option), and modifier+key combos (e.g., Ctrl+Space).

**Key event handling:** Uses CGEvent taps at the HID level or NSEvent.addGlobalMonitorForEvents to detect key-down and key-up events globally, regardless of which application is focused.

**Push-to-talk behavior:**

Key-down of configured shortcut: If mic is currently muted, send unmute command over WebSocket and set an internal pttInitiatedUnmute flag to true. If mic is already unmuted (user manually unmuted in Meet), set the flag to false and do nothing.

Key-up of configured shortcut: If pttInitiatedUnmute is true, send mute command over WebSocket. If false, do nothing — don't fight the user if they manually unmuted in Meet.

Key repeat events are ignored — only first key-down triggers unmute.

**Edge case — user manually unmutes in Meet:** The extension reports state changes back to the app via the state_update event. If the user unmutes via Meet's own Ctrl+D shortcut or by clicking Meet's mute button, the app updates its display accordingly. The pttInitiatedUnmute flag ensures PTT does not interfere.

## WebSocket Server

The Swift app runs a local WebSocket server on ws://[localhost:48923](http://localhost:48923) (or a configurable port).

**Protocol — App to Extension (commands):**

```
{"action": "unmute"}
{"action": "mute"}
{"action": "toggle_video"}
{"action": "status_request"}
```

**Protocol — Extension to App (state updates):**

```
{"event": "connected", "version": "1.0"}
{"event": "meet_joined", "tabId": 123, "tabTitle": "Team Standup - Google Meet"}
{"event": "meet_left", "tabId": 123}
{"event": "state_update", "tabId": 123, "mic": "muted|unmuted", "video": "on|off"}
{"event": "error", "message": "..."}
```

The state_update event is sent whenever Meet's mic or video state changes — whether triggered by WTW or by the user interacting with Meet directly. This keeps the menu bar always in sync.

The server accepts multiple concurrent connections and broadcasts commands to all connected clients.

## Persistence

Settings stored in UserDefaults: configured shortcut key (key code + modifiers), WebSocket port, launch at login preference.

---

# Component 2: Chrome Extension

## Purpose

Observes the Google Meet UI to read mic/video state, reports state changes to the Swift app over WebSocket, and toggles Meet's native mute and video controls on command.

## Manifest (v3)

```
{
  "manifest_version": 3,
  "name": "WTW - Walkie Talkie Wednesdays",
  "permissions": ["tabs"],
  "host_permissions": ["https://meet.google.com/*"],
  "background": {"service_worker": "background.js"},
  "content_scripts": [
    {
      "matches": ["https://meet.google.com/*"],
      "js": ["meet-controller.js"],
      "run_at": "document_idle"
    }
  ]
}
```

Permissions are narrowly scoped to [meet.google.com](http://meet.google.com) only.

## Content Script: Meet Controller (meet-controller.js)

This script runs in the ISOLATED world on Google Meet pages. It does not need MAIN world access since it interacts with the DOM, not JavaScript APIs.

### 1. Detecting Meet State

The script identifies Meet's mute and video buttons via DOM queries. Meet uses data-is-muted attributes and ARIA labels on its control buttons. The script uses a MutationObserver on the button elements and their parent containers to detect state changes in real time.

Approximate selectors (must be validated against current Meet DOM): Mic button via button with aria-label containing "microphone" or elements with data-is-muted. Video button via button with aria-label containing "camera". State determined by aria-label containing "Turn on" (currently off) vs "Turn off" (currently on).

Meet's DOM structure changes periodically. The script should use multiple selector strategies with fallbacks and log warnings when selectors fail.

### 2. Toggling Controls

On receiving a mute, unmute, or toggle_video command relayed from the service worker:

**Mute/Unmute:** The script reads the current mic state. If the requested state differs from the current state, it programmatically clicks Meet's mute button via [element.click](http://element.click)(). If the state already matches, it does nothing.

**Toggle Video:** The script clicks Meet's video button.

Simulating keyboard shortcuts (Ctrl+D for mic, Ctrl+E for video) is an alternative fallback if direct button clicking proves unreliable.

### 3. Reporting State

Whenever a state change is detected via MutationObserver, the script sends a message to the service worker with the current mic and video state. This is also sent on initial load once the buttons are found, and periodically as a heartbeat (every 5 seconds) to keep the Swift app in sync.

### 4. Detecting Meeting Lifecycle

The script detects when the user has joined a meeting (control buttons become visible) and when they have left (buttons disappear or page navigates). It sends meet_joined and meet_left events accordingly.

**Waiting for Meet to load:** Meet's UI loads progressively. The content script should poll or use MutationObserver on the document body to wait for the control bar to appear. A timeout of 30 seconds prevents indefinite waiting on non-meeting Meet pages like the lobby.

## Service Worker (background.js)

**WebSocket client:** Connects to ws://[localhost:48923](http://localhost:48923) on startup. Implements reconnection with exponential backoff (1s, 2s, 4s, 8s, max 30s) so it recovers gracefully when the Swift app restarts.

**Message routing:** On receiving a command from the WebSocket (mute, unmute, toggle_video), the service worker forwards it to the active Meet tab via chrome.tabs.sendMessage.

**Tab tracking:** Maintains the ID of the active Meet tab (the one that most recently sent a meet_joined event). If multiple Meet tabs exist, commands are sent to the most recently active one. Listens for chrome.tabs.onRemoved and chrome.tabs.onUpdated to clean up stale tab references.

**State relay:** When the content script reports a state update, the service worker forwards it to the Swift app over WebSocket.

## Standalone Mode (chrome.commands Fallback)

The extension is designed to be useful on its own without the Swift app installed. It operates in two modes based on WebSocket connection state.

**Manifest commands declaration:**

```
"commands": {
  "toggle-mute": {
    "suggested_key": {"default": "Alt+M"},
    "description": "Toggle microphone",
    "global": true
  },
  "toggle-video": {
    "suggested_key": {"default": "Alt+V"},
    "description": "Toggle video",
    "global": true
  }
}
```

**Standalone mode (WebSocket disconnected):** When the extension cannot connect to the Swift app (or the Swift app is not installed), the chrome.commands global shortcuts are active. Pressing Alt+M toggles the mic, pressing Alt+V toggles video. This is toggle behavior, not push-to-talk — Chrome's commands API only fires on key-down, it cannot detect key-up. The extension badge or icon should indicate it's in standalone mode.

**Connected mode (WebSocket connected):** When the Swift app is connected, the extension ignores chrome.commands input entirely. The Swift app drives all mute/unmute/video actions via WebSocket, enabling true push-to-talk with key-up detection. The extension badge or icon should indicate it's in connected/PTT mode.

**Mode switching:** The service worker tracks connection state. The chrome.commands listener is always registered (it must be, since it's declared in the manifest), but the handler checks a `swiftAppConnected` boolean before acting. When the WebSocket connects, the flag is set to true and commands are ignored. When it disconnects, the flag is set to false and commands become active again. This transition is seamless — if the Swift app crashes mid-call, the extension falls back to toggle mode immediately.

**User-facing distinction:** The extension could show a small badge on its toolbar icon: "PTT" when connected to the Swift app, "TOG" or nothing when in standalone toggle mode. This helps the user understand which mode they're in without needing to open the menu.

---

# User Experience

## First Launch Flow

1. User installs the Swift app and the Chrome extension
2. Swift app appears in menu bar with gray/disconnected icons
3. Chrome extension service worker connects to the local WebSocket
4. Menu bar icons update to show connected but no active Meet state (gray icons, no error badge)
5. User opens Google Meet and joins a meeting
6. Extension detects the meeting, reads initial mic/video state, and reports it
7. Menu bar icons update to reflect live mic and video state
8. User holds configured shortcut key (default: Right Option) to talk
9. Extension clicks Meet's unmute button — Meet shows the user as unmuted, other participants see the change
10. User releases key — extension clicks Meet's mute button
11. Menu bar icons update in real time throughout

## Accessibility Permission

On first use, macOS will prompt the user to grant Accessibility permissions (required for global key event monitoring). The app should detect if this permission is missing and show a helpful prompt directing the user to System Settings, Privacy and Security, Accessibility.

## Keyboard Shortcut Interactions

The PTT shortcut operates at the OS level, firing even when another app is focused. If the user sets a shortcut that conflicts with another app, WTW's global monitor will still capture it but it may also trigger the other app's action. The hotkey recorder should warn about common conflict-prone combos.

Meet's own Ctrl+D shortcut continues to work independently. If the user toggles mute via Ctrl+D while in Meet, the extension's MutationObserver detects the change and reports the new state to the Swift app, keeping everything in sync.

---

# Security Considerations

WebSocket server binds to [localhost](http://localhost) only — not accessible from other machines. WebSocket port is configurable to avoid conflicts. Extension only reads DOM state and clicks buttons — no audio/video data is accessed or transmitted. No data leaves the user's machine. Extension permissions narrowly scoped to [meet.google.com](http://meet.google.com).

---

# Risks and Mitigations

| Risk | Impact | Mitigation |
| --- | --- | --- |
| **Meet DOM changes** | Selectors break, buttons not found | Multiple selector strategies with fallbacks. Log warnings. Degrade gracefully — report unable to find controls rather than crash |
| **Meet redesign** | Major UI overhaul breaks everything | Content script is the only component that touches the DOM, making updates a quick fix |
| **Latency** | Noticeable delay between key press and unmute | WebSocket is sub-millisecond locally. DOM click propagation is fast. Main risk is Meet's own processing time — should be imperceptible |
| **Multiple Meet tabs** | Ambiguity about which tab to control | Default to most recently joined meeting. Could add tab selection in future |
| **Key repeat flooding** | Holding PTT sends repeated keyDown events | Swift app debounces: only first key-down triggers unmute. Ignore all events while in holding state |

---

# Future Extensibility

Potential additions via additional menu items and extension capabilities: toggle mode as an alternative to PTT, sound effects (walkie-talkie click on key events), multi-service support (content scripts for Zoom web, Teams, etc. using same pattern with different selectors), screen sharing toggle from menu bar, participant count in the menu bar, meeting timer showing call duration, hand raise toggle from the menu bar, extension popup with detailed meeting state.

---

# Technical Requirements

## Swift App

macOS 13+ (Ventura), Swift 5.9+, no third-party dependencies (Foundation, AppKit, Network framework for WebSocket), signed and notarized for distribution or Developer ID for personal use.

## Chrome Extension

Manifest V3, Chrome 110+, no third-party dependencies, scoped to [meet.google.com](http://meet.google.com) only.

## Development Tools

Xcode 15+ for the Swift app. Any text editor for the Chrome extension (vanilla JS).

---

# Open Questions

1. **PTT default mute on join:** Should WTW auto-mute the user when they join a Meet, or respect whatever state Meet starts in? Auto-muting aligns with PTT philosophy but could be surprising. Recommendation: respect Meet's initial state and let PTT work from there.
2. **Multiple Meet tabs:** If the user has multiple sessions open, should WTW show state for all of them? For v1, controlling the most recently active tab is sufficient.
3. **Selector stability:** Meet's button selectors need to be validated against the current DOM and documented separately so they are easy to update. Consider a selector config that can be updated without a full extension release.
4. **Simulated click vs keyboard shortcut:** For toggling mute/video, we can click the button element directly or simulate Ctrl+D / Ctrl+E. Button clicking is more reliable if we can find the element; keyboard simulation is more resilient to DOM changes. Worth testing both.

[WTW — Implementation Plan](WTW%20(Walkie%20Talkie%20Wednesdays)%20%E2%80%94%20Product%20Spec%20v2/WTW%20%E2%80%94%20Implementation%20Plan%203144bf39d31281ccabd6fe0731c3dcd0.md)

[WTW Implementation Plan v2](WTW%20(Walkie%20Talkie%20Wednesdays)%20%E2%80%94%20Product%20Spec%20v2/WTW%20Implementation%20Plan%20v2%203144bf39d312816ba031ed6ad2742795.md)