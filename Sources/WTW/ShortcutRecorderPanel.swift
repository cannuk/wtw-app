import AppKit
import Carbon

class ShortcutRecorderPanel: NSPanel {

    var onShortcutCaptured: ((UInt32, UInt32) -> Void)?

    private let promptLabel = NSTextField(labelWithString: "Press your desired PTT shortcut…")
    private let currentLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    init(currentKeyCode: UInt32, currentModifiers: UInt32) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        title = "Set PTT Shortcut"
        level = .floating
        isMovableByWindowBackground = true
        center()

        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))

        promptLabel.font = .systemFont(ofSize: 14)
        promptLabel.alignment = .center
        promptLabel.frame = NSRect(x: 20, y: 75, width: 260, height: 25)
        contentView.addSubview(promptLabel)

        let display = GlobalHotkeyManager.shortcutDisplayString(keyCode: currentKeyCode, modifiers: currentModifiers)
        currentLabel.stringValue = "Current: \(display)"
        currentLabel.font = .systemFont(ofSize: 12)
        currentLabel.textColor = .secondaryLabelColor
        currentLabel.alignment = .center
        currentLabel.frame = NSRect(x: 20, y: 50, width: 260, height: 20)
        contentView.addSubview(currentLabel)

        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        cancelButton.frame = NSRect(x: 110, y: 12, width: 80, height: 30)
        contentView.addSubview(cancelButton)

        self.contentView = contentView
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        // Ignore modifier-only presses (no real key)
        let keyCode = event.keyCode
        let modifierOnlyKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63] // modifier key codes
        if modifierOnlyKeyCodes.contains(keyCode) { return }

        // Ignore Escape as a shortcut (use it to cancel)
        if keyCode == 53 {
            cancelClicked()
            return
        }

        let carbonMods = GlobalHotkeyManager.carbonModifiers(from: event.modifierFlags)

        let display = GlobalHotkeyManager.shortcutDisplayString(keyCode: UInt32(keyCode), modifiers: carbonMods)
        print("[WTW] Captured shortcut: \(display) (keyCode: \(keyCode), modifiers: \(carbonMods))")

        onShortcutCaptured?(UInt32(keyCode), carbonMods)
        close()
    }

    @objc private func cancelClicked() {
        close()
    }
}
