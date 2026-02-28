# WTW Implementation Plan v2

# Implementation Plan

This plan breaks the WTW build into two phases. Phase 1 delivers a fully functional standalone Chrome extension with global toggle shortcuts for Meet. Phase 2 adds the native Swift menu bar app for true push-to-talk with key-up detection, live status display, and menu bar controls.

**Framework:** The Chrome extension uses [WXT](https://wxt.dev) for project structure, manifest generation, TypeScript support, and HMR during development. WXT conventions are used throughout (entrypoints directory, file-based routing, wxt.config.ts for manifest configuration).

---

# Phase 1: Chrome Extension (Standalone)

At the end of this phase you have a shippable Chrome extension that provides global keyboard shortcuts to toggle mic and video in Google Meet.

---

# Ticket 1: Extension Scaffolding

**Goal:** Set up the WXT project so it loads and runs as an empty shell.

**Work:**

- Initialize project with `npx wxt@latest init wtw-extension` (TypeScript template)
- Configure wxt.config.ts: set manifest permissions for [meet.google.com](http://meet.google.com), declare chrome.commands for toggle-mute (Alt+M) and toggle-video (Alt+V) with global: true
- Create entrypoints/background.ts (empty service worker)
- Create entrypoints/meet.content.ts scoped to [meet.google.com](http://meet.google.com) via WXT content script config (export default defineContentScript with matches)
- Add a basic extension icon in public/
- Run `wxt dev` to load in Chrome, verify it loads without errors

**Deliverable:** Extension loaded in Chrome via WXT dev mode with no errors. Commands visible in chrome://extensions/shortcuts. HMR working.

---

# Ticket 2: Meet DOM Observation

**Goal:** The extension detects when the user is in an active Meet call and reads mic/video state.

**entrypoints/meet.content.ts:**

- Implement a function to find Meet's mute and video buttons in the DOM
- Use multiple selector strategies with fallbacks (aria-label, data attributes, button structure)
- Use MutationObserver on the document body to wait for the control bar to appear (Meet loads progressively)
- Once buttons are found, read initial mic and video state
- Set up MutationObserver on the button elements to detect state changes
- Send state updates to background via browser.runtime.sendMessage (WXT uses browser.* API by default)
- Detect meeting joined (buttons appear) and meeting left (buttons disappear / navigation)
- Implement 5-second heartbeat that re-reports current state
- Add a 30-second timeout for initial button detection on lobby/non-meeting pages

**entrypoints/background.ts:**

- Listen for messages from content script (state_update, meet_joined, meet_left)
- Track active Meet tab ID
- Log state to console for debugging

**Testing:**

- Join a Meet call, verify extension logs correct mic/video state
- Toggle mute/video in Meet UI, verify extension detects the change
- Leave the meeting, verify meet_left fires
- Open Meet lobby page, verify it does not false-positive as an active meeting

**Deliverable:** Extension accurately reads and reports Meet state. State changes detected in real time.

**Note:** This is where we incorporate findings from the window-level API exploration. If there is a cleaner interface than DOM selectors, we adapt this ticket accordingly.

---

# Ticket 3: Meet Control

**Goal:** The extension can toggle Meet mute and video state on command.

**entrypoints/meet.content.ts:**

- Implement a function that receives a command (toggle_mute, toggle_video) and acts on it
- For toggle_mute: click the mute button
- For toggle_video: click the video button
- Use [element.click](http://element.click)() as primary method
- Log all actions and results

**entrypoints/background.ts:**

- Route commands to the active Meet tab via browser.tabs.sendMessage
- Handle case where no active Meet tab exists (log warning)

**Testing:**

- Send toggle commands from the background script console and verify Meet responds
- Verify that after toggling, the state_update event reflects the new state
- Verify video toggle works

**Deliverable:** Meet mute and video can be toggled programmatically. State updates flow back correctly after each toggle.

---

# Ticket 4: Global Shortcuts

**Goal:** Wire up Chrome global shortcuts to the Meet control layer, making the extension fully functional standalone.

**entrypoints/background.ts:**

- Add browser.commands.onCommand listener
- On toggle-mute: route to active Meet tab as a toggle_mute command
- On toggle-video: route to active Meet tab as a toggle_video command
- Handle case where no active Meet tab exists (do nothing gracefully)
- Add a swiftAppConnected boolean flag defaulting to false (used in Phase 2)
- Add extension badge or icon state to indicate mode

**Testing:**

- Press Alt+M from any app, verify Meet toggles mute
- Press Alt+V from any app, verify Meet toggles video
- Press shortcuts when not in a meeting, verify nothing breaks
- Customize shortcuts in chrome://extensions/shortcuts, verify new shortcuts work
- Build with `wxt build`, load the production build, verify extension works after Chrome restart

**Deliverable:** Fully functional standalone extension. Global shortcuts toggle mic and video in Meet from any application. Shippable product.

---

# Phase 2: Swift Menu Bar App

At the end of this phase you have a native macOS menu bar app that provides true push-to-talk, live mic/video status indicators, and menu bar controls communicating with the extension over a local WebSocket.

---

# Ticket 5: Swift App Scaffolding

**Goal:** Set up the Swift project so it compiles and runs as an empty menu bar app.

- Create a new Xcode project as a macOS App
- Configure as a menu bar-only app (LSUIElement = YES)
- Add a basic NSStatusItem with a placeholder icon
- Clicking the icon shows an empty NSMenu with just Quit WTW
- Verify it builds, runs, and appears in the menu bar

**Deliverable:** Swift app compiles and runs. Menu bar icon visible with a Quit option.

---

# Ticket 6: WebSocket Connection

**Goal:** Establish reliable bidirectional communication between the Swift app and Chrome extension.

**Swift App:**

- Implement a WebSocket server using the Network framework
- Bind to [localhost:48923](http://localhost:48923)
- Accept connections, log connect/disconnect events
- Add a Connection status line to the menu

**entrypoints/background.ts:**

- Add WebSocket client connecting to ws://[localhost:48923](http://localhost:48923) on startup
- Implement reconnection with exponential backoff (1s, 2s, 4s, 8s, max 30s)
- Set swiftAppConnected = true on connect, false on disconnect
- When connected, ignore browser.commands (Swift app drives all input)
- When disconnected, re-enable browser.commands (fallback to standalone)
- Forward state events to Swift app over WebSocket
- Listen for commands from WebSocket and route to active Meet tab

**Testing:**

- Start Swift app, load extension, verify connection establishes
- Verify browser.commands stop working when Swift app is connected
- Kill Swift app, verify fallback to standalone mode
- Kill Chrome, restart, verify reconnection

**Deliverable:** Seamless mode switching between standalone and connected. Reconnection works reliably.

---

# Ticket 7: Menu Bar Status Display

**Goal:** The Swift app menu bar shows live mic and video state from Meet.

- Replace placeholder icon with mic icon + camera icon status display
- Create SF Symbol-based icons for each state (green/red/gray variants)
- Listen for state_update messages and update icons accordingly
- Listen for meet_joined and meet_left to switch icon states
- Update the menu status line with meeting info

**Testing:**

- Join a Meet, verify icons reflect correct state
- Toggle mute/video in Meet, verify icons update in real time
- Leave the meeting, verify icons go gray
- Disconnect extension, verify error badge appears

**Deliverable:** Menu bar is a live dashboard of Meet state.

---

# Ticket 8: Menu Bar Controls

**Goal:** User can toggle mic and video from the menu bar drop-down.

- Add Microphone On/Muted menu item that sends commands over WebSocket
- Add Video On/Off menu item that sends toggle_video over WebSocket
- Menu items show current state inline and update on change
- Disable items when no active Meet session

**Testing:**

- Click mic toggle in menu, verify Meet mutes/unmutes
- Click video toggle, verify camera toggles
- Verify items are disabled when no meeting is active

**Deliverable:** Full mic and video control from the menu bar.

---

# Ticket 9: Global Hotkey (Push-to-Talk)

**Goal:** Hold a keyboard shortcut to unmute, release to mute, from any application.

- Implement global key event monitoring using CGEvent taps or NSEvent.addGlobalMonitorForEvents
- Default shortcut: Right Option key
- On key-down: if muted, send unmute, set pttInitiatedUnmute = true. If already unmuted, set flag false
- On key-up: if pttInitiatedUnmute true, send mute. Otherwise do nothing
- Debounce key repeat events
- Update menu bar icon while PTT engaged
- Handle Accessibility permission check with helpful prompt

**Testing:**

- Hold Right Option in a different app, verify Meet unmutes
- Release, verify Meet mutes
- Manually unmute in Meet, hold PTT, release, verify mic stays unmuted
- Rapid key press/release, verify no race conditions
- Test without Accessibility permission

**Deliverable:** Global push-to-talk works from any application.

---

# Ticket 10: Hotkey Configuration

**Goal:** User can configure their PTT shortcut key.

- Add Set PTT Shortcut menu item
- Show floating NSPanel to capture desired key/combo
- Save to UserDefaults, persist across restarts
- Support single keys, modifiers alone, and combos
- Display current shortcut in menu item label
- Update global monitor immediately

**Deliverable:** Configurable PTT shortcut with persistence.

---

# Ticket 11: Launch at Login and Polish

**Goal:** Final polish and launch-at-login.

- Implement Start on Login toggle using SMAppService
- Add app icon (walkie-talkie themed)
- Polish all menu items, icon states, edge cases
- Handle edge case: no extension installed
- Clean up extension console logging
- Handle service worker termination gracefully
- Run `wxt build` for final production bundle

**Testing:**

- Full end-to-end flow from cold start
- Long-running stability test

**Deliverable:** Production-ready app and extension.

---

# Ticket Summary

| Ticket | Phase | Title | Dependencies | Effort |
| --- | --- | --- | --- | --- |
| 1 | 1 | Extension Scaffolding (WXT) | None | Small |
| 2 | 1 | Meet DOM Observation | 1 | Medium |
| 3 | 1 | Meet Control | 2 | Small-Medium |
| 4 | 1 | Global Shortcuts | 3 | Small |
| 5 | 2 | Swift App Scaffolding | Phase 1 complete | Small |
| 6 | 2 | WebSocket Connection | 5 | Medium |
| 7 | 2 | Menu Bar Status Display | 6 | Medium |
| 8 | 2 | Menu Bar Controls | 7 | Small |
| 9 | 2 | Global Hotkey (PTT) | 7 | Medium |
| 10 | 2 | Hotkey Configuration | 9 | Small |
| 11 | 2 | Launch at Login and Polish | All | Small-Medium |

**Phase 1:** 1 then 2 then 3 then 4 (linear, shippable standalone product at the end)

**Phase 2:** 5 then 6 then 7 then 8 and 9 (parallel after 7) then 10 then 11

Ticket 6 is the key integration point where the extension gains WebSocket support and seamless mode switching between standalone toggle and connected PTT.