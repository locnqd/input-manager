import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Only the menu bar: no icon in the Dock, no windows of its own.
app.setActivationPolicy(.accessory)
app.run()
