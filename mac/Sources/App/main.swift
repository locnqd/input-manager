import AppKit

let app = NSApplication.shared
let delegate = AppDelegate(LaunchOptions(CommandLine.arguments))
app.delegate = delegate
// Only the menu bar: no icon in the Dock.
app.setActivationPolicy(.accessory)
app.run()
