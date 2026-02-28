import AppKit

// Create and configure the application
let app = NSApplication.shared

// .accessory = menu bar only, no Dock icon, no main window
// This is the programmatic equivalent of LSUIElement=YES in Info.plist
app.setActivationPolicy(.accessory)

// Set up the app delegate which manages the menu bar icon and menu
let delegate = AppDelegate()
app.delegate = delegate

// Start the run loop — this blocks and keeps the app alive
app.run()
