import AppKit
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusBar: StatusBarController!
    private var server: WebSocketServer!
    private var hotkeyManager: GlobalHotkeyManager!

    // Menu items we need to update dynamically
    private var connectionStatusItem: NSMenuItem!
    private var meetStatusItem: NSMenuItem!
    private var micStatusItem: NSMenuItem!
    private var videoStatusItem: NSMenuItem!
    private var shortcutDisplayItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!

    // Track state for PTT logic
    private var extensionConnected = false
    private var micMuted: Bool? = nil  // nil = no meeting
    private var videoOff: Bool? = nil  // nil = no meeting
    private var pttInitiatedUnmute = false

    // Double-tap detection for toggle mute
    private var lastPTTReleaseTime: Date?
    private var stateBeforeFirstPress: Bool?
    private let doubleTapWindow: TimeInterval = 0.4

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerLaunchAtLoginIfFirstRun()
        setupStatusBar()
        startWebSocketServer()
        setupGlobalHotkey()
        print("WTW is running in the menu bar")
    }

    private func registerLaunchAtLoginIfFirstRun() {
        let key = "hasRegisteredLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    // MARK: - Status Bar

    private func setupStatusBar() {
        statusBar = StatusBarController()
        statusBar.delegate = self

        let menu = statusBar.menu

        // Header
        let headerItem = NSMenuItem(title: "Walkie Talkie Wednesday v1.0", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 13)
        ]
        headerItem.attributedTitle = NSAttributedString(string: "Walkie Talkie Wednesday v1.0", attributes: headerAttrs)
        menu.addItem(headerItem)

        menu.addItem(NSMenuItem.separator())

        // Connection status
        connectionStatusItem = NSMenuItem(title: "Browser: Connecting…", action: nil, keyEquivalent: "")
        connectionStatusItem.isEnabled = false
        menu.addItem(connectionStatusItem)

        // Meet status
        meetStatusItem = NSMenuItem(title: "Google Meet: Waiting for browser…", action: nil, keyEquivalent: "")
        meetStatusItem.isEnabled = false
        menu.addItem(meetStatusItem)

        menu.addItem(NSMenuItem.separator())

        // Mic status (clickable to toggle)
        micStatusItem = NSMenuItem(title: "Microphone: —", action: #selector(toggleMic), keyEquivalent: "")
        micStatusItem.target = self
        micStatusItem.isEnabled = false
        menu.addItem(micStatusItem)

        // Video status (clickable to toggle)
        videoStatusItem = NSMenuItem(title: "Camera: —", action: #selector(toggleVideo), keyEquivalent: "")
        videoStatusItem.target = self
        videoStatusItem.isEnabled = false
        menu.addItem(videoStatusItem)

        menu.addItem(NSMenuItem.separator())

        // PTT shortcut display
        shortcutDisplayItem = NSMenuItem(title: "PTT Shortcut: —", action: nil, keyEquivalent: "")
        shortcutDisplayItem.isEnabled = false
        menu.addItem(shortcutDisplayItem)

        let changeShortcutItem = NSMenuItem(title: "Change Shortcut…", action: #selector(changeShortcut), keyEquivalent: "")
        changeShortcutItem.target = self
        menu.addItem(changeShortcutItem)

        // Launch at login
        launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(launchAtLoginItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit WTW", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func updateStatusBarIcon() {
        statusBar.updateMicIcon(muted: micMuted, connected: extensionConnected)
    }

    private func updateMenuState() {
        if let muted = micMuted {
            micStatusItem.title = muted ? "Microphone: Muted" : "Microphone: On"
            micStatusItem.isEnabled = true
            micStatusItem.image = tintedSFSymbol(
                muted ? "mic.slash" : "mic.fill",
                color: muted ? .systemRed : .systemGreen
            )
        } else {
            micStatusItem.title = "Microphone: —"
            micStatusItem.isEnabled = false
            micStatusItem.image = sfSymbol("mic.slash")
        }
        if let off = videoOff {
            videoStatusItem.title = off ? "Camera: Off" : "Camera: On"
            videoStatusItem.isEnabled = true
            videoStatusItem.image = tintedSFSymbol(
                off ? "video.slash" : "video.fill",
                color: off ? .systemRed : .systemGreen
            )
        } else {
            videoStatusItem.title = "Camera: —"
            videoStatusItem.isEnabled = false
            videoStatusItem.image = sfSymbol("video.slash")
        }
    }

    private let menuIconWidth: CGFloat = 20

    private func sfSymbol(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let canvasSize = NSSize(width: menuIconWidth, height: symbol.size.height)
        let image = NSImage(size: canvasSize, flipped: false) { _ in
            let x = (canvasSize.width - symbol.size.width) / 2
            symbol.draw(in: NSRect(x: x, y: 0, width: symbol.size.width, height: symbol.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func tintedSFSymbol(_ name: String, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let canvasSize = NSSize(width: menuIconWidth, height: symbol.size.height)
        let image = NSImage(size: canvasSize, flipped: false) { _ in
            let x = (canvasSize.width - symbol.size.width) / 2
            symbol.draw(in: NSRect(x: x, y: 0, width: symbol.size.width, height: symbol.size.height))
            color.set()
            NSRect(origin: .zero, size: canvasSize).fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - WebSocket Server

    private func startWebSocketServer() {
        server = WebSocketServer()
        server.delegate = self
        server.start()
    }

    @objc private func toggleMic() {
        guard extensionConnected, let muted = micMuted else { return }
        server.broadcast(["action": muted ? "unmute" : "mute"])
    }

    @objc private func toggleVideo() {
        guard extensionConnected, videoOff != nil else { return }
        server.broadcast(["action": "toggle_video"])
    }

    // MARK: - Global Hotkey

    private func setupGlobalHotkey() {
        hotkeyManager = GlobalHotkeyManager()
        hotkeyManager.delegate = self
        hotkeyManager.loadSavedShortcut()
        updateShortcutDisplay()
    }

    private func updateShortcutDisplay() {
        shortcutDisplayItem.title = "PTT Shortcut: \(hotkeyManager.displayString)"
    }

    @objc private func changeShortcut() {
        let panel = ShortcutRecorderPanel(
            currentKeyCode: 0,
            currentModifiers: 0
        )
        panel.onShortcutCaptured = { [weak self] keyCode, modifiers in
            self?.hotkeyManager.saveShortcut(keyCode: keyCode, modifiers: modifiers)
            self?.updateShortcutDisplay()
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                launchAtLoginItem.state = .off
                print("[WTW] Launch at login disabled")
            } else {
                try service.register()
                launchAtLoginItem.state = .on
                print("[WTW] Launch at login enabled")
            }
        } catch {
            print("[WTW] Failed to toggle launch at login: \(error)")
        }
    }

    @objc private func quitApp() {
        server.stop()
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - StatusBarDelegate (PTT from menu bar click)

extension AppDelegate: StatusBarDelegate {

    func pttDidStart() {
        guard extensionConnected, let muted = micMuted else { return }

        // Double-tap detection: if pressed again quickly after last release, toggle instead of PTT
        if let releaseTime = lastPTTReleaseTime,
           Date().timeIntervalSince(releaseTime) < doubleTapWindow,
           let wasMuted = stateBeforeFirstPress {
            lastPTTReleaseTime = nil
            stateBeforeFirstPress = nil
            pttInitiatedUnmute = false
            if wasMuted {
                // Was muted before sequence → toggle to unmuted (stay unmuted)
                print("[WTW] Double-tap: toggle to unmuted")
                server.broadcast(["action": "unmute"])
            } else {
                // Was unmuted before sequence → first press already muted, stay muted
                print("[WTW] Double-tap: stay muted")
            }
            return
        }

        // Normal PTT — save pre-press state for double-tap detection
        stateBeforeFirstPress = muted
        if muted {
            // Muted -> unmute (PTT: will re-mute on release)
            pttInitiatedUnmute = true
            server.broadcast(["action": "unmute"])
            statusBar.setPTTActive(true)
        } else {
            // Unmuted -> mute immediately (quick toggle, no PTT)
            pttInitiatedUnmute = false
            server.broadcast(["action": "mute"])
        }
    }

    func pttDidEnd() {
        lastPTTReleaseTime = Date()
        statusBar.setPTTActive(false)
        if pttInitiatedUnmute {
            pttInitiatedUnmute = false
            server.broadcast(["action": "mute"])
        }
    }

    func menuWillOpen() {
        // placeholder for future use
    }
}

// MARK: - GlobalHotkeyDelegate (PTT from keyboard shortcut)

extension AppDelegate: GlobalHotkeyDelegate {

    func hotkeyDidPress() {
        pttDidStart()
    }

    func hotkeyDidRelease() {
        pttDidEnd()
    }
}

// MARK: - WebSocketServerDelegate

extension AppDelegate: WebSocketServerDelegate {

    func clientConnected(id: String) {
        print("[WTW] Browser connected (client \(id))")
        extensionConnected = true
        connectionStatusItem.title = "Browser: Connected"
        updateStatusBarIcon()
    }

    func clientDisconnected(id: String) {
        print("[WTW] Browser disconnected (client \(id))")
        if server.connectionCount == 0 {
            extensionConnected = false
            micMuted = nil
            videoOff = nil
            connectionStatusItem.title = "Browser: Disconnected"
            meetStatusItem.title = "Google Meet: Disconnected"
            updateStatusBarIcon()
            updateMenuState()
        }
    }

    func didReceiveMessage(_ message: [String: Any], from clientId: String) {
        guard let event = message["event"] as? String else { return }

        switch event {
        case "connected":
            let version = message["version"] as? String ?? "unknown"
            print("[WTW] Browser extension version: \(version)")

        case "meet_joined":
            let tabTitle = message["tabTitle"] as? String
            let display = tabTitle ?? "Google Meet"
            meetStatusItem.title = "Google Meet: Connected"
            print("[WTW] Meet joined: \(display)")

        case "meet_left":
            micMuted = nil
            videoOff = nil
            meetStatusItem.title = "Google Meet: Disconnected"
            updateStatusBarIcon()
            updateMenuState()
            print("[WTW] Meet left")

        case "state_update":
            let mic = message["mic"] as? String ?? "unknown"
            let video = message["video"] as? String ?? "unknown"
            micMuted = (mic == "muted")
            videoOff = (video == "off")
            updateStatusBarIcon()
            updateMenuState()
            print("[WTW] State update — mic: \(mic), video: \(video)")

        default:
            print("[WTW] Unknown event: \(event)")
        }
    }
}
