import AppKit
import Carbon

protocol GlobalHotkeyDelegate: AnyObject {
    func hotkeyDidPress()
    func hotkeyDidRelease()
}

class GlobalHotkeyManager {

    weak var delegate: GlobalHotkeyDelegate?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var keyUpMonitor: Any?
    private var hotkeyIsDown = false
    private var currentKeyCode: UInt32 = 0
    private var currentModifiers: UInt32 = 0

    // UserDefaults keys
    private let keyCodeKey = "pttHotkeyKeyCode"
    private let modifiersKey = "pttHotkeyModifiers"

    // Default: ⌥M (key code 46 = M, optionKey = Alt/Option)
    private let defaultKeyCode: UInt32 = 46
    private let defaultModifiers: UInt32 = UInt32(optionKey)

    init() {
        installEventHandler()
    }

    deinit {
        unregister()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
        if let monitor = keyUpMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Public

    func loadSavedShortcut() {
        let defaults = UserDefaults.standard
        let keyCode: UInt32
        let modifiers: UInt32

        if defaults.object(forKey: keyCodeKey) != nil {
            keyCode = UInt32(defaults.integer(forKey: keyCodeKey))
            modifiers = UInt32(defaults.integer(forKey: modifiersKey))
        } else {
            keyCode = defaultKeyCode
            modifiers = defaultModifiers
        }

        register(keyCode: keyCode, modifiers: modifiers)
    }

    func saveShortcut(keyCode: UInt32, modifiers: UInt32) {
        UserDefaults.standard.set(Int(keyCode), forKey: keyCodeKey)
        UserDefaults.standard.set(Int(modifiers), forKey: modifiersKey)
        register(keyCode: keyCode, modifiers: modifiers)
    }

    func register(keyCode: UInt32, modifiers: UInt32) {
        unregister()

        currentKeyCode = keyCode
        currentModifiers = modifiers

        let hotKeyID = EventHotKeyID(signature: fourCharCode("WTWP"), id: 1)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status == noErr {
            print("[WTW] Registered hotkey: \(displayString)")
        } else {
            print("[WTW] Failed to register hotkey (status: \(status))")
        }

        installKeyUpMonitor()
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let monitor = keyUpMonitor {
            NSEvent.removeMonitor(monitor)
            keyUpMonitor = nil
        }
    }

    var displayString: String {
        return Self.shortcutDisplayString(keyCode: currentKeyCode, modifiers: currentModifiers)
    }

    // MARK: - Carbon Event Handler

    private func installEventHandler() {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]

        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

        InstallEventHandler(
            GetApplicationEventTarget(),
            carbonHotkeyCallback,
            eventTypes.count,
            &eventTypes,
            selfPtr,
            &eventHandlerRef
        )
    }

    fileprivate func handleCarbonEvent(_ event: EventRef) {
        let eventKind = GetEventKind(event)

        switch Int(eventKind) {
        case kEventHotKeyPressed:
            guard !hotkeyIsDown else { return } // ignore key repeat
            hotkeyIsDown = true
            print("[WTW] Hotkey pressed (Carbon)")
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotkeyDidPress()
            }
        case kEventHotKeyReleased:
            guard hotkeyIsDown else { return }
            hotkeyIsDown = false
            print("[WTW] Hotkey released (Carbon)")
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotkeyDidRelease()
            }
        default:
            break
        }
    }

    /// NSEvent global monitor catches key-up reliably across all apps (requires Accessibility)
    private func installKeyUpMonitor() {
        if let monitor = keyUpMonitor {
            NSEvent.removeMonitor(monitor)
            keyUpMonitor = nil
        }

        // Request Accessibility permission (shows system prompt on first run)
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        )
        if !trusted {
            print("[WTW] Accessibility permission not yet granted — key-up detection may be unreliable")
        }

        keyUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in
            guard let self = self, self.hotkeyIsDown else { return }
            // Check if released key matches our registered hotkey
            if UInt32(event.keyCode) == self.currentKeyCode {
                self.hotkeyIsDown = false
                print("[WTW] Hotkey released (NSEvent)")
                self.delegate?.hotkeyDidRelease()
            }
        }
    }

    // MARK: - Helpers

    private func fourCharCode(_ string: String) -> FourCharCode {
        var result: FourCharCode = 0
        for char in string.utf8.prefix(4) {
            result = (result << 8) + FourCharCode(char)
        }
        return result
    }

    static func shortcutDisplayString(keyCode: UInt32, modifiers: UInt32) -> String {
        var parts: [String] = []

        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }

        let keyName = keyCodeToString(keyCode)
        parts.append(keyName)

        return parts.joined()
    }

    static func keyCodeToString(_ keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            // Function keys
            122: "F1", 120: "F2", 99: "F3", 118: "F4",
            96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
            // Special keys
            49: "Space", 36: "Return", 48: "Tab", 51: "Delete",
            53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
            // Letters
            0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F",
            5: "G", 4: "H", 34: "I", 38: "J", 40: "K", 37: "L",
            46: "M", 45: "N", 31: "O", 35: "P", 12: "Q", 15: "R",
            1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X",
            16: "Y", 6: "Z",
            // Numbers
            29: "0", 18: "1", 19: "2", 20: "3", 21: "4",
            23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
            // Punctuation
            27: "-", 24: "=", 33: "[", 30: "]", 42: "\\",
            41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
        ]
        return map[keyCode] ?? "Key\(keyCode)"
    }

    /// Convert NSEvent modifier flags to Carbon modifier mask
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        return carbon
    }
}

// MARK: - Carbon C Callback

private func carbonHotkeyCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event = event, let userData = userData else {
        return OSStatus(eventNotHandledErr)
    }
    let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.handleCarbonEvent(event)
    return noErr
}
