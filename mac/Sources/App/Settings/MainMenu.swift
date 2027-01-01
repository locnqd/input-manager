import AppKit

extension NSMenu {
  /// macOS does not show it, as the app has no icon in the Dock. But its keys
  /// work in the window: closing, copying, quitting.
  static func ofThisApp(settings: Selector, of target: AnyObject) -> NSMenu {
    let settingsItem = NSMenuItem(title: "Settings…", action: settings, keyEquivalent: ",")
    settingsItem.target = target
    let bar = NSMenu()
    bar.add(
      "Input Manager",
      [
        settingsItem,
        NSMenuItem(
          title: "Close Window", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
        NSMenuItem(
          title: "Quit Input Manager", action: #selector(NSApplication.terminate),
          keyEquivalent: "q"),
      ])
    bar.add(
      "Edit",
      [
        NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
        NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"),
        NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
        NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
        NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
        NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
      ])
    return bar
  }

  private func add(_ title: String, _ items: [NSMenuItem]) {
    let menu = NSMenu(title: title)
    menu.items = items
    addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
  }
}
