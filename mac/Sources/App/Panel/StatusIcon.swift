import AppKit
import SwiftUI

/// The icon in the menu bar, with its panel.
@MainActor
final class StatusIcon: NSObject, NSPopoverDelegate {
  var willOpen: () -> Void = {}

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let panel = NSPopover()
  private let keys: PanelKeys
  private var note: NSPopover?

  init(model: AppModel) {
    keys = PanelKeys(focus: .of(panel))
    super.init()
    let controller = NSHostingController(rootView: PanelView(model: model, keys: keys))
    controller.sizingOptions = .preferredContentSize
    panel.contentViewController = controller
    panel.behavior = .transient
    panel.delegate = self
    item.button?.image = MenuIcon.image
    item.button?.setAccessibilityLabel("Input Manager")
    item.button?.target = self
    item.button?.action = #selector(clicked)
    NotificationCenter.default.addObserver(
      self, selector: #selector(appBecameActive),
      name: NSApplication.didBecomeActiveNotification, object: nil)
    for change in [
      NSApplication.didResignActiveNotification, NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(focusChanged), name: change, object: nil)
    }
  }

  /// The icon is pale while no gesture can work.
  var isActive = false {
    didSet { item.button?.appearsDisabled = !isActive }
  }

  @objc private func clicked() {
    if panel.isShown { panel.performClose(nil) } else { openPanel(byClick: true) }
  }

  @objc private func appBecameActive() { keys.appBecameActive() }

  @objc private func focusChanged() { keys.lookAgain() }

  func popoverDidClose(_: Notification) { keys.panelClosed() }

  func openPanel(byClick: Bool = false) {
    guard let button = item.button else { return }
    note?.close()
    willOpen()
    panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    keys.panelOpened(byClick: byClick)
  }

  /// A window of this app opens in its place.
  func makeWayForWindow() {
    keys.makeWayForWindow()
    panel.performClose(nil)
  }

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
