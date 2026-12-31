import AppKit

/// The icon in the menu bar with its menu.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
  var willOpen: () -> Void = {}

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let obey: (MenuCommand) -> Void
  private var note: NSPopover?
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

  /// Shows a note below the icon. It takes no keys away from the app in front,
  /// and goes with the next click.
  func tell(_ text: String) {
    guard let button = item.button else { return }
    let label = NSTextField(wrappingLabelWithString: text)
    label.preferredMaxLayoutWidth = 300
    label.translatesAutoresizingMaskIntoConstraints = false
    let view = NSView()
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.widthAnchor.constraint(equalToConstant: 300),
      label.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
      label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
      label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
      label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
    ])
    let controller = NSViewController()
    controller.view = view
    let note = NSPopover()
    note.behavior = .transient
    note.contentViewController = controller
    note.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    self.note = note
  }

  func menuWillOpen(_: NSMenu) {
    note?.close()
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
