import AppKit

/// The icon in the menu bar with its menu.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
  var willOpen: () -> Void = {}

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let obey: (MenuCommand) -> Void
  private var commands: [MenuCommand] = []

  init(obey: @escaping (MenuCommand) -> Void) {
    self.obey = obey
    super.init()
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.delegate = self
    item.menu = menu
    item.button?.image = MenuIcon.image
    item.button?.setAccessibilityLabel("Input Manager")
  }

  func show(_ content: MenuContent) {
    item.button?.appearsDisabled = !content.isActive
    commands = []
    item.menu?.items = content.lines.map(menuItem)
  }

  func menuWillOpen(_: NSMenu) {
    willOpen()
  }

  private func menuItem(for line: MenuContent.Line) -> NSMenuItem {
    switch line {
    case .separator:
      return .separator()
    case .text(let text):
      let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
      item.isEnabled = false
      return item
    case .button(let title, let isOn, let command):
      let item = NSMenuItem(title: title, action: #selector(chosen), keyEquivalent: "")
      item.target = self
      item.tag = commands.count
      item.state = isOn ? .on : .off
      commands.append(command)
      return item
    }
  }

  @objc private func chosen(_ item: NSMenuItem) {
    obey(commands[item.tag])
  }
}
