import AppKit
import SwiftUI

/// The icon in the menu bar, with its panel.
@MainActor
final class StatusIcon: NSObject {
  var willOpen: () -> Void = {}

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let panel = NSPopover()
  private var note: NSPopover?

  init(model: AppModel) {
    super.init()
    let controller = NSHostingController(rootView: PanelView(model: model))
    controller.sizingOptions = .preferredContentSize
    panel.contentViewController = controller
    panel.behavior = .transient
    item.button?.image = MenuIcon.image
    item.button?.setAccessibilityLabel("Input Manager")
    item.button?.target = self
    item.button?.action = #selector(clicked)
  }

  /// The icon is pale while no gesture can work.
  var isActive = false {
    didSet { item.button?.appearsDisabled = !isActive }
  }

  @objc private func clicked() {
    if panel.isShown { closePanel() } else { openPanel() }
  }

  func openPanel() {
    guard let button = item.button else { return }
    note?.close()
    willOpen()
    panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    // Else the keyboard would go on to the app in front.
    panel.contentViewController?.view.window?.makeKey()
  }

  func closePanel() { panel.performClose(nil) }

  /// Shows a note below the icon. It takes no keys away from the app in front,
  /// and goes with the next click.
  func tell(_ text: String) {
    guard let button = item.button, !panel.isShown else { return }
    let note = NSPopover()
    note.behavior = .transient
    note.contentViewController = NSHostingController(
      rootView: Text(text).frame(width: 300, alignment: .leading).padding(14))
    note.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    self.note = note
  }
}
